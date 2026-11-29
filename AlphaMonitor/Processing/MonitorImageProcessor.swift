import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics
import Metal

/// GPU-accelerated field monitor pipeline using Metal-backed CoreImage.
/// Implements Focus Peaking, Zebra Stripes, False Color (IRE), Flip/Mirror, Monochrome, and RGB/Luma Histogram.
final class MonitorImageProcessor {

    private let ciContext: CIContext
    private let falseColorGradient: CIImage
    private let zebraStripePattern: CIImage
    private var frameCounter: Int = 0

    init() {
        if let device = MTLCreateSystemDefaultDevice() {
            self.ciContext = CIContext(mtlDevice: device, options: [
                .workingColorSpace: CGColorSpaceCreateDeviceRGB(),
                .cacheIntermediates: false
            ])
        } else {
            self.ciContext = CIContext(options: [.useSoftwareRenderer: false])
        }

        self.falseColorGradient = Self.makeFalseColorLUTImage()
        self.zebraStripePattern = Self.makeZebraPatternImage()
    }

    /// Processes a single `CIImage` frame according to the active monitor tools and returns
    /// a display-ready `CGImage` plus optional updated `HistogramData`.
    func process(
        image source: CIImage,
        settings: MonitorSettings
    ) -> (cgImage: CGImage?, histogram: HistogramData?) {
        frameCounter += 1

        // Compute histogram from the unmodified source every 3rd frame to keep latency ultra-low
        var histogram: HistogramData? = nil
        if settings.histogramEnabled && (frameCounter % 3 == 1) {
            histogram = computeHistogram(from: source)
        }

        var working = source

        // 1. Flip / Mirror transforms (origin-normalized)
        if settings.flipHorizontal || settings.flipVertical {
            let ext = working.extent
            var transform = CGAffineTransform.identity
            if settings.flipHorizontal {
                transform = transform
                    .translatedBy(x: ext.width, y: 0)
                    .scaledBy(x: -1, y: 1)
            }
            if settings.flipVertical {
                transform = transform
                    .translatedBy(x: 0, y: ext.height)
                    .scaledBy(x: 1, y: -1)
            }
            working = working.transformed(by: transform)
            working = working.transformed(
                by: CGAffineTransform(translationX: -working.extent.origin.x, y: -working.extent.origin.y)
            )
        }

        let extent = working.extent

        // 2. False Color (takes precedence over monochrome)
        if settings.falseColorEnabled {
            working = applyFalseColor(to: working)
        } else if settings.monochrome {
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = working
            if let out = mono.outputImage {
                working = out
            }
        }

        // 3. Zebra Overexposure Stripes (skipped when False Color is active to avoid visual clutter)
        if settings.zebraEnabled && !settings.falseColorEnabled {
            working = applyZebra(to: working, threshold: Float(settings.zebraThreshold.rawValue), extent: extent)
        }

        // 4. Focus Peaking Edge Overlay
        if settings.focusPeakingEnabled {
            working = applyFocusPeaking(
                to: working,
                settings: settings,
                extent: extent
            )
        }

        let cgImage = ciContext.createCGImage(working, from: extent)
        return (cgImage, histogram)
    }

    // MARK: - Focus Peaking

    private func applyFocusPeaking(
        to base: CIImage,
        settings: MonitorSettings,
        extent: CGRect
    ) -> CIImage {
        // Compute edges on the already-flipped working image (or grayscale copy)
        let edges = CIFilter.edges()
        edges.inputImage = base
        edges.intensity = Float(1.5 + settings.focusPeakingSensitivity * 7.5)
        guard let edgeImage = edges.outputImage?.cropped(to: extent) else { return base }

        // Convert edge luminance into a sharp alpha mask tinted with the selected peaking color
        let rgb = settings.focusPeakingColor.rgb
        let bias = CGFloat(-(0.42 - settings.focusPeakingSensitivity * 0.28))

        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = edgeImage
        matrix.rVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        // Use luma of edge output to drive alpha sharply
        matrix.aVector = CIVector(x: 1.4, y: 1.4, z: 1.4, w: 0)
        matrix.biasVector = CIVector(x: rgb.r, y: rgb.g, z: rgb.b, w: bias)

        guard let tintedEdges = matrix.outputImage?.cropped(to: extent) else { return base }

        let composite = CIFilter.sourceOverCompositing()
        composite.inputImage = tintedEdges
        composite.backgroundImage = base
        return composite.outputImage?.cropped(to: extent) ?? base
    }

    // MARK: - Zebra Stripes

    private func applyZebra(to base: CIImage, threshold: Float, extent: CGRect) -> CIImage {
        // Build a hard luminance mask: alpha = clamp((luma - threshold) * 35, 0, 1)
        let gain: CGFloat = 35.0
        let bias: CGFloat = -CGFloat(threshold) * gain

        let lumaMaskFilter = CIFilter.colorMatrix()
        lumaMaskFilter.inputImage = base
        lumaMaskFilter.rVector = CIVector(x: 0.2126 * gain, y: 0.7152 * gain, z: 0.0722 * gain, w: 0)
        lumaMaskFilter.gVector = CIVector(x: 0.2126 * gain, y: 0.7152 * gain, z: 0.0722 * gain, w: 0)
        lumaMaskFilter.bVector = CIVector(x: 0.2126 * gain, y: 0.7152 * gain, z: 0.0722 * gain, w: 0)
        lumaMaskFilter.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        lumaMaskFilter.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)

        guard let mask = lumaMaskFilter.outputImage?.cropped(to: extent) else { return base }

        let stripes = zebraStripePattern.cropped(to: extent)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = stripes
        blend.backgroundImage = base
        blend.maskImage = mask
        return blend.outputImage?.cropped(to: extent) ?? base
    }

    // MARK: - False Color (IRE Cinematography Map)

    private func applyFalseColor(to base: CIImage) -> CIImage {
        let colorMap = CIFilter.colorMap()
        colorMap.inputImage = base
        colorMap.gradientImage = falseColorGradient
        return colorMap.outputImage?.cropped(to: base.extent) ?? base
    }

    // MARK: - Fast RGB / Luma Histogram

    private func computeHistogram(from source: CIImage) -> HistogramData {
        let targetW = 128
        let targetH = 85
        let scaleX = CGFloat(targetW) / max(1, source.extent.width)
        let scaleY = CGFloat(targetH) / max(1, source.extent.height)
        let small = source
            .transformed(by: CGAffineTransform(translationX: -source.extent.origin.x, y: -source.extent.origin.y))
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        let bytesPerRow = targetW * 4
        var buffer = [UInt8](repeating: 0, count: targetH * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        ciContext.render(
            small,
            toBitmap: &buffer,
            rowBytes: bytesPerRow,
            bounds: CGRect(x: 0, y: 0, width: targetW, height: targetH),
            format: .RGBA8,
            colorSpace: colorSpace
        )

        let bins = 64
        var lumaBins = [Int](repeating: 0, count: bins)
        var rBins = [Int](repeating: 0, count: bins)
        var gBins = [Int](repeating: 0, count: bins)
        var bBins = [Int](repeating: 0, count: bins)

        let pixelCount = targetW * targetH
        for i in 0..<pixelCount {
            let idx = i * 4
            let r = Int(buffer[idx])
            let g = Int(buffer[idx + 1])
            let b = Int(buffer[idx + 2])
            let luma = (54 * r + 183 * g + 19 * b) >> 8

            rBins[r >> 2] += 1
            gBins[g >> 2] += 1
            bBins[b >> 2] += 1
            lumaBins[min(63, luma >> 2)] += 1
        }

        let maxLuma = Float(max(1, lumaBins.max() ?? 1))
        let maxRGB = Float(max(1, max(rBins.max() ?? 1, max(gBins.max() ?? 1, bBins.max() ?? 1))))

        return HistogramData(
            luma: lumaBins.map { min(1, Float($0) / maxLuma) },
            red: rBins.map { min(1, Float($0) / maxRGB) },
            green: gBins.map { min(1, Float($0) / maxRGB) },
            blue: bBins.map { min(1, Float($0) / maxRGB) }
        )
    }

    // MARK: - Static Pattern & LUT Builders

    private static func makeFalseColorLUTImage() -> CIImage {
        let width = 256
        var pixels = [UInt8](repeating: 255, count: width * 4)

        for i in 0..<width {
            let ire = Double(i) / 255.0 * 100.0
            let rgb: (UInt8, UInt8, UInt8)
            switch ire {
            case ..<5:       rgb = (115, 35, 195)  // Purple — Crushed shadows
            case 5..<15:     rgb = (30, 85, 225)   // Deep Blue — Dark shadows
            case 15..<38:    rgb = (65, 65, 72)    // Dark Neutral Grey
            case 38..<48:    rgb = (40, 200, 85)   // Green — Middle Grey (18%)
            case 48..<60:    rgb = (140, 140, 146) // Light Neutral Grey
            case 60..<72:    rgb = (242, 130, 180) // Pink — Caucasian/Bright Skin Tone
            case 72..<88:    rgb = (245, 220, 45)  // Yellow — Bright Highlights
            case 88..<95:    rgb = (250, 130, 25)  // Orange — Near Clip
            default:         rgb = (240, 32, 32)   // Red — Clipped Highlights
            }
            pixels[i * 4] = rgb.0
            pixels[i * 4 + 1] = rgb.1
            pixels[i * 4 + 2] = rgb.2
            pixels[i * 4 + 3] = 255
        }

        let data = Data(pixels)
        return CIImage(
            bitmapData: data,
            bytesPerRow: width * 4,
            size: CGSize(width: width, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
    }

    private static func makeZebraPatternImage() -> CIImage {
        let stripes = CIFilter.stripesGenerator()
        stripes.color0 = CIColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 0.90)
        stripes.color1 = CIColor(red: 1.0, green: 0.96, blue: 0.25, alpha: 0.90)
        stripes.width = 7.0
        stripes.sharpness = 0.95
        let base = stripes.outputImage ?? CIImage(color: .yellow)
        return base.transformed(by: CGAffineTransform(rotationAngle: .pi / 4.0))
    }
}
