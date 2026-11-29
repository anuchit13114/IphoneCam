import Foundation
import AVFoundation
import CoreImage
import UIKit

/// Captures external HDMI-to-USB-C UVC video feeds (e.g. Elgato Cam Link / generic UVC dongle)
/// on iPadOS 17+ using AVFoundation's `.external` device type for ultra-low-latency 60fps monitoring.
final class UVCCaptureManager: NSObject {

    // MARK: - Callbacks

    var onStateChange: ((ConnectionState) -> Void)?
    var onFrame: ((CIImage, Int, Int, Int) -> Void)?
    var onTelemetryUpdate: ((_ deviceName: String) -> Void)?
    var onLog: ((LogEntry.Level, String) -> Void)?

    // MARK: - Private State

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.bnjschool.AlphaMonitor.uvcSession", qos: .userInteractive)
    private let videoOutputQueue = DispatchQueue(label: "com.bnjschool.AlphaMonitor.uvcFrames", qos: .userInteractive)
    private var videoOutput: AVCaptureVideoDataOutput?
    private var discoverySession: AVCaptureDevice.DiscoverySession?
    private var observation: NSKeyValueObservation?
    private var isRunning = false

    deinit {
        stop()
    }

    // MARK: - Public API

    static var isSupportedOnThisDevice: Bool {
        if #available(iOS 17.0, *) {
            return UIDevice.current.userInterfaceIdiom == .pad
        }
        return false
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        guard #available(iOS 17.0, *) else {
            emitLog(.warn, "UVC Capture Card ต้องใช้ iPadOS 17 ขึ้นไป")
            emitState(.error("โหมด UVC Capture Card รองรับเฉพาะ iPadOS 17 ขึ้นไป (ใช้โหมด USB-C PTP แทนได้)"))
            return
        }

        if UIDevice.current.userInterfaceIdiom == .phone {
            emitLog(.warn, "iOS บน iPhone ไม่เปิด UVC (.external) ผ่าน AVFoundation — แนะนำใช้โหมด USB-C (PTP)")
        }

        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self, self.isRunning else { return }
            if !granted {
                self.emitLog(.error, "ไม่ได้รับสิทธิ์เข้าถึงกล้อง (NSCameraUsageDescription)")
                self.emitState(.error("กรุณาอนุญาตสิทธิ์กล้องใน Settings เพื่อรับสัญญาณจาก Capture Card"))
                return
            }
            self.sessionQueue.async {
                self.setupDiscoveryAndStart()
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        observation?.invalidate()
        observation = nil

        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            self.session.beginConfiguration()
            for input in self.session.inputs {
                self.session.removeInput(input)
            }
            for output in self.session.outputs {
                self.session.removeOutput(output)
            }
            self.session.commitConfiguration()
            self.discoverySession = nil
        }
        emitLog(.info, "หยุดโหมด HDMI Capture (UVC)")
    }

    // MARK: - Discovery & Session Setup

    @available(iOS 17.0, *)
    private func setupDiscoveryAndStart() {
        emitLog(.info, "กำลังค้นหาอุปกรณ์ HDMI-to-USB-C Capture Card (UVC)...")
        emitState(.searching("กำลังค้นหา HDMI Capture Card (UVC) ผ่าน USB-C..."))

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external],
            mediaType: .video,
            position: .unspecified
        )
        self.discoverySession = discovery

        observation = discovery.observe(\.devices, options: [.initial, .new]) { [weak self] session, _ in
            guard let self, self.isRunning else { return }
            self.sessionQueue.async {
                if let externalDevice = session.devices.first {
                    self.configureSession(with: externalDevice)
                } else {
                    if self.session.isRunning {
                        self.session.stopRunning()
                    }
                    self.emitLog(.info, "ยังไม่พบ UVC Capture Card")
                    self.emitState(.searching("รอเสียบ HDMI-to-USB-C Capture Card (iPadOS 17+)..."))
                }
            }
        }
    }

    private func configureSession(with device: AVCaptureDevice) {
        emitLog(.ok, "พบอุปกรณ์ UVC: \(device.localizedName)")
        emitState(.handshaking("กำลังเปิดสัญญาณวิดีโอจาก \(device.localizedName)..."))

        session.beginConfiguration()
        session.sessionPreset = .high

        for input in session.inputs {
            session.removeInput(input)
        }
        for output in session.outputs {
            session.removeOutput(output)
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                emitState(.error("ไม่สามารถเชื่อมต่อ Input จาก \(device.localizedName)"))
                return
            }
            session.addInput(input)

            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            output.setSampleBufferDelegate(self, queue: videoOutputQueue)

            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                emitState(.error("ไม่สามารถเพิ่ม Video Output"))
                return
            }
            session.addOutput(output)
            self.videoOutput = output

            session.commitConfiguration()

            if !session.isRunning {
                session.startRunning()
            }

            DispatchQueue.main.async { [weak self] in
                self?.onTelemetryUpdate?(device.localizedName)
            }
            emitLog(.ok, "เริ่มสตรีมภาพจาก \(device.localizedName) สำเร็จ")
            emitState(.streaming("เชื่อมต่อ \(device.localizedName) (UVC HDMI)"))
        } catch {
            session.commitConfiguration()
            emitLog(.error, "ตั้งค่า UVC ไม่สำเร็จ: \(error.localizedDescription)")
            emitState(.error("ตั้งค่า UVC ไม่สำเร็จ: \(error.localizedDescription)"))
        }
    }

    // MARK: - Helpers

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

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension UVCCaptureManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard isRunning, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        onFrame?(ciImage, width, height, 8)
    }
}
