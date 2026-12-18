import SwiftUI

struct VehicleView: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @State private var showModelPicker = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                heroConnectionCard
                utilityActionsCard
                    .padding(.top, 10)

                SectionAccentHeader(title: "车型方案")
                modelSelectorCard

                if session.selectedProfile.supportsMzMixLighting {
                    SectionAccentHeader(title: "灯光")
                    mzMixLightingSection
                }

                if session.selectedProfile.supportsMz3SpeedToggle {
                    SectionAccentHeader(title: "MZ3 30 速度显示")
                    mz3SpeedSection
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .background(AppTheme.bg)
        .sheet(isPresented: $session.showDevicePicker) {
            devicePickerSheet
        }
        .sheet(isPresented: $showModelPicker) {
            ModelPickerSheet(selection: $session.selectedProfile)
        }
    }

    private var heroConnectionCard: some View {
        AppCard(padding: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("车辆连接")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.muted)
                    Spacer()
                    Text(session.isAuthenticated ? "已认证" : (session.isConnected ? "连接中" : "未连接"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(session.isAuthenticated ? AppTheme.accent : AppTheme.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(session.isAuthenticated ? AppTheme.crimsonTint : AppTheme.surfaceAlt)
                        )
                }

                HStack(spacing: 16) {
                    Image("AppIconEye")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(session.connectedTitle)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundColor(AppTheme.text)
                            .lineLimit(1)
                        Text(session.connectedMeta)
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.muted)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 20)
                .padding(.bottom, 20)

                HStack(spacing: 10) {
                    NinebotActionButton(
                        title: session.isScanning ? "扫描中…" : "扫描车辆",
                        accent: true,
                        isDisabled: session.isScanning || session.isConnected || session.isInteractiveBusy,
                        height: 50
                    ) {
                        session.startScan(unfiltered: false)
                    }

                    NinebotActionButton(
                        title: "配对认证",
                        accent: false,
                        isDisabled: session.currentIdentity == nil || session.isAuthenticated || session.isInteractiveBusy,
                        height: 50
                    ) {
                        session.pairOrLogin()
                    }
                }
            }
        }
    }

    private var utilityActionsCard: some View {
        AppCard(padding: EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)) {
            HStack(spacing: 10) {
                NinebotActionButton(
                    title: "全部设备",
                    accent: false,
                    isDisabled: session.isScanning || session.isConnected || session.isInteractiveBusy,
                    height: 46
                ) {
                    session.startScan(unfiltered: true)
                }

                NinebotActionButton(
                    title: "断开连接",
                    accent: false,
                    isDisabled: !session.isConnected || session.isInteractiveBusy,
                    height: 46
                ) {
                    session.disconnect()
                }
            }
        }
    }

    private var modelSelectorCard: some View {
        Button {
            guard !session.isInteractiveBusy else { return }
            AppTheme.hapticSelection()
            showModelPicker = true
        } label: {
            AppCard(padding: EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)) {
                HStack {
                    Text(session.selectedProfile.rawValue)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(AppTheme.text)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppTheme.muted)
                }
            }
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(session.isInteractiveBusy)
    }

    private var mzMixLightingSection: some View {
        let ready = session.isAuthenticated && !session.isInteractiveBusy
        return VStack(alignment: .leading, spacing: 10) {
            AppCard(padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)) {
                VStack(spacing: 0) {
                    OperationRowButton(
                        icon: "sparkles",
                        title: "P 档灯",
                        subtitle: "单色 · 闪烁 · 呼吸",
                        isDisabled: !ready
                    ) {
                        session.openLightingEditor(zone: .parking)
                    }
                    AppDivider()
                    OperationRowButton(
                        icon: "light.beacon.max",
                        title: "行车灯",
                        subtitle: "颜色与动画独立设置 · 功率触发灯效",
                        isDisabled: !ready
                    ) {
                        session.openLightingEditor(zone: .running)
                    }
                    AppDivider()
                    OperationRowButton(
                        icon: "waveform.path.ecg",
                        title: "功率诊断",
                        subtitle: "查看实时 raw 功率数据",
                        isDisabled: !ready
                    ) {
                        session.showPowerDiagnostic = true
                    }
                }
            }

            AppCard(padding: EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)) {
                OperationRowButton(
                    icon: "speedometer",
                    title: "修复仪表25显示漏洞",
                    subtitle: displayCapSubtitle,
                    isDisabled: !ready
                ) {
                    session.openDisplayCap()
                }
            }

            Text("连接并认证后可调整灯光（需刷入 MZMIX2024 灯效固件 v14）")
                .font(.system(size: 12))
                .foregroundColor(AppTheme.muted)
                .padding(.leading, 2)
                .padding(.top, 4)
        }
    }

    private var displayCapSubtitle: String {
        guard let enabled = session.displayCapEnabled else { return "点击读取" }
        return enabled ? "当前已开启（解除 25 显示上限 · 重启复位）" : "当前已关闭（保持 25 限幅）"
    }

    private var mz3SpeedSection: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(
                    get: { session.mz3SpeedUnlocked ?? false },
                    set: { session.toggleMz3SpeedUnlock($0) }
                )) {
                    Text("解锁实际速度显示")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(AppTheme.text)
                }
                .tint(AppTheme.accent)
                .disabled(!session.isAuthenticated || session.isInteractiveBusy)

                Button {
                    session.refreshMz3SpeedUnlockState()
                } label: {
                    Text(session.mz3SpeedStatusText)
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.muted)
                        .multilineTextAlignment(.leading)
                }
                .disabled(!session.isAuthenticated || session.isInteractiveBusy)

                Text("提示：必须使用 可控速度显示固件 选项才生效，使用其他固件可能会导致未知后果")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.accent)
            }
        }
    }

    private var devicePickerSheet: some View {
        NavigationStack {
            List {
                ForEach(session.scannedVehicles) { hit in
                    Button {
                        session.connect(to: hit)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: hit.isVehicleCandidate ? "scooter" : "antenna.radiowaves.left.and.right")
                                .font(.system(size: 18))
                                .foregroundColor(hit.isVehicleCandidate ? AppTheme.accent : AppTheme.muted)
                                .frame(width: 36, height: 36)
                                .background(AppTheme.surfaceAlt)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(hit.modelLabel ?? hit.name ?? "(unnamed)")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(AppTheme.text)
                                Text("\(hit.name ?? "(无广播名)") · \(hit.id.uuidString.prefix(8))")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(AppTheme.muted)
                            }

                            Spacer()

                            Text("\(hit.rssi) dBm")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundColor(AppTheme.muted)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(AppTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.bg)
            .navigationTitle("选择 BLE 设备")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { session.showDevicePicker = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Bespoke dark model selection sheet matching Android `showFirmwarePopup`.
struct ModelPickerSheet: View {
    @Binding var selection: FirmwareProfile
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(FirmwareProfile.allCases) { profile in
                    Button {
                        AppTheme.hapticSelection()
                        selection = profile
                        dismiss()
                    } label: {
                        HStack {
                            Text(profile.rawValue)
                                .font(.system(size: 15, weight: selection == profile ? .bold : .regular))
                                .foregroundColor(selection == profile ? AppTheme.accent : AppTheme.text)
                            Spacer()
                            if selection == profile {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(AppTheme.accent)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(AppTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.bg)
            .navigationTitle("选择车型方案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }
}
