import SwiftUI

/// Faithfully restores Android `VehicleHandshakeActivity` shell:
/// - Signature eyebrow ("NINEBOT DEBUG") + bold page title + version pill ("2.9.0")
/// - Smooth horizontal switch between Vehicle & Firmware pages, plus pushed Settings page
/// - Persistent status dot + slim 5pt crimson OTA progress bar
/// - Bespoke 3-item crimson-pill bottom navigation bar ("车辆" / "固件" / "设置")
struct RootTabView: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @State private var currentPage: Int = 0 // 0 = Vehicle, 1 = Firmware
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            // Top Brand Header
            headerBar

            // Main Page Host
            ZStack {
                if currentPage == 0 {
                    VehicleView()
                        .transition(.asymmetric(
                            insertion: .move(edge: .leading).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                } else {
                    FirmwareView()
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .trailing).combined(with: .opacity)
                        ))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Persistent Bottom Status & Progress Panel
            statusPanel

            // Custom 3-item Bottom Navigation Bar
            bottomNavigationBar
        }
        .background(AppTheme.bg.ignoresSafeArea())
        .fullScreenCover(isPresented: $showSettings) {
            SettingsAndLogsView()
                .environmentObject(session)
        }
        .fullScreenCover(item: $session.activeLightingZone) { item in
            LightingEditorSheet(zone: item.zone) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    session.openPowerPeak()
                }
            }
            .environmentObject(session)
        }
        .fullScreenCover(item: $session.activePowerPeak) { item in
            PowerPeakSheet(initial: item.snapshot)
                .environmentObject(session)
        }
        .fullScreenCover(isPresented: $session.showPowerDiagnostic) {
            PowerDiagnosticSheet()
                .environmentObject(session)
        }
        .sheet(item: $session.activeDisplayCapSheet) { item in
            DisplayCapSheet(initialEnabled: item.enabled)
                .environmentObject(session)
        }
        .sheet(item: $session.manualWifiPrompt) { prompt in
            ManualWifiHotspotSheet(
                prompt: prompt,
                onStartTransfer: {
                    session.confirmManualWifiConnected()
                },
                onFallbackToBle: {
                    session.fallbackToBleFromManualWifi()
                },
                onCancel: {
                    session.cancelManualWifiPrompt()
                }
            )
        }
        .alert("免责声明", isPresented: $session.showDisclaimer) {
            Button("我已知晓并继续", role: .none) {
                session.showDisclaimer = false
            }
        } message: {
            Text("本工具用于个人设备调试与维护。写入前请确认车型、仪表和固件匹配。误刷可能导致仪表或车辆不可用、失去保修，后果由使用者承担。第三方固件请自行核验来源与完整性。\n\n本工具免费。倒卖和任何收费与开发者无关，请勿付费获取。")
        }
        .alert(
            session.firstConfirmAction?.title ?? "确认固件写入",
            isPresented: Binding(
                get: { session.firstConfirmAction != nil },
                set: { if !$0 { session.firstConfirmAction = nil } }
            )
        ) {
            Button("下一步（二次确认）", role: .destructive) {
                session.advanceToSecondConfirmation()
            }
            Button("取消", role: .cancel) {
                session.firstConfirmAction = nil
            }
        } message: {
            Text(session.firstConfirmAction?.detail ?? "")
        }
        .alert(
            "最终确认：开始写入固件",
            isPresented: Binding(
                get: { session.secondConfirmAction != nil },
                set: { if !$0 { session.secondConfirmAction = nil } }
            )
        ) {
            Button("确认刷写", role: .destructive) {
                session.executeConfirmedFlash()
            }
            Button("取消", role: .cancel) {
                session.secondConfirmAction = nil
            }
        } message: {
            Text("即将向 \(session.secondConfirmAction?.board.rawValue ?? "") 写入固件，过程中请保持手机与车辆靠近、屏幕常亮且切勿断电。")
        }
        .alert(
            "Wi-Fi 高速写入未完成",
            isPresented: Binding(
                get: { session.wifiFallbackAction != nil },
                set: { if !$0 { session.dismissWifiFallback() } }
            )
        ) {
            if session.canRetryManualWifiFallback {
                Button("手动连热点重试 Wi-Fi") {
                    session.retryManualWifiFromFallback()
                }
            }
            Button("改用蓝牙写入") {
                session.executeWifiFallbackToBle()
            }
            Button("关闭", role: .cancel) {
                session.dismissWifiFallback()
            }
        } message: {
            Text("原因：\(session.wifiFallbackReason)\n\n请确认手机已连接到车机 Wi-Fi 热点后再试，或直接改用蓝牙兼容模式继续写入。")
        }
        .alert(
            "提示",
            isPresented: Binding(
                get: { session.alertMessage != nil },
                set: { if !$0 { session.alertMessage = nil } }
            )
        ) {
            Button("确定", role: .cancel) { session.alertMessage = nil }
        } message: {
            Text(session.alertMessage ?? "")
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("NINEBOT DEBUG")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.8)
                    .foregroundColor(AppTheme.muted)
                Text(currentPage == 0 ? "我的车辆" : "固件中心")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(AppTheme.text)
            }
            Spacer()
            Text("2.9.0")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(AppTheme.muted)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(AppTheme.surface)
                )
                .overlay(
                    Capsule()
                        .stroke(AppTheme.border, lineWidth: 1)
                )
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    private var statusPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(AppTheme.border.opacity(0.75))
                .frame(height: 1)

            HStack(spacing: 9) {
                Circle()
                    .fill(session.isConnected ? AppTheme.accent : Color(hex: 0x5B6372))
                    .frame(width: 7, height: 7)
                Text(session.statusText)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.muted)
                    .lineLimit(2)
                Spacer()
            }
            .padding(.top, 10)

            if session.progressVisible {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(session.progressTitle)
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.muted)
                            .lineLimit(1)
                        Spacer()
                        Text("\(session.progressPercent)%")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundColor(session.progressFailed ? AppTheme.error : AppTheme.accent)
                    }
                    SlimProgressBar(
                        progress: Double(session.progressPercent) / 100.0,
                        failed: session.progressFailed
                    )
                    Text(session.progressDetail)
                        .font(.system(size: 11))
                        .foregroundColor(session.progressFailed ? AppTheme.error : AppTheme.muted)
                }
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
        .background(AppTheme.bg)
    }

    private var bottomNavigationBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AppTheme.border.opacity(0.75))
                .frame(height: 1)

            HStack(spacing: 8) {
                navPill(icon: "scooter", label: "车辆", selected: currentPage == 0) {
                    guard currentPage != 0 else { return }
                    AppTheme.hapticSelection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        currentPage = 0
                    }
                }
                navPill(icon: "cpu", label: "固件", selected: currentPage == 1) {
                    guard currentPage != 1 else { return }
                    AppTheme.hapticSelection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        currentPage = 1
                    }
                }
                navPill(icon: "gearshape", label: "设置", selected: false) {
                    AppTheme.hapticSelection()
                    showSettings = true
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 7)
            .padding(.bottom, 8)
            .background(AppTheme.bg)
        }
    }

    private func navPill(icon: String, label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: selected ? .semibold : .regular))
                Text(label)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
            }
            .foregroundColor(selected ? AppTheme.accent : AppTheme.muted)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? AppTheme.accent.opacity(0.15) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(selected ? AppTheme.accent.opacity(0.25) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(PressScaleButtonStyle())
    }
}
