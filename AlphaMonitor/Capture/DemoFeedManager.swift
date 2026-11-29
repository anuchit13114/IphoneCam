import Foundation
import CoreImage
import CoreGraphics
import UIKit

/// Generates an animated synthetic test pattern (sharp focus chart, exposure ramp for Zebra/False Color,
/// moving subject, and Sony A7R III framing) so users can test every field-monitor tool without hardware.
final class DemoFeedManager {

    var onStateChange: ((ConnectionState) -> Void)?
    var onFrame: ((CIImage, Int, Int, Int) -> Void)?
    var onTelemetryUpdate: ((_ deviceName: String) -> Void)?
    var onLog: ((LogEntry.Level, String) -> Void)?

    private var timer: DispatchSourceTimer?
    private let renderQueue = DispatchQueue(label: "com.bnjschool.AlphaMonitor.demoRender", qos: .userInitiated)
    private var phase: Double = 0
    private var isRunning = false

    private let width = 1024
    private let height = 682 // Exact 3:2 aspect ratio matching Sony A7R III Live View

    deinit {
        stop()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        DispatchQueue.main.async { [weak self] in
            self?.onTelemetryUpdate?("Sony A7R III (Demo Simulator)")
            self?.onLog?(.ok, "เปิดโหมดภาพจำลอง Demo Feed (1024×682 3:2)")
            self?.onStateChange?(.streaming("Demo Feed — ทดสอบเครื่องมือ Monitor"))
        }

        let t = DispatchSource.makeTimerSource(queue: renderQueue)
        t.schedule(deadline: .now(), repeating: .milliseconds(33)) // ~30 fps
        t.setEventHandler { [weak self] in
            self?.renderNextFrame()
        }
        t.resume()
        timer = t
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        timer?.cancel()
        timer = nil
    }

    private func renderNextFrame() {
        guard isRunning else { return }
        phase += 0.045

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        let w = CGFloat(width)
        let h = CGFloat(height)

        // 1. Background studio gradient (dark to mid-tone)
        let bgColors = [
            CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1),
            CGColor(red: 0.14, green: 0.19, blue: 0.27, alpha: 1),
            CGColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: w, y: h), options: [])
        }

        // 2. Exposure IRE Ramp Bar (0% to 100% — great for testing Zebra & False Color!)
        let rampRect = CGRect(x: 48, y: 42, width: w - 96, height: 48)
        let rampColors = [
            CGColor(red: 0.02, green: 0.02, blue: 0.02, alpha: 1),
            CGColor(red: 0.50, green: 0.50, blue: 0.50, alpha: 1),
            CGColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1)
        ] as CFArray
        ctx.saveGState()
        ctx.clip(to: rampRect)
        if let rampGrad = CGGradient(colorsSpace: colorSpace, colors: rampColors, locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(
                rampGrad,
                start: CGPoint(x: rampRect.minX, y: rampRect.midY),
                end: CGPoint(x: rampRect.maxX, y: rampRect.midY),
                options: []
            )
        }
        ctx.restoreGState()

        // 3. Color Checker Swatches (bottom bar — great for RGB Histogram!)
        let swatches: [(CGFloat, CGFloat, CGFloat)] = [
            (0.85, 0.22, 0.22), (0.95, 0.55, 0.18), (0.95, 0.85, 0.20),
            (0.22, 0.78, 0.36), (0.14, 0.72, 0.88), (0.26, 0.42, 0.92),
            (0.68, 0.30, 0.86), (0.97, 0.97, 0.97)
        ]
        let swatchW = (w - 96) / CGFloat(swatches.count)
        for (i, rgb) in swatches.enumerated() {
            ctx.setFillColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
            ctx.fill(CGRect(x: 48 + CGFloat(i) * swatchW, y: 102, width: swatchW - 6, height: 26))
        }

        // 4. Animated high-contrast subject (great for Focus Peaking!)
        let cx = w * 0.5 + CGFloat(sin(phase)) * 180
        let cy = h * 0.56 + CGFloat(cos(phase * 0.7)) * 45

        // Bright highlight rim (triggers Zebra 90-95%)
        ctx.setFillColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1)
        ctx.fillEllipse(in: CGRect(x: cx - 72, y: cy - 72, width: 144, height: 144))

        // Inner high-contrast focus target rings
        ctx.setStrokeColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1)
        ctx.setLineWidth(5)
        for radius in stride(from: CGFloat(18), through: 64, by: 15) {
            ctx.strokeEllipse(in: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2))
        }

        // Sharp Siemens star spokes for crisp focus peaking verification
        ctx.setLineWidth(2.5)
        for angleDeg in stride(from: 0.0, to: 360.0, by: 30.0) {
            let rad = (angleDeg + phase * 18) * .pi / 180.0
            ctx.move(to: CGPoint(x: cx + cos(rad) * 14, y: cy + sin(rad) * 14))
            ctx.addLine(to: CGPoint(x: cx + cos(rad) * 68, y: cy + sin(rad) * 68))
        }
        ctx.strokePath()

        // High-contrast lens chart boxes on left & right
        ctx.setStrokeColor(red: 0.92, green: 0.94, blue: 0.98, alpha: 0.9)
        ctx.setLineWidth(3)
        let leftBox = CGRect(x: 72, y: h * 0.42, width: 120, height: 120)
        let rightBox = CGRect(x: w - 192, y: h * 0.42, width: 120, height: 120)
        ctx.stroke(leftBox)
        ctx.stroke(rightBox)
        for step in stride(from: CGFloat(12), to: 115, by: 16) {
            ctx.move(to: CGPoint(x: leftBox.minX + step, y: leftBox.minY + 10))
            ctx.addLine(to: CGPoint(x: leftBox.minX + step, y: leftBox.maxY - 10))
            ctx.move(to: CGPoint(x: rightBox.minX + 10, y: rightBox.minY + step))
            ctx.addLine(to: CGPoint(x: rightBox.maxX - 10, y: rightBox.minY + step))
        }
        ctx.strokePath()

        if let cgImage = ctx.makeImage() {
            let ciImage = CIImage(cgImage: cgImage)
            onFrame?(ciImage, width, height, 4)
        }
    }
}
