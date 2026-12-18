import SwiftUI

/// Bespoke HSV color editor faithfully restoring Android's `LightingColorPanel.java`:
/// - 2D Saturation/Value gradient rounded square + spectrum Hue bar with dual-ring crosshair markers
/// - 52×52 live swatch preview + `#` + 6-char uppercase monospace HEX editor
/// - 2×4 quick preset color swatches matching Android's exact 8 presets
struct LightingColorPanelView: View {
    let label: String
    @Binding var r: UInt8
    @Binding var g: UInt8
    @Binding var b: UInt8
    var isDisabled: Bool = false

    @State private var hue: Double = 335.0
    @State private var saturation: Double = 0.59
    @State private var brightness: Double = 1.0
    @State private var hexInput: String = "FF69B4"
    @State private var hexError: String? = nil

    private static let presetColors: [UInt32] = [
        0xFF69B4, 0xFF303D, 0xFFD740, 0x39E998,
        0x27B8FF, 0x9C66FF, 0xFFFFFF, 0x000000
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(AppTheme.muted)

            // 2D Saturation × Value Gradient Square
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let h = max(1, geo.size.height)
                let pureHue = Color(hue: hue / 360.0, saturation: 1.0, brightness: 1.0)

                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white, pureHue],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.clear, .black],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(AppTheme.border, lineWidth: 1)

                    crosshairMarker
                        .position(
                            x: min(w, max(0, saturation * w)),
                            y: min(h, max(0, (1.0 - brightness) * h))
                        )
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            guard !isDisabled else { return }
                            saturation = min(1, max(0, drag.location.x / w))
                            brightness = 1.0 - min(1, max(0, drag.location.y / h))
                            pushHsvToRgb()
                        }
                )
            }
            .frame(height: 176)

            // Spectrum Hue Bar
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.red, .yellow, .green, .cyan, .blue, Color(hex: 0xFF00FF), .red],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(AppTheme.border, lineWidth: 1)
                        )

                    crosshairMarker
                        .position(
                            x: min(w, max(0, (hue / 360.0) * w)),
                            y: geo.size.height / 2
                        )
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            guard !isDisabled else { return }
                            let fraction = min(1, max(0, drag.location.x / w))
                            hue = fraction * 359.999
                            pushHsvToRgb()
                        }
                )
            }
            .frame(height: 24)
            .padding(.top, 2)

            // Color Preview + # + HEX Input
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(r: r, g: g, b: b))
                    .frame(width: 52, height: 52)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )

                Text("#")
                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                    .foregroundColor(AppTheme.muted)

                TextField("RRGGBB", text: $hexInput)
                    .font(.system(size: 16, weight: .medium, design: .monospaced))
                    .foregroundColor(AppTheme.text)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .disabled(isDisabled)
                    .padding(.horizontal, 14)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(hexError == nil ? AppTheme.border : AppTheme.error, lineWidth: 1)
                    )
                    .onChange(of: hexInput) { newVal in
                        let filtered = String(newVal.uppercased().filter { "0123456789ABCDEF".contains($0) }.prefix(6))
                        if filtered != newVal {
                            hexInput = filtered
                            return
                        }
                        if filtered.count == 6, let parsed = UInt32(filtered, radix: 16) {
                            hexError = nil
                            let nr = UInt8((parsed >> 16) & 0xFF)
                            let ng = UInt8((parsed >> 8) & 0xFF)
                            let nb = UInt8(parsed & 0xFF)
                            if nr != r || ng != g || nb != b {
                                r = nr; g = ng; b = nb
                                syncHsvFromRgb(updateText: false)
                            }
                        } else if !filtered.isEmpty {
                            hexError = "请输入 6 位 RGB 色值"
                        }
                    }
            }
            .padding(.top, 2)

            if let hexError {
                Text(hexError)
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.error)
            }

            // 2×4 Quick Swatches
            VStack(spacing: 8) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(0..<4, id: \.self) { col in
                            let hex = Self.presetColors[row * 4 + col]
                            Button {
                                guard !isDisabled else { return }
                                AppTheme.hapticSelection()
                                r = UInt8((hex >> 16) & 0xFF)
                                g = UInt8((hex >> 8) & 0xFF)
                                b = UInt8(hex & 0xFF)
                                syncHsvFromRgb(updateText: true)
                            } label: {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color(hex: hex))
                                    .frame(height: 44)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(AppTheme.border, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(PressScaleButtonStyle())
                            .disabled(isDisabled)
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
        .opacity(isDisabled ? 0.55 : 1.0)
        .onAppear {
            syncHsvFromRgb(updateText: true)
        }
        .onChange(of: r) { _ in syncIfExternal() }
        .onChange(of: g) { _ in syncIfExternal() }
        .onChange(of: b) { _ in syncIfExternal() }
    }

    private var crosshairMarker: some View {
        ZStack {
            Circle()
                .stroke(AppTheme.bg, lineWidth: 4)
                .frame(width: 16, height: 16)
            Circle()
                .stroke(Color.white, lineWidth: 2)
                .frame(width: 16, height: 16)
        }
    }

    private func syncIfExternal() {
        let formatted = String(format: "%02X%02X%02X", r, g, b)
        if hexInput.uppercased() != formatted {
            syncHsvFromRgb(updateText: true)
        }
    }

    private func pushHsvToRgb() {
        let rgb = Self.hsvToRgb(h: hue, s: saturation, v: brightness)
        r = rgb.r; g = rgb.g; b = rgb.b
        hexInput = String(format: "%02X%02X%02X", r, g, b)
        hexError = nil
    }

    private func syncHsvFromRgb(updateText: Bool) {
        let hsv = Self.rgbToHsv(r: r, g: g, b: b)
        if hsv.s > 0.001 { hue = hsv.h }
        saturation = hsv.s
        brightness = hsv.v
        if updateText {
            hexInput = String(format: "%02X%02X%02X", r, g, b)
            hexError = nil
        }
    }

    private static func rgbToHsv(r: UInt8, g: UInt8, b: UInt8) -> (h: Double, s: Double, v: Double) {
        let rf = Double(r) / 255.0
        let gf = Double(g) / 255.0
        let bf = Double(b) / 255.0
        let maxC = max(rf, gf, bf)
        let minC = min(rf, gf, bf)
        let delta = maxC - minC

        var h = 0.0
        if delta > 0.0001 {
            if maxC == rf {
                h = 60.0 * (((gf - bf) / delta).truncatingRemainder(dividingBy: 6.0))
            } else if maxC == gf {
                h = 60.0 * (((bf - rf) / delta) + 2.0)
            } else {
                h = 60.0 * (((rf - gf) / delta) + 4.0)
            }
            if h < 0 { h += 360.0 }
        }
        let s = maxC <= 0.0001 ? 0.0 : (delta / maxC)
        return (h, s, maxC)
    }

    private static func hsvToRgb(h: Double, s: Double, v: Double) -> (r: UInt8, g: UInt8, b: UInt8) {
        let c = v * s
        let x = c * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = v - c
        let (rf, gf, bf): (Double, Double, Double)
        switch h {
        case 0..<60: (rf, gf, bf) = (c, x, 0)
        case 60..<120: (rf, gf, bf) = (x, c, 0)
        case 120..<180: (rf, gf, bf) = (0, c, x)
        case 180..<240: (rf, gf, bf) = (0, x, c)
        case 240..<300: (rf, gf, bf) = (x, 0, c)
        default: (rf, gf, bf) = (c, 0, x)
        }
        return (
            UInt8(min(255, max(0, Int(((rf + m) * 255.0).rounded())))),
            UInt8(min(255, max(0, Int(((gf + m) * 255.0).rounded())))),
            UInt8(min(255, max(0, Int(((bf + m) * 255.0).rounded()))))
        )
    }
}
