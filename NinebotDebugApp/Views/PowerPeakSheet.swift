import SwiftUI

/// Faithfully restores Android `PowerPeakDialog.java` (F5 live peak learning, threshold slider,
/// 5-mode strobe lighting, dual HSV color panels, exclusive command drain & peak reset).
struct PowerPeakSheet: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @Environment(\.dismiss) private var dismiss

    let initial: PowerPeakProtocol.Snapshot

    @State private var latest: PowerPeakProtocol.Snapshot
    @State private var editedEnabled: Bool
    @State private var editedThreshold: Double
    @State private var editedMode: LightingProtocol.Mode
    @State private var editedStrobeHz: Double
    @State private var r1: UInt8
    @State private var g1: UInt8
    @State private var b1: UInt8
    @State private var r2: UInt8
    @State private var g2: UInt8
    @State private var b2: UInt8

    @State private var isPolling = false
    @State private var isBusy = false
    @State private var showMoreOptions = false
    @State private var statusMessage = "相对 raw 峰值，非额定功率百分比"
    @State private var liveStateText = "等待取样"
    @State private var lastResponseUptime: TimeInterval = 0
    @State private var isStale = false

    private let poller = PowerDiagnosticPoller<PowerPeakProtocol.Snapshot>()

    private static let modeItems: [(LightingProtocol.Mode, String)] = [
        (.solid, "常亮"),
        (.strobe, "爆闪"),
        (.breathing, "呼吸"),
        (.alternating, "交替"),
        (.rainbow, "彩虹")
    ]

    init(initial: PowerPeakProtocol.Snapshot) {
        self.initial = initial
        _latest = State(initialValue: initial)
        _editedEnabled = State(initialValue: initial.settings.enabled)
        _editedThreshold = State(initialValue: Double(initial.settings.thresholdPercent))
        _editedMode = State(initialValue: initial.settings.mode)
        _editedStrobeHz = State(initialValue: Double(initial.settings.strobeHz))
        _r1 = State(initialValue: initial.settings.r)
        _g1 = State(initialValue: initial.settings.g)
        _b1 = State(initialValue: initial.settings.b)
        _r2 = State(initialValue: initial.settings.secondR)
        _g2 = State(initialValue: initial.settings.secondG)
        _b2 = State(initialValue: initial.settings.secondB)
        _liveStateText = State(initialValue: initial.statusText)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(AppTheme.text)
                        .frame(width: 44, height: 48)
                }
                Text("功率动画")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(AppTheme.text)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Live Peak Readout Card
                    VStack(alignment: .leading, spacing: 0) {
                        Text("当前 / 本次峰值")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.muted)

                        Text((!isPolling || isStale || !session.isAuthenticated) ? "—" : latest.percentText)
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AppTheme.accent)
                            .padding(.top, 6)
                            .padding(.bottom, 4)

                        Text(liveStateText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(AppTheme.text)

                        Text("raw \(latest.rawText)  ·  峰值 \(latest.peakText)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppTheme.muted)
                            .padding(.top, 8)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(AppTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )

                    // Enable Toggle Row
                    HStack {
                        Text("启用功率灯效")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(AppTheme.text)
                        Spacer()
                        Button {
                            guard !isBusy && session.isAuthenticated else { return }
                            AppTheme.hapticSelection()
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
                                editedEnabled.toggle()
                            }
                        } label: {
                            Text(editedEnabled ? "已启用" : "已停用")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(editedEnabled ? AppTheme.ink : AppTheme.muted)
                                .frame(width: 84, height: 42)
                                .background(
                                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                                        .fill(editedEnabled ? AppTheme.accent : AppTheme.surfaceAlt)
                                )
                        }
                        .buttonStyle(PressScaleButtonStyle())
                        .disabled(isBusy || !session.isAuthenticated)
                    }

                    // Threshold Slider + Steppers
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("触发阈值")
                                .font(.system(size: 13))
                                .foregroundColor(AppTheme.muted)
                            Spacer()
                            Text("\(Int(editedThreshold))%")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AppTheme.text)
                        }

                        HStack(spacing: 10) {
                            stepperButton("−") {
                                editedThreshold = max(0, editedThreshold - 1)
                            }
                            SleekSlider(value: $editedThreshold, range: 0...100, step: 1, isDisabled: isBusy || !session.isAuthenticated)
                            stepperButton("+") {
                                editedThreshold = min(100, editedThreshold + 1)
                            }
                        }

                        Text("超过阈值时使用以下灯效，回落后恢复行车灯设置。")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.muted)
                    }

                    // 5-Mode Picker
                    CrimsonModeSegmentPicker(
                        items: Self.modeItems,
                        selection: $editedMode,
                        isDisabled: isBusy || !session.isAuthenticated
                    ) { selected in
                        if selected == .alternating && r1 == r2 && g1 == g2 && b1 == b2 {
                            let distinct = LightingProtocol.distinctSecondColor(zone: .running, r: r1, g: g1, b: b1)
                            r2 = distinct.r; g2 = distinct.g; b2 = distinct.b
                        }
                    }

                    // Strobe Hz Slider (visible only for .strobe)
                    if editedMode == .strobe {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("爆闪频率")
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.muted)
                                Spacer()
                                Text("\(Int(editedStrobeHz)) Hz")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(AppTheme.text)
                            }
                            SleekSlider(value: $editedStrobeHz, range: 1...10, step: 1, isDisabled: isBusy || !session.isAuthenticated)
                        }
                    }

                    // Color Panel 1 (hidden in rainbow)
                    if editedMode != .rainbow {
                        LightingColorPanelView(
                            label: editedMode == .alternating ? "颜色1" : "颜色",
                            r: $r1, g: $g1, b: $b1,
                            isDisabled: isBusy || !session.isAuthenticated
                        )
                    }

                    // Color Panel 2 (visible only in alternating)
                    if editedMode == .alternating {
                        LightingColorPanelView(
                            label: "颜色2",
                            r: $r2, g: $g2, b: $b2,
                            isDisabled: isBusy || !session.isAuthenticated
                        )
                    }

                    // Collapsible More Options
                    VStack(spacing: 10) {
                        NinebotActionButton(title: showMoreOptions ? "收起选项" : "更多选项", accent: false) {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                showMoreOptions.toggle()
                            }
                        }

                        if showMoreOptions {
                            NinebotActionButton(
                                title: isPolling ? "暂停读取" : "继续读取",
                                accent: false,
                                isDisabled: isBusy || !session.isAuthenticated
                            ) {
                                if isPolling { stopPolling() } else { startPolling() }
                            }

                            NinebotActionButton(
                                title: "重新学习峰值",
                                accent: false,
                                isDisabled: isBusy || !session.isAuthenticated
                            ) {
                                runExclusive(updateEditor: false, successText: "已重新学习") {
                                    try await session.clearPowerPeakSnapshot()
                                }
                            }

                            Text("峰值与设置在关机后重置。")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 4)
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
            }

            // Footer
            VStack(spacing: 10) {
                Text(statusMessage)
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.muted)
                    .multilineTextAlignment(.center)

                NinebotActionButton(
                    title: isBusy ? "正在应用…" : "应用设置",
                    accent: true,
                    isDisabled: isBusy || !session.isAuthenticated,
                    height: 52
                ) {
                    applySettings()
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(AppTheme.bg.ignoresSafeArea())
        .onAppear {
            startPolling()
        }
        .onDisappear {
            poller.pause()
        }
        .task {
            while !Task.isCancelled {
                if isPolling && lastResponseUptime > 0 && ProcessInfo.processInfo.systemUptime - lastResponseUptime > 2.5 {
                    isStale = true
                    liveStateText = "等待更新"
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    private func stepperButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            guard !isBusy && session.isAuthenticated else { return }
            AppTheme.hapticSelection()
            action()
        } label: {
            Text(symbol)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(AppTheme.text)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AppTheme.surfaceAlt)
                )
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(isBusy || !session.isAuthenticated)
    }

    private func startPolling() {
        guard session.isAuthenticated else { return }
        isPolling = true
        isStale = false
        poller.start(
            read: { try await session.readPowerPeakSnapshot() },
            onSample: { snap in
                Task { @MainActor in
                    receive(snap, updateEditor: false)
                }
            },
            onError: { err in
                Task { @MainActor in
                    liveStateText = "读取失败"
                    statusMessage = err.localizedDescription
                }
            }
        )
    }

    private func stopPolling() {
        poller.pause()
        isPolling = false
        liveStateText = "已暂停"
    }

    private func receive(_ snap: PowerPeakProtocol.Snapshot, updateEditor: Bool) {
        latest = snap
        lastResponseUptime = ProcessInfo.processInfo.systemUptime
        isStale = false
        liveStateText = snap.statusText
        if updateEditor {
            editedEnabled = snap.settings.enabled
            editedThreshold = Double(snap.settings.thresholdPercent)
            editedMode = snap.settings.mode
            editedStrobeHz = Double(snap.settings.strobeHz)
            r1 = snap.settings.r; g1 = snap.settings.g; b1 = snap.settings.b
            r2 = snap.settings.secondR; g2 = snap.settings.secondG; b2 = snap.settings.secondB
        }
    }

    private func applySettings() {
        if editedMode == .alternating && r1 == r2 && g1 == g2 && b1 == b2 {
            let distinct = LightingProtocol.distinctSecondColor(zone: .running, r: r1, g: g1, b: b1)
            r2 = distinct.r; g2 = distinct.g; b2 = distinct.b
        }
        do {
            let settings = try PowerPeakProtocol.Settings(
                enabled: editedEnabled,
                thresholdPercent: Int(editedThreshold),
                mode: editedMode,
                r: r1, g: g1, b: b1,
                secondR: r2, secondG: g2, secondB: b2,
                strobeHz: Int(editedStrobeHz)
            )
            runExclusive(updateEditor: true, successText: "已应用") {
                try await session.applyPowerPeakSettings(settings)
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func runExclusive(
        updateEditor: Bool,
        successText: String,
        command: @escaping @Sendable () async throws -> PowerPeakProtocol.Snapshot
    ) {
        guard !isBusy && session.isAuthenticated else { return }
        let shouldResume = isPolling
        isBusy = true
        statusMessage = "正在应用…"
        Task {
            await poller.pauseAndDrain()
            isPolling = false
            do {
                let reply = try await command()
                receive(reply, updateEditor: updateEditor)
                statusMessage = successText
            } catch {
                statusMessage = "未确认：\(error.localizedDescription)"
            }
            isBusy = false
            if shouldResume && session.isAuthenticated {
                startPolling()
            }
        }
    }
}
