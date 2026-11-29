import Foundation
import SwiftUI
import CoreImage
import Combine
import UIKit

/// Central coordinator bridging Sony USB-C PTP, UVC Capture Card (iPadOS 17+), Demo Feed,
/// GPU field monitor processing, telemetry, and UI state.
@MainActor
final class MonitorViewModel: ObservableObject {

    // MARK: - Published State

    @Published var sourceMode: VideoSourceMode = .auto
    @Published var connectionState: ConnectionState = .idle
    @Published var currentFrame: CGImage?
    @Published var histogram: HistogramData = .empty
    @Published var telemetry: CameraTelemetry = CameraTelemetry()
    @Published var settings: MonitorSettings = MonitorSettings() {
        didSet { applySystemPreferences() }
    }
    @Published var logs: [LogEntry] = []

    // UI Controls State
    @Published var showHUD: Bool = true
    @Published var zoomScale: CGFloat = 1.0
    @Published var panOffset: CGSize = .zero

    // MARK: - Subsystems

    private let sonyPTP = SonyUSBPTPManager()
    private let uvcCapture = UVCCaptureManager()
    private let demoFeed = DemoFeedManager()
    private let pipeline = FramePipeline()

    // FPS measurement
    private var fpsFrameCounter = 0
    private var fpsWindowStart = CFAbsoluteTimeGetCurrent()

    // Active transport tag in Auto mode
    private var activeAutoTransport: String?
    private var savedBrightness: CGFloat?

    init() {
        wireCallbacks()
    }

    // MARK: - Lifecycle

    func startMonitoring() {
        applySystemPreferences()
        switchSource(to: sourceMode)
    }

    func stopMonitoring() {
        sonyPTP.stop()
        uvcCapture.stop()
        demoFeed.stop()
        restoreBrightnessIfNeeded()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func switchSource(to mode: VideoSourceMode) {
        sourceMode = mode
        activeAutoTransport = nil
        sonyPTP.stop()
        uvcCapture.stop()
        demoFeed.stop()

        currentFrame = nil
        telemetry = CameraTelemetry()
        fpsFrameCounter = 0
        fpsWindowStart = CFAbsoluteTimeGetCurrent()

        switch mode {
        case .auto:
            appendLog(.info, "โหมดอัตโนมัติ: เปิดค้นหา Sony USB-C (PTP)\(UVCCaptureManager.isSupportedOnThisDevice ? " และ HDMI Capture Card (UVC)" : "")")
            telemetry.transportLabel = "AUTO"
            sonyPTP.start()
            if UVCCaptureManager.isSupportedOnThisDevice {
                uvcCapture.start()
            }

        case .sonyUSBPTP:
            telemetry.transportLabel = "USB-C PTP"
            telemetry.supportsRemoteControl = true
            sonyPTP.start()

        case .uvcCapture:
            telemetry.transportLabel = "UVC HDMI"
            telemetry.supportsRemoteControl = false
            uvcCapture.start()

        case .demo:
            telemetry.transportLabel = "DEMO"
            telemetry.supportsRemoteControl = true
            demoFeed.start()
        }
    }

    func reconnectCurrentSource() {
        appendLog(.info, "สั่งเชื่อมต่อใหม่ (\(sourceMode.rawValue))")
        switchSource(to: sourceMode)
    }

    // MARK: - Camera Remote Actions

    func triggerHalfPressAF() {
        if sourceMode == .demo {
            appendLog(.ok, "[Demo] จำลองโฟกัส (Shutter S1)")
            return
        }
        sonyPTP.triggerHalfPressAF()
    }

    func triggerShutterCapture() {
        if sourceMode == .demo {
            appendLog(.ok, "[Demo] จำลองลั่นชัตเตอร์ถ่ายภาพ")
            return
        }
        sonyPTP.triggerShutterCapture()
    }

    func toggleMovieRecord() {
        if sourceMode == .demo {
            telemetry.isRecording.toggle()
            appendLog(.ok, telemetry.isRecording ? "[Demo] เริ่มบันทึกวิดีโอ" : "[Demo] หยุดบันทึกวิดีโอ")
            return
        }
        sonyPTP.toggleMovieRecord()
    }

    func resetZoom() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            zoomScale = 1.0
            panOffset = .zero
        }
    }

    func clearLogs() {
        logs.removeAll()
    }

    // MARK: - Wiring

    private func wireCallbacks() {
        // Sony USB-C PTP
        sonyPTP.onStateChange = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                if self.sourceMode == .auto && self.activeAutoTransport == "UVC" && !state.isStreaming {
                    return
                }
                if state.isStreaming && self.sourceMode == .auto {
                    self.activeAutoTransport = "PTP"
                    self.telemetry.transportLabel = "USB-C PTP"
                    self.telemetry.supportsRemoteControl = true
                }
                self.connectionState = state
            }
        }
        sonyPTP.onTelemetryUpdate = { [weak self] name, lvReady, rec in
            Task { @MainActor in
                guard let self else { return }
                self.telemetry.deviceName = name
                self.telemetry.liveViewReady = lvReady
                self.telemetry.isRecording = rec
                self.telemetry.supportsRemoteControl = true
            }
        }
        sonyPTP.onLog = { [weak self] level, msg in
            Task { @MainActor in self?.appendLog(level, "[PTP] \(msg)") }
        }
        sonyPTP.onFrame = { [weak self] image, w, h, latencyMs in
            self?.handleIncomingFrame(image, width: w, height: h, latencyMs: latencyMs, transport: "USB-C PTP")
        }

        // UVC HDMI Capture (iPadOS 17+)
        uvcCapture.onStateChange = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                if self.sourceMode == .auto && self.activeAutoTransport == "PTP" && !state.isStreaming {
                    return
                }
                if state.isStreaming && self.sourceMode == .auto {
                    self.activeAutoTransport = "UVC"
                    self.telemetry.transportLabel = "UVC HDMI"
                    self.telemetry.supportsRemoteControl = false
                }
                if self.sourceMode == .uvcCapture || state.isStreaming {
                    self.connectionState = state
                }
            }
        }
        uvcCapture.onTelemetryUpdate = { [weak self] name in
            Task { @MainActor in
                guard let self else { return }
                self.telemetry.deviceName = name
                self.telemetry.liveViewReady = true
            }
        }
        uvcCapture.onLog = { [weak self] level, msg in
            Task { @MainActor in self?.appendLog(level, "[UVC] \(msg)") }
        }
        uvcCapture.onFrame = { [weak self] image, w, h, latencyMs in
            self?.handleIncomingFrame(image, width: w, height: h, latencyMs: latencyMs, transport: "UVC HDMI")
        }

        // Demo Feed
        demoFeed.onStateChange = { [weak self] state in
            Task { @MainActor in self?.connectionState = state }
        }
        demoFeed.onTelemetryUpdate = { [weak self] name in
            Task { @MainActor in
                guard let self else { return }
                self.telemetry.deviceName = name
                self.telemetry.liveViewReady = true
            }
        }
        demoFeed.onLog = { [weak self] level, msg in
            Task { @MainActor in self?.appendLog(level, "[DEMO] \(msg)") }
        }
        demoFeed.onFrame = { [weak self] image, w, h, latencyMs in
            self?.handleIncomingFrame(image, width: w, height: h, latencyMs: latencyMs, transport: "DEMO")
        }
    }

    // MARK: - Frame Processing Pipeline (Backpressure-Safe)

    nonisolated private func handleIncomingFrame(
        _ image: CIImage,
        width: Int,
        height: Int,
        latencyMs: Int,
        transport: String
    ) {
        pipeline.submit(image: image) { [weak self] cgImage, histogram in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let cg = cgImage {
                    self.currentFrame = cg
                }
                if let hist = histogram {
                    self.histogram = hist
                }
                self.telemetry.width = width
                self.telemetry.height = height
                self.telemetry.latencyMs = latencyMs
                self.telemetry.transportLabel = transport
                self.updateFPS()
            }
        }
    }

    private func updateFPS() {
        fpsFrameCounter += 1
        let now = CFAbsoluteTimeGetCurrent()
        let dt = now - fpsWindowStart
        if dt >= 0.5 {
            telemetry.fps = Double(fpsFrameCounter) / dt
            fpsFrameCounter = 0
            fpsWindowStart = now
        }
    }

    // MARK: - System Preferences

    private func applySystemPreferences() {
        pipeline.updateSettings(settings)

        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake

        if settings.brightnessBoost {
            if savedBrightness == nil {
                savedBrightness = UIScreen.main.brightness
            }
            UIScreen.main.brightness = 1.0
        } else {
            restoreBrightnessIfNeeded()
        }
    }

    private func restoreBrightnessIfNeeded() {
        if let saved = savedBrightness {
            UIScreen.main.brightness = saved
            savedBrightness = nil
        }
    }

    private func appendLog(_ level: LogEntry.Level, _ message: String) {
        logs.append(LogEntry(timestamp: Date(), level: level, message: message))
        if logs.count > 200 {
            logs.removeFirst(logs.count - 200)
        }
    }
}

// MARK: - Thread-Safe Frame Pipeline Helper

private final class FramePipeline: @unchecked Sendable {
    private let processor = MonitorImageProcessor()
    private let queue = DispatchQueue(label: "com.bnjschool.AlphaMonitor.gpuPipeline", qos: .userInteractive)
    private let lock = NSLock()
    private var isBusy = false
    private var settings = MonitorSettings()

    func updateSettings(_ newSettings: MonitorSettings) {
        lock.lock()
        settings = newSettings
        lock.unlock()
    }

    func submit(image: CIImage, completion: @escaping @Sendable (CGImage?, HistogramData?) -> Void) {
        lock.lock()
        if isBusy {
            lock.unlock()
            return
        }
        isBusy = true
        let snapshot = settings
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            let result = self.processor.process(image: image, settings: snapshot)

            self.lock.lock()
            self.isBusy = false
            self.lock.unlock()

            completion(result.cgImage, result.histogram)
        }
    }
}
