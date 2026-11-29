import SwiftUI

// MARK: - Frame Guides & Cinema Aspect Mask Overlay

struct FrameGuidesOverlay: View {
    let settings: MonitorSettings
    let imageSize: CGSize

    var body: some View {
        GeometryReader { geo in
            let frameRect = fittedRect(container: geo.size, content: imageSize)

            ZStack {
                // 1. Aspect Ratio Letterbox / Pillarbox Mask
                if let targetRatio = settings.aspectGuide.ratio {
                    AspectMaskShape(frameRect: frameRect, targetRatio: targetRatio)
                        .fill(Color.black.opacity(settings.aspectMaskOpacity), style: FillStyle(eoFill: true))

                    let cropRect = aspectCropRect(inside: frameRect, ratio: targetRatio)
                    Rectangle()
                        .stroke(Color.white.opacity(0.65), lineWidth: 1)
                        .frame(width: cropRect.width, height: cropRect.height)
                        .position(x: cropRect.midX, y: cropRect.midY)
                }

                // 2. Composition Grid
                switch settings.gridMode {
                case .off:
                    EmptyView()
                case .thirds:
                    ThirdsGridPath(rect: frameRect)
                        .stroke(Color.white.opacity(0.38), lineWidth: 0.8)
                case .golden:
                    GoldenGridPath(rect: frameRect)
                        .stroke(Color.yellow.opacity(0.42), lineWidth: 0.8)
                case .crosshair:
                    CrosshairPath(rect: frameRect)
                        .stroke(Color.white.opacity(0.65), lineWidth: 1.0)
                }

                // 3. Action Safe (90%) & Title Safe (80%)
                if settings.showSafeArea {
                    Rectangle()
                        .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 0.9, dash: [6, 5]))
                        .frame(width: frameRect.width * 0.90, height: frameRect.height * 0.90)
                        .position(x: frameRect.midX, y: frameRect.midY)

                    Rectangle()
                        .stroke(Color.orange.opacity(0.45), style: StrokeStyle(lineWidth: 0.9, dash: [4, 4]))
                        .frame(width: frameRect.width * 0.80, height: frameRect.height * 0.80)
                        .position(x: frameRect.midX, y: frameRect.midY)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func fittedRect(container: CGSize, content: CGSize) -> CGRect {
        guard container.width > 0, container.height > 0 else { return .zero }
        let aspect = (content.width > 0 && content.height > 0) ? (content.width / content.height) : (3.0 / 2.0)
        let containerAspect = container.width / container.height
        if containerAspect > aspect {
            let h = container.height
            let w = h * aspect
            return CGRect(x: (container.width - w) / 2, y: 0, width: w, height: h)
        } else {
            let w = container.width
            let h = w / aspect
            return CGRect(x: 0, y: (container.height - h) / 2, width: w, height: h)
        }
    }

    private func aspectCropRect(inside rect: CGRect, ratio: CGFloat) -> CGRect {
        guard rect.width > 0, rect.height > 0 else { return .zero }
        let current = rect.width / rect.height
        if current > ratio {
            let w = rect.height * ratio
            return CGRect(x: rect.midX - w / 2, y: rect.minY, width: w, height: rect.height)
        } else {
            let h = rect.width / ratio
            return CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h)
        }
    }
}

private struct AspectMaskShape: Shape {
    let frameRect: CGRect
    let targetRatio: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(frameRect)

        let current = frameRect.width / max(1, frameRect.height)
        let inner: CGRect
        if current > targetRatio {
            let w = frameRect.height * targetRatio
            inner = CGRect(x: frameRect.midX - w / 2, y: frameRect.minY, width: w, height: frameRect.height)
        } else {
            let h = frameRect.width / targetRatio
            inner = CGRect(x: frameRect.minX, y: frameRect.midY - h / 2, width: frameRect.width, height: h)
        }
        path.addRect(inner)
        return path
    }
}

private struct ThirdsGridPath: Shape {
    let rect: CGRect
    func path(in _: CGRect) -> Path {
        var p = Path()
        for i in 1...2 {
            let x = rect.minX + rect.width * CGFloat(i) / 3.0
            p.move(to: CGPoint(x: x, y: rect.minY))
            p.addLine(to: CGPoint(x: x, y: rect.maxY))

            let y = rect.minY + rect.height * CGFloat(i) / 3.0
            p.move(to: CGPoint(x: rect.minX, y: y))
            p.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return p
    }
}

private struct GoldenGridPath: Shape {
    let rect: CGRect
    func path(in _: CGRect) -> Path {
        var p = Path()
        let ratios: [CGFloat] = [0.382, 0.618]
        for r in ratios {
            let x = rect.minX + rect.width * r
            p.move(to: CGPoint(x: x, y: rect.minY))
            p.addLine(to: CGPoint(x: x, y: rect.maxY))

            let y = rect.minY + rect.height * r
            p.move(to: CGPoint(x: rect.minX, y: y))
            p.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return p
    }
}

private struct CrosshairPath: Shape {
    let rect: CGRect
    func path(in _: CGRect) -> Path {
        var p = Path()
        let arm: CGFloat = 18
        let gap: CGFloat = 6
        let cx = rect.midX
        let cy = rect.midY

        p.move(to: CGPoint(x: cx - arm, y: cy))
        p.addLine(to: CGPoint(x: cx - gap, y: cy))
        p.move(to: CGPoint(x: cx + gap, y: cy))
        p.addLine(to: CGPoint(x: cx + arm, y: cy))

        p.move(to: CGPoint(x: cx, y: cy - arm))
        p.addLine(to: CGPoint(x: cx, y: cy - gap))
        p.move(to: CGPoint(x: cx, y: cy + gap))
        p.addLine(to: CGPoint(x: cx, y: cy + arm))
        return p
    }
}

// MARK: - Live RGB / Luma Histogram Widget

struct HistogramHUDView: View {
    let data: HistogramData

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("HISTOGRAM")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text("RGB/Y")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(.orange.opacity(0.9))
            }

            Canvas { ctx, size in
                // Subtle vertical exposure quarter lines
                for q in 1...3 {
                    let x = size.width * CGFloat(q) / 4.0
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 0))
                    line.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(line, with: .color(.white.opacity(0.12)), lineWidth: 0.6)
                }

                drawChannel(data.red, color: .red.opacity(0.45), ctx: ctx, size: size)
                drawChannel(data.green, color: .green.opacity(0.45), ctx: ctx, size: size)
                drawChannel(data.blue, color: .blue.opacity(0.50), ctx: ctx, size: size)
                drawLine(data.luma, color: .white.opacity(0.90), ctx: ctx, size: size)
            }
            .frame(width: 148, height: 54)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.16), lineWidth: 0.8)
        )
    }

    private func drawChannel(_ bins: [Float], color: Color, ctx: GraphicsContext, size: CGSize) {
        guard bins.count > 1 else { return }
        var path = Path()
        let stepX = size.width / CGFloat(bins.count - 1)
        path.move(to: CGPoint(x: 0, y: size.height))
        for (i, val) in bins.enumerated() {
            let x = CGFloat(i) * stepX
            let y = size.height * (1.0 - CGFloat(val))
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        ctx.fill(path, with: .color(color))
    }

    private func drawLine(_ bins: [Float], color: Color, ctx: GraphicsContext, size: CGSize) {
        guard bins.count > 1 else { return }
        var path = Path()
        let stepX = size.width / CGFloat(bins.count - 1)
        for (i, val) in bins.enumerated() {
            let pt = CGPoint(x: CGFloat(i) * stepX, y: size.height * (1.0 - CGFloat(val)))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        ctx.stroke(path, with: .color(color), lineWidth: 1.2)
    }
}

// MARK: - False Color IRE Scale Legend

struct FalseColorLegendBar: View {
    private let stops: [(String, Color)] = [
        ("0%", Color(red: 0.45, green: 0.14, blue: 0.76)),
        ("10%", Color(red: 0.12, green: 0.33, blue: 0.88)),
        ("42%", Color(red: 0.16, green: 0.78, blue: 0.33)),
        ("65%", Color(red: 0.95, green: 0.51, blue: 0.71)),
        ("80%", Color(red: 0.96, green: 0.86, blue: 0.18)),
        ("92%", Color(red: 0.98, green: 0.51, blue: 0.10)),
        ("100%", Color(red: 0.94, green: 0.13, blue: 0.13))
    ]

    var body: some View {
        HStack(spacing: 4) {
            Text("IRE")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.8))
            ForEach(stops, id: \.0) { label, color in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color)
                        .frame(width: 10, height: 10)
                    Text(label)
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.72), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 0.8))
    }
}
