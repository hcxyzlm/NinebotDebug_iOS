import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Pure keyframe & easing timeline matching Android `GlitchSplashView.java` (`DURATION_MS = 2100`).
public enum GlitchSplashTimeline {
    public static let durationMs: Double = 2100.0
    public static let durationSeconds: Double = durationMs / 1000.0
    public static let recoveryStartMs: Double = 1280.0
    public static let recoveryEndMs: Double = 1530.0

    public static let glitchTimes: [Double] = [
        0, 660, 720, 790, 850, 920, 1000, 1040, 1110, 1200, 1300, 2100
    ]
    public static let glitchIntensities: [Double] = [
        0, 0, 0.76, 0, 0, 1.0, 0, 0, 0.48, 0, 0, 0
    ]
    public static let glitchDirections: [Double] = [
        0, 0, 1.0, 0, 0, -1.0, 0, 0, 0.7, 0, 0, 0
    ]

    public static func clampedProgress(_ fraction: Double) -> Double {
        max(0.0, min(1.0, fraction))
    }

    public static func smoothStep(_ value: Double) -> Double {
        let x = max(0.0, min(1.0, value))
        return x * x * (3.0 - 2.0 * x)
    }

    public static func keyframe(timeMs: Double, values: [Double]) -> Double {
        guard values.count == glitchTimes.count, !values.isEmpty else { return 0.0 }
        let clamped = max(0.0, min(durationMs, timeMs))
        for i in 1..<glitchTimes.count {
            if clamped <= glitchTimes[i] {
                let span = glitchTimes[i] - glitchTimes[i - 1]
                let blend = span > 0 ? smoothStep((clamped - glitchTimes[i - 1]) / span) : 1.0
                return values[i - 1] + (values[i] - values[i - 1]) * blend
            }
        }
        return values[values.count - 1]
    }

    public static func intensity(at progress: Double) -> Double {
        keyframe(timeMs: clampedProgress(progress) * durationMs, values: glitchIntensities)
    }

    public static func direction(at progress: Double) -> Double {
        keyframe(timeMs: clampedProgress(progress) * durationMs, values: glitchDirections)
    }

    public static func recoveryReveal(at progress: Double) -> Double {
        let timeMs = clampedProgress(progress) * durationMs
        return smoothStep((timeMs - recoveryStartMs) / (recoveryEndMs - recoveryStartMs))
    }

    public static func recoveryFill(at progress: Double) -> Double {
        let timeMs = clampedProgress(progress) * durationMs
        return smoothStep((timeMs - recoveryStartMs) / (durationMs - recoveryStartMs))
    }
}

/// Faithfully ports Android `GlitchSplashView.java` (2100ms RGB chromatic aberration, logo tear strips,
/// dropout occlusion blocks, torn wordmark slices, scanlines, viewfinder corners, and crimson recovery bar).
struct GlitchSplashView: View {
    let progress: Double

    private static let titleGlyphs = ["九", "号", "调", "试"]
    private static let slogan = "连接 · 调试 · 自定义"
    private static let credit = "恶世科技"
    private static let haloColor = Color(hex: 0x1D2128)
    private static let rgbCyan = Color(hex: 0x67A4B7)
    private static let recoveryDark = Color(hex: 0xB23543)

    private static let logoTearStrips: [(y: Double, h: Double, shift: Double)] = [
        (0.00, 0.11, -0.13), (0.14, 0.12, 0.19), (0.29, 0.09, -0.21),
        (0.41, 0.13, 0.12), (0.57, 0.08, -0.16), (0.69, 0.14, 0.20),
        (0.86, 0.08, -0.11)
    ]

    private static let logoDropouts: [(x: Double, y: Double, w: Double, h: Double)] = [
        (0.04, 0.20, 0.29, 0.05), (0.62, 0.36, 0.28, 0.043),
        (0.18, 0.62, 0.30, 0.075), (0.72, 0.83, 0.21, 0.034)
    ]

    #if os(iOS)
    private static let logoAssets: LogoChannelCache? = LogoChannelCache.build()
    #endif

    var body: some View {
        Canvas(opaque: true, colorMode: .nonLinear, rendersAsynchronously: false) { context, size in
            let width = size.width
            let height = size.height
            let shortSide = min(width, height)
            guard shortSide > 0 else { return }

            let p = GlitchSplashTimeline.clampedProgress(progress)
            let intensity = GlitchSplashTimeline.intensity(at: p)
            let direction = GlitchSplashTimeline.direction(at: p)

            let centerX = width * 0.5
            let centerY = height * (width > height ? 0.61 : 0.55)
            let hairline = max(1.0, shortSide * 0.001)

            let logoSize = shortSide * 0.42
            let logoBottom = centerY - shortSide * 0.125
            let logoRect = CGRect(
                x: centerX - logoSize * 0.5,
                y: logoBottom - logoSize,
                width: logoSize,
                height: logoSize
            )
            let stageRect = CGRect(
                x: centerX - shortSide * 0.44,
                y: centerY - shortSide * 0.15,
                width: shortSide * 0.88,
                height: shortSide * 0.30
            )

            // 1. Background + Radial Halo + Subtle CRT Scanlines
            drawBackground(
                in: &context,
                size: size,
                shortSide: shortSide,
                centerX: centerX,
                haloY: (centerY + logoRect.midY) * 0.5,
                hairline: hairline
            )

            // 2. Viewfinder Corner Frame Brackets
            drawFrame(in: &context, stage: stageRect, shortSide: shortSide, hairline: hairline, intensity: intensity)

            // 3. Glitch Logo Layer (RGB split + horizontal tear strips + dropouts)
            drawLogo(
                in: &context,
                logoRect: logoRect,
                shortSide: shortSide,
                hairline: hairline,
                intensity: intensity,
                direction: direction
            )

            // 4. Wordmark Layout Measurement & RGB Chromatic Aberration + Main Text
            let titleFontSize = shortSide * 0.145
            let glyphGap = titleFontSize * 0.06
            let font = Font.system(size: titleFontSize, weight: .medium)
            let sampleWidth = context.resolve(Text("九").font(font)).measure(in: size).width
            let totalTitleWidth = sampleWidth * CGFloat(Self.titleGlyphs.count) + glyphGap * CGFloat(Self.titleGlyphs.count - 1)
            let titleLeft = centerX - totalTitleWidth * 0.5
            let titleHeight = titleFontSize * 0.96
            let titleRect = CGRect(
                x: titleLeft,
                y: centerY - titleHeight * 0.5,
                width: totalTitleWidth,
                height: titleHeight
            )

            if intensity > 0.001 {
                let split = shortSide * 0.009 * intensity
                drawWordmark(
                    in: &context,
                    titleRect: titleRect,
                    glyphAdvance: sampleWidth + glyphGap,
                    font: font,
                    dx: -split,
                    dy: hairline * direction,
                    color: AppTheme.accent.opacity((110.0 * intensity) / 255.0)
                )
                drawWordmark(
                    in: &context,
                    titleRect: titleRect,
                    glyphAdvance: sampleWidth + glyphGap,
                    font: font,
                    dx: split,
                    dy: -hairline * direction,
                    color: Self.rgbCyan.opacity((100.0 * intensity) / 255.0)
                )
            }

            let jitterX = shortSide * 0.0021 * direction
            let jitterY = shortSide * 0.0008 * intensity
            drawWordmark(
                in: &context,
                titleRect: titleRect,
                glyphAdvance: sampleWidth + glyphGap,
                font: font,
                dx: jitterX,
                dy: jitterY,
                color: AppTheme.text
            )

            // 5. Torn Text Slices & Glitch Signal Fragments
            if intensity > 0.001 {
                drawSignalLayer(
                    in: &context,
                    titleRect: titleRect,
                    stage: stageRect,
                    centerX: centerX,
                    centerY: centerY,
                    shortSide: shortSide,
                    hairline: hairline,
                    glyphAdvance: sampleWidth + glyphGap,
                    font: font,
                    intensity: intensity,
                    direction: direction
                )
            }

            // 6. Recovery Layer (Slogan + Crimson Progress Bar)
            drawRecoveryLayer(
                in: &context,
                progress: p,
                centerX: centerX,
                centerY: centerY,
                shortSide: shortSide
            )

            // 7. Bottom Brand Credit ("恶世科技")
            let creditText = context.resolve(
                Text(Self.credit)
                    .font(.system(size: max(10, shortSide * 0.022), weight: .regular))
                    .foregroundColor(AppTheme.muted.opacity(173.0 / 255.0))
            )
            context.draw(
                creditText,
                at: CGPoint(x: centerX, y: height - shortSide * 0.035),
                anchor: .bottom
            )
        }
        .accessibilityLabel("九号调试，连接 · 调试 · 自定义，恶世科技")
    }

    private func drawBackground(
        in context: inout GraphicsContext,
        size: CGSize,
        shortSide: CGFloat,
        centerX: CGFloat,
        haloY: CGFloat,
        hairline: CGFloat
    ) {
        let fullRect = CGRect(origin: .zero, size: size)
        context.fill(Path(fullRect), with: .color(AppTheme.bg))
        context.fill(
            Path(fullRect),
            with: .radialGradient(
                Gradient(colors: [Self.haloColor, AppTheme.bg]),
                center: CGPoint(x: centerX, y: haloY),
                startRadius: 0,
                endRadius: shortSide * 0.74
            )
        )

        let spacing = shortSide / 86.0
        var scanPath = Path()
        var y = spacing * 0.5
        while y < size.height {
            scanPath.move(to: CGPoint(x: 0, y: y))
            scanPath.addLine(to: CGPoint(x: size.width, y: y))
            y += spacing
        }
        context.stroke(
            scanPath,
            with: .color(Color(hex: 0xF4F6FA, alpha: 8.0 / 255.0)),
            lineWidth: max(1.0, hairline * 0.6)
        )
    }

    private func drawFrame(
        in context: inout GraphicsContext,
        stage: CGRect,
        shortSide: CGFloat,
        hairline: CGFloat,
        intensity: Double
    ) {
        let corner = shortSide * 0.056
        var mutedPath = Path()
        // Top-left
        mutedPath.move(to: CGPoint(x: stage.minX, y: stage.minY + corner))
        mutedPath.addLine(to: CGPoint(x: stage.minX, y: stage.minY))
        mutedPath.addLine(to: CGPoint(x: stage.minX + corner, y: stage.minY))
        // Top-right
        mutedPath.move(to: CGPoint(x: stage.maxX - corner, y: stage.minY))
        mutedPath.addLine(to: CGPoint(x: stage.maxX, y: stage.minY))
        mutedPath.addLine(to: CGPoint(x: stage.maxX, y: stage.minY + corner))
        // Bottom-left
        mutedPath.move(to: CGPoint(x: stage.minX, y: stage.maxY - corner))
        mutedPath.addLine(to: CGPoint(x: stage.minX, y: stage.maxY))
        mutedPath.addLine(to: CGPoint(x: stage.minX + corner, y: stage.maxY))
        // Bottom-right
        mutedPath.move(to: CGPoint(x: stage.maxX - corner, y: stage.maxY))
        mutedPath.addLine(to: CGPoint(x: stage.maxX, y: stage.maxY))
        mutedPath.addLine(to: CGPoint(x: stage.maxX, y: stage.maxY - corner))

        context.stroke(mutedPath, with: .color(AppTheme.muted.opacity(56.0 / 255.0)), lineWidth: hairline)

        var accentPath = Path()
        accentPath.move(to: CGPoint(x: stage.minX, y: stage.minY))
        accentPath.addLine(to: CGPoint(x: stage.minX + corner * 0.43, y: stage.minY))
        accentPath.move(to: CGPoint(x: stage.maxX - corner * 0.43, y: stage.maxY))
        accentPath.addLine(to: CGPoint(x: stage.maxX, y: stage.maxY))
        context.stroke(
            accentPath,
            with: .color(AppTheme.accent.opacity((140.0 - 65.0 * intensity) / 255.0)),
            lineWidth: hairline
        )
    }

    private func drawLogo(
        in context: inout GraphicsContext,
        logoRect: CGRect,
        shortSide: CGFloat,
        hairline: CGFloat,
        intensity: Double,
        direction: Double
    ) {
        #if os(iOS)
        guard let assets = Self.logoAssets else { return }
        let dx = shortSide * 0.009 * direction
        let dy = -shortSide * 0.003 * intensity

        context.drawLayer { layer in
            layer.translateBy(x: dx, y: dy)
            layer.stroke(
                Path(logoRect),
                with: .color(AppTheme.border.opacity(145.0 / 255.0)),
                lineWidth: hairline
            )

            if intensity <= 0.001 {
                layer.draw(Image(uiImage: assets.original), in: logoRect)
                return
            }

            // Chromatic aberration RGB channel split with additive blending
            let shift = shortSide * 0.035 * intensity
            layer.drawLayer { rgbLayer in
                rgbLayer.opacity = (255.0 - 132.0 * intensity) / 255.0
                rgbLayer.draw(Image(uiImage: assets.original), in: logoRect)

                rgbLayer.blendMode = .plusLighter
                rgbLayer.opacity = (220.0 * intensity) / 255.0
                rgbLayer.draw(Image(uiImage: assets.red), in: logoRect.offsetBy(dx: -shift, dy: 0))
                rgbLayer.draw(Image(uiImage: assets.cyan), in: logoRect.offsetBy(dx: shift, dy: 0))
            }

            // Horizontal tear strips
            let size = logoRect.width
            let sign: CGFloat = direction < 0 ? -1.0 : 1.0
            let fullImage = assets.original
            for strip in Self.logoTearStrips {
                let top = logoRect.minY + size * strip.y
                let stripHeight = size * strip.h
                let stripShift = size * strip.shift * intensity * sign
                let cutout = CGRect(x: logoRect.minX, y: top, width: size, height: stripHeight)
                layer.fill(Path(cutout), with: .color(Color.black.opacity((225.0 * intensity) / 255.0)))

                let destRect = CGRect(x: logoRect.minX + stripShift, y: top, width: size, height: stripHeight)
                layer.drawLayer { stripLayer in
                    stripLayer.clip(to: Path(destRect))
                    stripLayer.opacity = intensity
                    stripLayer.draw(Image(uiImage: fullImage), in: logoRect.offsetBy(dx: stripShift, dy: 0))
                }
                let accentColor = strip.shift < 0 ? AppTheme.accent : Self.rgbCyan
                let edgeRect = CGRect(x: destRect.minX, y: destRect.maxY - hairline, width: size, height: hairline)
                layer.fill(Path(edgeRect), with: .color(accentColor.opacity((150.0 * intensity) / 255.0)))
            }

            // Dropout blocks
            for (idx, dropout) in Self.logoDropouts.enumerated() {
                let rect = CGRect(
                    x: logoRect.minX + dropout.x * size,
                    y: logoRect.minY + dropout.y * size,
                    width: dropout.w * size,
                    height: dropout.h * size
                )
                layer.fill(Path(rect), with: .color(Color.black.opacity((235.0 * intensity) / 255.0)))
                let barColor = idx.isMultiple(of: 2) ? AppTheme.accent : Self.rgbCyan
                let bar = CGRect(
                    x: rect.minX,
                    y: rect.maxY - hairline * 2.0,
                    width: rect.width * 0.4,
                    height: hairline * 2.0
                )
                layer.fill(Path(bar), with: .color(barColor.opacity((185.0 * intensity) / 255.0)))
            }
        }
        #endif
    }

    private func drawWordmark(
        in context: inout GraphicsContext,
        titleRect: CGRect,
        glyphAdvance: CGFloat,
        font: Font,
        dx: CGFloat,
        dy: CGFloat,
        color: Color
    ) {
        for (i, glyph) in Self.titleGlyphs.enumerated() {
            let resolved = context.resolve(Text(glyph).font(font).foregroundColor(color))
            let pt = CGPoint(
                x: titleRect.minX + CGFloat(i) * glyphAdvance + dx,
                y: titleRect.midY + dy
            )
            context.draw(resolved, at: pt, anchor: .leading)
        }
    }

    private func drawSignalLayer(
        in context: inout GraphicsContext,
        titleRect: CGRect,
        stage: CGRect,
        centerX: CGFloat,
        centerY: CGFloat,
        shortSide: CGFloat,
        hairline: CGFloat,
        glyphAdvance: CGFloat,
        font: Font,
        intensity: Double,
        direction: Double
    ) {
        let displacement = shortSide * 0.012 * direction
        drawTornSlice(
            in: &context,
            titleRect: titleRect,
            top: titleRect.minY + titleRect.height * 0.28,
            height: max(hairline, titleRect.height * 0.055),
            displacement: displacement,
            shortSide: shortSide,
            glyphAdvance: glyphAdvance,
            font: font,
            intensity: intensity
        )
        drawTornSlice(
            in: &context,
            titleRect: titleRect,
            top: titleRect.minY + titleRect.height * 0.69,
            height: max(hairline, titleRect.height * 0.035),
            displacement: -displacement * 0.62,
            shortSide: shortSide,
            glyphAdvance: glyphAdvance,
            font: font,
            intensity: intensity * 0.8
        )

        let blockHeight = max(hairline, shortSide * 0.004)
        let leftBlock = CGRect(
            x: titleRect.minX - shortSide * 0.029,
            y: titleRect.minY + titleRect.height * 0.30,
            width: shortSide * 0.023,
            height: blockHeight
        )
        context.fill(Path(leftBlock), with: .color(AppTheme.accent.opacity((120.0 * intensity) / 255.0)))

        let rightBlock = CGRect(
            x: titleRect.maxX + shortSide * 0.006,
            y: titleRect.minY + titleRect.height * 0.70,
            width: shortSide * 0.027,
            height: blockHeight
        )
        context.fill(Path(rightBlock), with: .color(Self.rgbCyan.opacity((100.0 * intensity) / 255.0)))

        let lineY = centerY + shortSide * 0.085
        let barColor = AppTheme.muted.opacity((45.0 * intensity) / 255.0)
        let leftBar = CGRect(
            x: stage.minX + shortSide * 0.09,
            y: lineY,
            width: max(0, (centerX - shortSide * 0.11) - (stage.minX + shortSide * 0.09)),
            height: hairline
        )
        let rightBar = CGRect(
            x: centerX + shortSide * 0.16,
            y: lineY,
            width: max(0, (stage.maxX - shortSide * 0.09) - (centerX + shortSide * 0.16)),
            height: hairline
        )
        context.fill(Path(leftBar), with: .color(barColor))
        context.fill(Path(rightBar), with: .color(barColor))
    }

    private func drawTornSlice(
        in context: inout GraphicsContext,
        titleRect: CGRect,
        top: CGFloat,
        height: CGFloat,
        displacement: CGFloat,
        shortSide: CGFloat,
        glyphAdvance: CGFloat,
        font: Font,
        intensity: Double
    ) {
        let clipRect = CGRect(
            x: titleRect.minX - shortSide * 0.025,
            y: top,
            width: titleRect.width + shortSide * 0.05,
            height: height
        )
        context.drawLayer { sliceLayer in
            sliceLayer.clip(to: Path(clipRect))
            let bgBand = CGRect(x: titleRect.minX, y: top, width: titleRect.width, height: height)
            sliceLayer.fill(Path(bgBand), with: .color(AppTheme.bg.opacity((105.0 * intensity) / 255.0)))
            drawWordmark(
                in: &sliceLayer,
                titleRect: titleRect,
                glyphAdvance: glyphAdvance,
                font: font,
                dx: displacement,
                dy: 0,
                color: AppTheme.text.opacity((134.0 * intensity) / 255.0)
            )
        }
    }

    private func drawRecoveryLayer(
        in context: inout GraphicsContext,
        progress: Double,
        centerX: CGFloat,
        centerY: CGFloat,
        shortSide: CGFloat
    ) {
        let reveal = GlitchSplashTimeline.recoveryReveal(at: progress)
        guard reveal > 0 else { return }

        let sloganText = context.resolve(
            Text(Self.slogan)
                .font(.system(size: max(12, shortSide * 0.033), weight: .regular))
                .foregroundColor(AppTheme.muted.opacity(reveal))
        )
        context.draw(sloganText, at: CGPoint(x: centerX, y: centerY + shortSide * 0.135), anchor: .center)

        let barWidth = shortSide * 0.27
        let left = centerX - barWidth * 0.5
        let barY = centerY + shortSide * 0.19
        let barHeight = max(2.0, shortSide * 0.003)
        let trackRect = CGRect(x: left, y: barY, width: barWidth, height: barHeight)
        let radius = barHeight * 0.5
        context.fill(
            Path(roundedRect: trackRect, cornerRadius: radius),
            with: .color(AppTheme.border.opacity((210.0 * reveal) / 255.0))
        )

        let fill = GlitchSplashTimeline.recoveryFill(at: progress)
        let fillWidth = barWidth * fill
        guard fillWidth > 0 else { return }
        let fillRect = CGRect(x: left, y: barY, width: fillWidth, height: barHeight)
        context.fill(
            Path(roundedRect: fillRect, cornerRadius: radius),
            with: .linearGradient(
                Gradient(colors: [
                    Self.recoveryDark.opacity(reveal),
                    AppTheme.accent.opacity(reveal)
                ]),
                startPoint: CGPoint(x: left, y: barY),
                endPoint: CGPoint(x: left + barWidth, y: barY)
            )
        )
    }
}

#if os(iOS)
private struct LogoChannelCache {
    let original: UIImage
    let red: UIImage
    let cyan: UIImage

    static func build() -> LogoChannelCache? {
        guard let original = UIImage(named: "AppIconEye"),
              let cgImage = original.cgImage else {
            return nil
        }
        let red = channelFiltered(cgImage, rScale: 1.7, gScale: 0.0, bScale: 0.0) ?? original
        let cyan = channelFiltered(cgImage, rScale: 0.0, gScale: 1.35, bScale: 1.55) ?? original
        return LogoChannelCache(original: original, red: red, cyan: cyan)
    }

    private static func channelFiltered(
        _ cgImage: CGImage,
        rScale: Double,
        gScale: Double,
        bScale: Double
    ) -> UIImage? {
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let r = min(255.0, Double(buffer[i]) * rScale)
            let g = min(255.0, Double(buffer[i + 1]) * gScale)
            let b = min(255.0, Double(buffer[i + 2]) * bScale)
            buffer[i] = UInt8(r)
            buffer[i + 1] = UInt8(g)
            buffer[i + 2] = UInt8(b)
        }
        guard let out = ctx.makeImage() else { return nil }
        return UIImage(cgImage: out)
    }
}
#endif
