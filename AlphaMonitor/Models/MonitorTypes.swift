import Foundation
import SwiftUI
import CoreGraphics

// MARK: - Video Source Mode

enum VideoSourceMode: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case sonyUSBPTP = "USB-C (PTP)"
    case uvcCapture = "HDMI Capture (UVC)"
    case demo = "Demo Feed"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .auto:
            return "ตรวจจับ Sony USB-C หรือ UVC อัตโนมัติ"
        case .sonyUSBPTP:
            return "ต่อตรง USB-C (ตั้งกล้อง PC Remote) ใช้ได้ทั้ง iPhone & iPad"
        case .uvcCapture:
            return "ต่อผ่าน HDMI Capture Card (iPadOS 17+ 60fps ไร้ดีเลย์)"
        case .demo:
            return "ภาพจำลองสำหรับทดสอบเครื่องมือ Monitor"
        }
    }

    var iconName: String {
        switch self {
        case .auto: return "wand.and.stars"
        case .sonyUSBPTP: return "cable.connector"
        case .uvcCapture: return "video.fill"
        case .demo: return "sparkles.tv"
        }
    }
}

// MARK: - Connection State

enum ConnectionState: Equatable {
    case idle
    case searching(String)
    case handshaking(String)
    case streaming(String)
    case error(String)

    var label: String {
        switch self {
        case .idle: return "พร้อมเชื่อมต่อ"
        case .searching(let msg): return msg
        case .handshaking(let msg): return msg
        case .streaming(let msg): return msg
        case .error(let msg): return msg
        }
    }

    var badgeColor: Color {
        switch self {
        case .idle: return .gray
        case .searching: return .yellow
        case .handshaking: return .orange
        case .streaming: return .green
        case .error: return .red
        }
    }

    var isStreaming: Bool {
        if case .streaming = self { return true }
        return false
    }
}

// MARK: - Monitor Overlay Tools

enum FocusPeakingColor: String, CaseIterable, Identifiable {
    case red = "แดง"
    case green = "เขียว"
    case cyan = "ฟ้า"
    case yellow = "เหลือง"

    var id: String { rawValue }

    var rgb: (r: CGFloat, g: CGFloat, b: CGFloat) {
        switch self {
        case .red: return (1.0, 0.16, 0.16)
        case .green: return (0.15, 0.96, 0.35)
        case .cyan: return (0.0, 0.88, 1.0)
        case .yellow: return (1.0, 0.90, 0.12)
        }
    }

    var swiftUIColor: Color {
        let c = rgb
        return Color(red: c.r, green: c.g, blue: c.b)
    }
}

enum ZebraThreshold: Double, CaseIterable, Identifiable {
    case ire70 = 0.70
    case ire80 = 0.80
    case ire90 = 0.90
    case ire95 = 0.95
    case ire100 = 0.98

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .ire70: return "70%"
        case .ire80: return "80%"
        case .ire90: return "90%"
        case .ire95: return "95%"
        case .ire100: return "100%"
        }
    }
}

enum AspectRatioGuide: String, CaseIterable, Identifiable {
    case none = "ปิด"
    case ratio16x9 = "16:9"
    case ratio239 = "2.39:1"
    case ratio4x3 = "4:3"
    case ratio9x16 = "9:16"
    case ratio1x1 = "1:1"

    var id: String { rawValue }

    var ratio: CGFloat? {
        switch self {
        case .none: return nil
        case .ratio16x9: return 16.0 / 9.0
        case .ratio239: return 2.39
        case .ratio4x3: return 4.0 / 3.0
        case .ratio9x16: return 9.0 / 16.0
        case .ratio1x1: return 1.0
        }
    }
}

enum GridOverlayMode: String, CaseIterable, Identifiable {
    case off = "ปิด"
    case thirds = "3×3"
    case golden = "Golden"
    case crosshair = "กึ่งกลาง"

    var id: String { rawValue }
}

// MARK: - Monitor Settings

struct MonitorSettings: Equatable {
    var focusPeakingEnabled: Bool = false
    var focusPeakingColor: FocusPeakingColor = .red
    var focusPeakingSensitivity: Double = 0.55

    var zebraEnabled: Bool = false
    var zebraThreshold: ZebraThreshold = .ire95

    var falseColorEnabled: Bool = false
    var histogramEnabled: Bool = true

    var gridMode: GridOverlayMode = .thirds
    var aspectGuide: AspectRatioGuide = .none
    var aspectMaskOpacity: Double = 0.65
    var showSafeArea: Bool = false

    var flipHorizontal: Bool = false
    var flipVertical: Bool = false
    var monochrome: Bool = false

    var brightnessBoost: Bool = false
    var keepScreenAwake: Bool = true
}

// MARK: - Telemetry & Histogram

struct HistogramData: Equatable {
    var luma: [Float]
    var red: [Float]
    var green: [Float]
    var blue: [Float]

    static let empty = HistogramData(
        luma: Array(repeating: 0, count: 64),
        red: Array(repeating: 0, count: 64),
        green: Array(repeating: 0, count: 64),
        blue: Array(repeating: 0, count: 64)
    )
}

struct CameraTelemetry: Equatable {
    var deviceName: String = "ไม่มีกล้องเชื่อมต่อ"
    var transportLabel: String = "STANDBY"
    var width: Int = 0
    var height: Int = 0
    var fps: Double = 0
    var latencyMs: Int = 0
    var isRecording: Bool = false
    var supportsRemoteControl: Bool = false
    var liveViewReady: Bool = false

    var resolutionLabel: String {
        guard width > 0 && height > 0 else { return "--×--" }
        return "\(width)×\(height)"
    }
}

// MARK: - Diagnostics Log

struct LogEntry: Identifiable, Equatable {
    enum Level: String {
        case info = "INFO"
        case ok = "OK"
        case warn = "WARN"
        case error = "ERR"

        var color: Color {
            switch self {
            case .info: return .secondary
            case .ok: return .green
            case .warn: return .orange
            case .error: return .red
            }
        }
    }

    let id = UUID()
    let timestamp: Date
    let level: Level
    let message: String

    var timeString: String {
        Self.formatter.string(from: timestamp)
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()
}
