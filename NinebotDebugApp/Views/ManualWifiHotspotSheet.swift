import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Guided dark industrial sheet for connecting to the vehicle's TFT SoftAP manually
/// (zero Hotspot Configuration entitlement required — works with Free Apple ID signing).
struct ManualWifiHotspotSheet: View {
    let prompt: ManualWifiHotspotPrompt
    let onStartTransfer: () -> Void
    let onFallbackToBle: () -> Void
    let onCancel: () -> Void

    @State private var copiedField: String?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let notice = prompt.notice, !notice.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(Color(hex: 0xF59E0B))
                                .padding(.top, 1)
                            Text(notice)
                                .font(.system(size: 12.5))
                                .foregroundColor(AppTheme.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(hex: 0xF59E0B).opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color(hex: 0xF59E0B).opacity(0.35), lineWidth: 1)
                        )
                    }

                    // Credentials Card
                    AppCard {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                Image(systemName: "wifi")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(AppTheme.accent)
                                Text("车机 Wi-Fi 热点信息")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(AppTheme.text)
                                Spacer()
                                Text("128 包窗口")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundColor(AppTheme.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(AppTheme.accent.opacity(0.15)))
                            }

                            AppDivider(horizontalInset: 0)

                            credentialRow(
                                label: "热点名称 (SSID)",
                                value: prompt.credentials.ssid,
                                copyKey: "ssid",
                                copyValue: prompt.credentials.ssid
                            )

                            AppDivider(horizontalInset: 0)

                            credentialRow(
                                label: "热点密码",
                                value: prompt.displayPassword,
                                copyKey: "password",
                                copyValue: prompt.hasPassword ? prompt.credentials.password : nil
                            )

                            AppDivider(horizontalInset: 0)

                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("车机 TCP 目标")
                                        .font(.system(size: 11))
                                        .foregroundColor(AppTheme.muted)
                                    Text(prompt.endpointText)
                                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                        .foregroundColor(AppTheme.text)
                                }
                                Spacer()
                                Text("\(prompt.action.firmware.count) B")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(AppTheme.muted)
                            }
                        }
                    }

                    // Step-by-step instructions
                    AppCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("手动连接步骤")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(AppTheme.text)

                            stepRow(
                                index: "1",
                                text: prompt.hasPassword
                                    ? "点击上方“复制”按钮复制热点密码。"
                                    : "该热点为开放热点，无需密码。"
                            )
                            stepRow(
                                index: "2",
                                text: "打开 iPhone「设置 → 无线局域网」，连接热点 \(prompt.credentials.ssid)。若系统提示“无互联网连接”，请保持连接。"
                            )
                            stepRow(
                                index: "3",
                                text: "切回本 App，点击下方红色按钮开始高速写入（无需 Hotspot Configuration 签名权限）。"
                            )

                            #if os(iOS)
                            Button {
                                AppTheme.hapticSelection()
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "gearshape.fill")
                                        .font(.system(size: 13))
                                    Text("打开系统设置")
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .foregroundColor(AppTheme.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surfaceAlt)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(AppTheme.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(PressScaleButtonStyle())
                            .padding(.top, 2)
                            #endif
                        }
                    }

                    // Primary & Fallback CTAs
                    VStack(spacing: 10) {
                        NinebotActionButton(
                            title: "已连接热点，开始高速写入",
                            accent: true
                        ) {
                            onStartTransfer()
                        }

                        NinebotActionButton(
                            title: "改用蓝牙兼容写入（trans_mode=5）",
                            accent: false
                        ) {
                            onFallbackToBle()
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(AppTheme.bg.ignoresSafeArea())
            .navigationTitle("手动连接车机热点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        onCancel()
                    }
                    .foregroundColor(AppTheme.muted)
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private func credentialRow(label: String, value: String, copyKey: String, copyValue: String?) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.muted)
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundColor(AppTheme.text)
                    .textSelection(.enabled)
            }
            Spacer()
            if let copyValue {
                Button {
                    copyToPasteboard(copyValue, key: copyKey)
                } label: {
                    let isCopied = copiedField == copyKey
                    let tintColor = isCopied ? Color(hex: 0x34D399) : AppTheme.accent
                    HStack(spacing: 4) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                        Text(isCopied ? "已复制" : "复制")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(tintColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        Capsule()
                            .fill(tintColor.opacity(0.14))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func stepRow(index: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(index)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(AppTheme.accent))
            Text(text)
                .font(.system(size: 12.5))
                .foregroundColor(AppTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func copyToPasteboard(_ text: String, key: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #endif
        AppTheme.hapticSelection()
        withAnimation(.easeInOut(duration: 0.18)) {
            copiedField = key
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if copiedField == key {
                withAnimation(.easeInOut(duration: 0.18)) {
                    copiedField = nil
                }
            }
        }
    }
}
