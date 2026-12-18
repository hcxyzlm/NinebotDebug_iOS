import SwiftUI

/// Faithfully restores Android `LightingEditorDialog.java`:
/// 5-mode crimson pill selector, 1–10 Hz strobe slider, custom HSV color panel(s),
/// Running-light -> PowerPeak navigation row, apply & restore defaults.
struct LightingEditorSheet: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @Environment(\.dismiss) private var dismiss

    let zone: LightingProtocol.Zone
    let onOpenPowerPeak: () -> Void

    @State private var mode: LightingProtocol.Mode = .breathing
    @State private var strobeHz: Double = 4
    @State private var r1: UInt8 = 255
    @State private var g1: UInt8 = 105
    @State private var b1: UInt8 = 180
    @State private var r2: UInt8 = 0
    @State private var g2: UInt8 = 215
    @State private var b2: UInt8 = 255
    @State private var isBusy = false
    @State private var footerMessage = "设置仅本次开机有效"

    private static let modeItems: [(LightingProtocol.Mode, String)] = [
        (.solid, "常亮"),
        (.strobe, "爆闪"),
        (.breathing, "呼吸"),
        (.alternating, "交替"),
        (.rainbow, "彩虹")
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Button {
                    if !isBusy { dismiss() }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(AppTheme.text)
                        .frame(width: 44, height: 48)
                }
                Text(zone.title)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(AppTheme.text)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("灯效")
                            .font(.system(size: 13))
                            .foregroundColor(AppTheme.muted)

                        CrimsonModeSegmentPicker(
                            items: Self.modeItems,
                            selection: $mode,
                            isDisabled: isBusy
                        ) { selected in
                            if selected == .alternating && r1 == r2 && g1 == g2 && b1 == b2 {
                                let distinct = LightingProtocol.distinctSecondColor(zone: zone, r: r1, g: g1, b: b1)
                                r2 = distinct.r; g2 = distinct.g; b2 = distinct.b
                            }
                        }
                    }

                    if mode == .strobe {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("爆闪频率")
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.muted)
                                Spacer()
                                Text("\(Int(strobeHz)) Hz")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(AppTheme.text)
                            }
                            SleekSlider(value: $strobeHz, range: 1...10, step: 1, isDisabled: isBusy)
                        }
                    }

                    if mode != .rainbow {
                        LightingColorPanelView(
                            label: mode == .alternating ? "颜色1" : "颜色",
                            r: $r1, g: $g1, b: $b1,
                            isDisabled: isBusy
                        )
                    }

                    if mode == .alternating {
                        LightingColorPanelView(
                            label: "颜色2",
                            r: $r2, g: $g2, b: $b2,
                            isDisabled: isBusy
                        )
                    }

                    Text(effectHint)
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.muted)

                    if zone == .running {
                        Button {
                            guard !isBusy else { return }
                            AppTheme.hapticImpact(.light)
                            dismiss()
                            onOpenPowerPeak()
                        } label: {
                            HStack {
                                Text("功率触发灯效")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(AppTheme.text)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(AppTheme.muted)
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 58)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(AppTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(AppTheme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(PressScaleButtonStyle())
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
            }

            VStack(spacing: 10) {
                Text(footerMessage)
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.muted)

                NinebotActionButton(
                    title: isBusy ? "正在应用…" : "应用设置",
                    accent: true,
                    isDisabled: isBusy || !session.isAuthenticated,
                    height: 52
                ) {
                    sendState()
                }

                Button {
                    guard !isBusy else { return }
                    let def = LightingProtocol.defaultState(for: zone)
                    load(from: def)
                    sendState()
                } label: {
                    Text("恢复默认")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(isBusy ? AppTheme.disabledText : AppTheme.muted)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .disabled(isBusy || !session.isAuthenticated)
            }
            .padding(.horizontal, 22)
            .padding(.top, 6)
            .padding(.bottom, 12)
        }
        .background(AppTheme.bg.ignoresSafeArea())
        .onAppear {
            let current = zone == .parking ? session.lightingSettings.parking : session.lightingSettings.running
            load(from: current)
        }
    }

    private var effectHint: String {
        if mode == .rainbow { return "自动循环变色。" }
        return zone == .running ? "常亮沿用原厂功率变色；动画保持所选颜色。" : "黑色关闭本组灯光。"
    }

    private func load(from state: LightingProtocol.State) {
        mode = state.mode
        strobeHz = Double(state.strobeHz)
        r1 = state.r; g1 = state.g; b1 = state.b
        r2 = state.secondR; g2 = state.secondG; b2 = state.secondB
    }

    private func sendState() {
        if mode == .alternating && r1 == r2 && g1 == g2 && b1 == b2 {
            let distinct = LightingProtocol.distinctSecondColor(zone: zone, r: r1, g: g1, b: b1)
            r2 = distinct.r; g2 = distinct.g; b2 = distinct.b
        }
        do {
            let state = try LightingProtocol.State(
                zone: zone,
                mode: mode,
                r: r1, g: g1, b: b1,
                secondR: r2, secondG: g2, secondB: b2,
                strobeHz: Int(strobeHz)
            )
            isBusy = true
            footerMessage = "等待车辆回执"
            Task {
                do {
                    let updated = try await session.applyLightingAndWait(state)
                    let actual = zone == .parking ? updated.parking : updated.running
                    load(from: actual)
                    footerMessage = "已应用"
                } catch {
                    footerMessage = "未确认：\(error.localizedDescription)"
                }
                isBusy = false
            }
        } catch {
            footerMessage = error.localizedDescription
        }
    }
}
