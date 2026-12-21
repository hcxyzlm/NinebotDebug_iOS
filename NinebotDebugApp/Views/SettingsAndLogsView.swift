import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Faithfully restores Android `SettingsActivity.java` with identity hero card,
/// Contributors navigation, expandable About card, Open-Source notices, and full live log viewer.
struct SettingsAndLogsView: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showAboutDetails = false
    @State private var showOpenSource = false
    @State private var showLogs = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Header
                HStack(spacing: 14) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(AppTheme.text)
                            .frame(width: 46, height: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(AppTheme.surface)
                            )
                    }
                    .buttonStyle(PressScaleButtonStyle())

                    Text("设置")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(AppTheme.text)
                    Spacer()
                }
                .padding(.horizontal, 22)
                .padding(.top, 12)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        // App Identity Card
                        AppCard(padding: EdgeInsets(top: 22, leading: 20, bottom: 22, trailing: 20)) {
                            HStack(spacing: 16) {
                                Image("AppIconEye")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 58, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("九号调试")
                                        .font(.system(size: 21, weight: .bold))
                                        .foregroundColor(AppTheme.text)
                                    Text("版本 2.9.0 · iOS 原生移植版")
                                        .font(.system(size: 13))
                                        .foregroundColor(AppTheme.muted)
                                }
                                Spacer()
                            }
                        }
                        .padding(.top, 10)

                        Text("关于应用")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.muted)
                            .padding(.leading, 4)
                            .padding(.top, 26)
                            .padding(.bottom, 10)

                        AppCard(padding: EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14)) {
                            VStack(spacing: 0) {
                                NavigationLink {
                                    ContributorsView()
                                } label: {
                                    settingsRow(icon: "person.2.fill", title: "贡献人员")
                                }
                                .buttonStyle(.plain)

                                AppDivider(horizontalInset: 0)

                                Button {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                        showAboutDetails.toggle()
                                    }
                                } label: {
                                    settingsRow(icon: "info.circle.fill", title: "关于", rotated: showAboutDetails)
                                }
                                .buttonStyle(.plain)

                                if showAboutDetails {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("恶世科技")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(AppTheme.text)
                                        Text("九号调试 2.9.1 (Build 85)\n核心协议栈：Ninebot BLE/Wi-Fi · CoreBluetooth · NWConnection")
                                            .font(.system(size: 12))
                                            .foregroundColor(AppTheme.muted)
                                            .lineSpacing(4)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, 42)
                                    .padding(.bottom, 14)
                                }

                                AppDivider(horizontalInset: 0)

                                Button {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                        showOpenSource.toggle()
                                    }
                                } label: {
                                    settingsRow(icon: "shippingbox.fill", title: "开源组件声明", rotated: showOpenSource)
                                }
                                .buttonStyle(.plain)

                                if showOpenSource {
                                    VStack(alignment: .leading, spacing: 10) {
                                        openSourceRow("KeychainAccess (CocoaPods 4.2.2)", "Keychain 硬件安全存储 Encryption2 配对密钥")
                                        openSourceRow("ZIPFoundation (CocoaPods 0.9.21)", "TFT v607 / D2X5 内层 ZIP 归档完整性校验")
                                        openSourceRow("SwiftyBeaver (CocoaPods 2.1.1)", "BLE / OTA 结构化诊断日志管线")
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, 42)
                                    .padding(.bottom, 14)
                                }

                                AppDivider(horizontalInset: 0)

                                Button {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                        showLogs.toggle()
                                    }
                                } label: {
                                    settingsRow(icon: "terminal.fill", title: "实时诊断日志 (\(session.logs.count))", rotated: showLogs)
                                }
                                .buttonStyle(.plain)

                                if showLogs {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Button("复制全部") {
                                                #if os(iOS)
                                                UIPasteboard.general.string = session.logs.map(\.formattedLine).joined(separator: "\n")
                                                #endif
                                            }
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(AppTheme.accent)

                                            Button("清空") {
                                                session.logStore.clear()
                                                session.logs.removeAll()
                                            }
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(AppTheme.muted)
                                            .padding(.leading, 12)
                                            Spacer()
                                        }

                                        Text(session.logs.isEmpty ? "暂无日志" : session.logs.suffix(120).map(\.formattedLine).joined(separator: "\n"))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundColor(AppTheme.muted)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .padding(.leading, 12)
                                    .padding(.bottom, 14)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 24)
                }

                Text("九号调试")
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.muted.opacity(0.55))
                    .padding(.vertical, 10)
            }
            .background(AppTheme.bg.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .preferredColorScheme(.dark)
    }

    private func settingsRow(icon: String, title: String, rotated: Bool? = nil) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(AppTheme.accent)
                .frame(width: 28, height: 28)
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(AppTheme.text)
            Spacer()
            Image(systemName: rotated == nil ? "chevron.right" : "chevron.down")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AppTheme.muted)
                .rotationEffect(.degrees(rotated == true ? 180 : 0))
        }
        .frame(height: 62)
        .contentShape(Rectangle())
    }

    private func openSourceRow(_ name: String, _ desc: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundColor(AppTheme.text)
            Text(desc)
                .font(.system(size: 11.5))
                .foregroundColor(AppTheme.muted)
        }
    }
}
