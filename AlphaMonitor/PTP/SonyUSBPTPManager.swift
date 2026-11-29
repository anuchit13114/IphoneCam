import Foundation
@preconcurrency import ImageCaptureCore
import CoreImage
import UIKit

/// Manages wired USB-C communication with a Sony A7R III (ILCE-7RM3) via Apple's ImageCaptureCore
/// using Sony's PTP/SDIO PC Remote protocol. Works on both iPhone and iPad.
final class SonyUSBPTPManager: NSObject {

    // MARK: - Callbacks

    var onStateChange: ((ConnectionState) -> Void)?
    var onFrame: ((CIImage, Int, Int, Int) -> Void)? // (image, width, height, latencyMs)
    var onTelemetryUpdate: ((_ deviceName: String, _ liveViewReady: Bool, _ isRecording: Bool) -> Void)?
    var onLog: ((LogEntry.Level, String) -> Void)?

    // MARK: - Private State

    private let browser = ICDeviceBrowser()
    private var activeCamera: ICCameraDevice?
    private var isRunning = false
    private var isSessionOpen = false
    private var isHandshaked = false
    private var isRecordingState = false

    /// Serializes all PTP USB commands so shutter/record controls never race with Live View polling.
    private let ptpQueue = DispatchQueue(label: "com.bnjschool.AlphaMonitor.ptpQueue", qos: .userInteractive)

    private var streamTask: Task<Void, Never>?
    private var consecutiveErrors = 0

    override init() {
        super.init()
        browser.delegate = self
        // Discover PTP cameras connected directly over USB-C / Lightning on iPhone & iPad
        browser.browsedDeviceTypeMask = .camera
    }

    deinit {
        stop()
    }

    // MARK: - Public Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        consecutiveErrors = 0
        emitLog(.info, "เริ่มค้นหากล้อง Sony ผ่านสาย USB-C (ImageCaptureCore)...")
        emitState(.searching("กำลังค้นหากล้อง Sony A7R III ผ่านสาย USB-C..."))

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.browser.start()
            // If a camera is already attached before start() was called
            if let existing = self.browser.devices?.compactMap({ $0 as? ICCameraDevice }).first {
                self.attachCamera(existing)
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        streamTask?.cancel()
        streamTask = nil

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.browser.stop()
            if let cam = self.activeCamera {
                if self.isSessionOpen {
                    cam.requestCloseSession()
                }
                cam.delegate = nil
            }
            self.activeCamera = nil
            self.isSessionOpen = false
            self.isHandshaked = false
        }
        emitLog(.info, "หยุดการเชื่อมต่อ Sony USB-C PTP")
    }

    func reconnect() {
        emitLog(.info, "กำลังรีเซ็ตการเชื่อมต่อ USB-C...")
        stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.start()
        }
    }

    // MARK: - Remote Camera Controls (Sony PTP 0x9207)

    func triggerHalfPressAF() {
        guard isHandshaked else {
            emitLog(.warn, "ยังไม่พร้อมควบคุมกล้อง (รอเชื่อมต่อเสร็จก่อน)")
            return
        }
        Task {
            emitLog(.info, "ส่งคำสั่งโฟกัส (Shutter S1)...")
            _ = await sendControlButton(.shutterS1, state: .down)
            try? await Task.sleep(nanoseconds: 450_000_000)
            _ = await sendControlButton(.shutterS1, state: .up)
        }
    }

    func triggerShutterCapture() {
        guard isHandshaked else {
            emitLog(.warn, "ยังไม่พร้อมถ่ายภาพ (รอเชื่อมต่อเสร็จก่อน)")
            return
        }
        Task {
            emitLog(.info, "ส่งคำสั่งลั่นชัตเตอร์ (S1 + S2)...")
            _ = await sendControlButton(.shutterS1, state: .down)
            try? await Task.sleep(nanoseconds: 180_000_000)
            let ok = await sendControlButton(.shutterS2, state: .down)
            try? await Task.sleep(nanoseconds: 120_000_000)
            _ = await sendControlButton(.shutterS2, state: .up)
            _ = await sendControlButton(.shutterS1, state: .up)
            if ok {
                emitLog(.ok, "ลั่นชัตเตอร์สำเร็จ")
            }
        }
    }

    func toggleMovieRecord() {
        guard isHandshaked else {
            emitLog(.warn, "ยังไม่พร้อมบันทึกวิดีโอ (รอเชื่อมต่อเสร็จก่อน)")
            return
        }
        Task {
            emitLog(.info, "ส่งคำสั่งปุ่มบันทึกวิดีโอ (Movie REC)...")
            let downOK = await sendControlButton(.movieRecord, state: .down)
            try? await Task.sleep(nanoseconds: 120_000_000)
            _ = await sendControlButton(.movieRecord, state: .up)
            if downOK {
                isRecordingState.toggle()
                let name = activeCamera?.name ?? "Sony A7R III"
                onTelemetryUpdate?(name, true, isRecordingState)
                emitLog(.ok, isRecordingState ? "เริ่มบันทึกวิดีโอแล้ว" : "หยุดบันทึกวิดีโอแล้ว")
            }
        }
    }

    // MARK: - Camera Attachment & Session Handshake

    private func attachCamera(_ camera: ICCameraDevice) {
        guard isRunning else { return }
        if activeCamera === camera && isSessionOpen { return }

        activeCamera = camera
        camera.delegate = self

        let camName = camera.name ?? "Sony Camera"
        emitLog(.ok, "พบอุปกรณ์กล้อง USB: \(camName)")
        emitState(.handshaking("พบ \(camName) — กำลังเปิดเซสชัน USB..."))
        onTelemetryUpdate?(camName, false, false)

        camera.requestOpenSession()
    }

    private func beginSonySDIOHandshake(on camera: ICCameraDevice) {
        let camName = camera.name ?? "Sony A7R III"

        // Check PTP capability
        let canPTP = camera.capabilities.contains(ICDeviceCapability.cameraDeviceCanAcceptPTPCommands.rawValue)
        emitLog(.info, "ความสามารถ PTP Pass-Through: \(canPTP ? "รองรับ" : "ไม่พบ flag (จะทดลองส่งคำสั่ง)")")

        streamTask?.cancel()
        streamTask = Task { [weak self] in
            guard let self else { return }

            self.emitState(.handshaking("กำลังทำ Sony SDIO Handshake กับ \(camName)..."))

            // Step 1: SDIOConnect Phase 1 (0x9201, [1, 0, 0])
            let step1 = await self.sendPTP(
                camera: camera,
                opCode: .sonySDIOConnect,
                parameters: [0x00000001, 0x00000000, 0x00000000]
            )
            self.logStep("SDIOConnect(1)", result: step1)

            // Step 2: SDIOConnect Phase 2 (0x9201, [2, 0, 0])
            let step2 = await self.sendPTP(
                camera: camera,
                opCode: .sonySDIOConnect,
                parameters: [0x00000002, 0x00000000, 0x00000000]
            )
            self.logStep("SDIOConnect(2)", result: step2)

            // Step 3: SDIOGetExtDeviceInfo (0x9202, [0xC8])
            let step3 = await self.sendPTP(
                camera: camera,
                opCode: .sonySDIOGetExtDeviceInfo,
                parameters: [0x000000C8]
            )
            self.logStep("SDIOGetExtDeviceInfo(0xC8)", result: step3)

            // Step 4: SDIOConnect Phase 3 (0x9201, [3, 0, 0])
            let step4 = await self.sendPTP(
                camera: camera,
                opCode: .sonySDIOConnect,
                parameters: [0x00000003, 0x00000000, 0x00000000]
            )
            self.logStep("SDIOConnect(3)", result: step4)

            guard !Task.isCancelled else { return }

            // Check if all handshake steps completely failed
            if case .failure(let err) = step1, case .failure = step4 {
                self.emitLog(.error, "Handshake ไม่สำเร็จ: \(err.localizedDescription)")
                self.emitState(.error("เชื่อมต่อ PTP ไม่สำเร็จ — ตรวจสอบว่ากล้องตั้งค่า USB Connection = PC Remote"))
                return
            }

            // Step 5: Poll extended device properties (0x9209) to wake up Live View pipeline
            self.emitState(.handshaking("กำลังเปิดสัญญาณ Live View จาก A7R III..."))
            var liveViewReady = false
            for attempt in 1...6 {
                guard !Task.isCancelled else { return }
                let propRes = await self.sendPTP(
                    camera: camera,
                    opCode: .sonySDIOGetAllExtPropInfo,
                    parameters: [0x00000000]
                )
                if case .success(let (data, resp)) = propRes {
                    if let ready = SonyLiveViewParser.parseLiveViewReadyHint(from: data) {
                        liveViewReady = ready
                        if ready {
                            self.emitLog(.ok, "กล้องแจ้งสถานะ Live View Ready (0xD221 = 1) ในรอบที่ \(attempt)")
                            break
                        }
                    } else if resp.isOK {
                        self.emitLog(.info, "อ่านคุณสมบัติกล้อง 0x9209 ได้ \(data.count) bytes (รอบ \(attempt))")
                    }
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }

            self.isHandshaked = true
            self.onTelemetryUpdate?(camName, liveViewReady, self.isRecordingState)
            self.emitLog(.ok, "เริ่มดึงภาพ Live View (Handle 0xFFFFC002)...")
            self.emitState(.streaming("เชื่อมต่อ \(camName) (USB-C PC Remote)"))

            // Step 6: Continuous Live View Loop
            await self.runLiveViewLoop(on: camera, cameraName: camName)
        }
    }

    private func runLiveViewLoop(on camera: ICCameraDevice, cameraName: String) async {
        consecutiveErrors = 0
        var frameCount = 0

        while !Task.isCancelled && isRunning && isSessionOpen {
            let t0 = CFAbsoluteTimeGetCurrent()

            // First few frames or after errors, query GetObjectInfo (0x1008) on 0xFFFFC002 to prime Sony's buffer
            if frameCount == 0 || consecutiveErrors > 0 {
                _ = await sendPTP(
                    camera: camera,
                    opCode: .getObjectInfo,
                    parameters: [SonyPTPHandle.liveView]
                )
            }

            // Fetch Live View JPEG payload via GetObject (0x1009, 0xFFFFC002)
            let result = await sendPTP(
                camera: camera,
                opCode: .getObject,
                parameters: [SonyPTPHandle.liveView]
            )

            switch result {
            case .success(let (data, response)):
                if response.code == .deviceBusy {
                    // Camera temporarily busy (e.g. AF/shutter), wait briefly and continue
                    try? await Task.sleep(nanoseconds: 40_000_000)
                    continue
                }

                if let jpegData = SonyLiveViewParser.extractJPEG(from: data),
                   let ciImage = CIImage(data: jpegData) {
                    consecutiveErrors = 0
                    frameCount += 1
                    let latencyMs = max(1, Int((CFAbsoluteTimeGetCurrent() - t0) * 1000))
                    let w = Int(ciImage.extent.width)
                    let h = Int(ciImage.extent.height)
                    onFrame?(ciImage, w, h, latencyMs)
                } else {
                    consecutiveErrors += 1
                    if consecutiveErrors == 1 || consecutiveErrors % 15 == 0 {
                        emitLog(.warn, "ยังไม่ได้เฟรม JPEG จาก 0xFFFFC002 (\(response.hexSummary), \(data.count) bytes)")
                    }
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }

            case .failure(let error):
                consecutiveErrors += 1
                if consecutiveErrors == 1 || consecutiveErrors % 10 == 0 {
                    emitLog(.error, "ข้อผิดพลาดดึงเฟรม Live View: \(error.localizedDescription)")
                }
                if consecutiveErrors >= 25 {
                    emitState(.error("ขาดการเชื่อมต่อจาก \(cameraName) — ลองเสียบสาย USB-C ใหม่"))
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    // MARK: - Low-Level Async PTP Sender

    private func sendControlButton(_ property: SonyControlProperty, state: SonyButtonState) async -> Bool {
        guard let camera = activeCamera else { return false }
        let payload = SonyLiveViewParser.controlPayload(state: state)
        let res = await sendPTP(
            camera: camera,
            opCode: .sonySDIOControlDevice,
            parameters: [property.rawValue],
            outData: payload
        )
        switch res {
        case .success(let (_, response)):
            if !response.isOK {
                emitLog(.warn, String(format: "Control 0x%04X ตอบกลับ %@", property.rawValue, response.hexSummary))
            }
            return response.isOK
        case .failure(let err):
            emitLog(.error, "ส่งคำสั่งควบคุมไม่สำเร็จ: \(err.localizedDescription)")
            return false
        }
    }

    private func sendPTP(
        camera: ICCameraDevice,
        opCode: SonyPTPOpCode,
        parameters: [UInt32] = [],
        outData: Data? = nil
    ) async -> Result<(Data, PTPResponsePacket), Error> {
        let packet = PTPCommandPacket(opCode: opCode.rawValue, parameters: parameters)
        let commandData = packet.serializeForImageCapture()

        return await withCheckedContinuation { continuation in
            ptpQueue.async {
                camera.requestSendPTPCommand(commandData, outData: outData) { inData, responseData, error in
                    if let error {
                        continuation.resume(returning: .failure(error))
                        return
                    }
                    let parsed = PTPResponsePacket(data: responseData)
                    continuation.resume(returning: .success((inData, parsed)))
                }
            }
        }
    }

    // MARK: - Helpers

    private func logStep(_ name: String, result: Result<(Data, PTPResponsePacket), Error>) {
        switch result {
        case .success(let (data, resp)):
            let lvl: LogEntry.Level = resp.isOK ? .ok : .warn
            emitLog(lvl, "\(name) → \(resp.hexSummary) (\(data.count) bytes)")
        case .failure(let err):
            emitLog(.error, "\(name) ล้มเหลว: \(err.localizedDescription)")
        }
    }

    private func emitState(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(state)
        }
    }

    private func emitLog(_ level: LogEntry.Level, _ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onLog?(level, message)
        }
    }
}

// MARK: - ICDeviceBrowserDelegate

extension SonyUSBPTPManager: ICDeviceBrowserDelegate {
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let camera = device as? ICCameraDevice else { return }
        emitLog(.info, "ตรวจพบอุปกรณ์ใน Browser: \(camera.name ?? "Unknown")")
        attachCamera(camera)
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        guard let active = activeCamera, active === device else { return }
        emitLog(.warn, "ถอดสายกล้อง \(active.name ?? "Sony") ออกแล้ว")
        streamTask?.cancel()
        streamTask = nil
        isSessionOpen = false
        isHandshaked = false
        activeCamera = nil
        onTelemetryUpdate?("ไม่มีกล้องเชื่อมต่อ", false, false)
        if isRunning {
            emitState(.searching("ถอดสายกล้องแล้ว — เสียบสาย USB-C เพื่อเชื่อมต่อใหม่"))
        }
    }
}

// MARK: - ICCameraDeviceDelegate

extension SonyUSBPTPManager: ICCameraDeviceDelegate {
    func didRemove(_ device: ICDevice) {
        emitLog(.warn, "อุปกรณ์ \(device.name ?? "Camera") ถูกตัดการเชื่อมต่อ")
        streamTask?.cancel()
        isSessionOpen = false
        isHandshaked = false
        activeCamera = nil
        if isRunning {
            emitState(.searching("รอเสียบสาย USB-C กล้อง Sony A7R III..."))
        }
    }

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        guard let camera = device as? ICCameraDevice else { return }
        if let error {
            emitLog(.error, "เปิดเซสชันกล้องไม่สำเร็จ: \(error.localizedDescription)")
            emitState(.error("เปิดเซสชัน USB ไม่สำเร็จ: \(error.localizedDescription)"))
            return
        }
        isSessionOpen = true
        emitLog(.ok, "เปิดเซสชัน ImageCaptureCore สำเร็จ")
        beginSonySDIOHandshake(on: camera)
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {
        isSessionOpen = false
        isHandshaked = false
        streamTask?.cancel()
        if let error {
            emitLog(.warn, "ปิดเซสชันพร้อมข้อผิดพลาด: \(error.localizedDescription)")
        } else {
            emitLog(.info, "ปิดเซสชันกล้องเรียบร้อย")
        }
    }

    func deviceDidBecomeReady(_ device: ICDevice) {
        emitLog(.info, "อุปกรณ์พร้อมใช้งาน: \(device.name ?? "Camera")")
    }

    // Required ICCameraDeviceDelegate stubs (we stream Live View via PTP, not SD card file browsing)
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {
        // Sony emits PTP event codes (e.g. 0xC201 / 0xC202) when camera properties change
        guard eventData.count >= 2 else { return }
        let code = UInt16(eventData[0]) | (UInt16(eventData[1]) << 8)
        if code == 0xC201 || code == 0xC202 {
            // Property changed event — no action needed for continuous live view
        }
    }
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
}
