import SwiftUI

/// Dedicated sheet for DIS 0xF7 v2 RAM display cap repair (`修复仪表25显示漏洞`).
struct DisplayCapSheet: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var enabled: Bool
    @State private var isBusy = false
    @State private var feedback = "写入后会再次独立回读仪表状态确认"

    init(initialEnabled: Bool) {
        _enabled = State(initialValue: initialEnabled)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("修复仪表 25 显示漏洞")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(AppTheme.text)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(AppTheme.muted)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.surfaceAlt)
                        .clipShape(Circle())
                }
            }

            AppCard {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("当前 RAM 状态 (0xF7 v2)")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.muted)
                        Text(enabled ? "已开启 · 解除 25 km/h 显示上限" : "已关闭 · 保持 25 km/h 限幅显示")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(enabled ? AppTheme.accent : AppTheme.text)
                    }
                    Spacer()
                }
            }

            Text("仅驻留内存（RAM），不写入 Flash；每次车辆断电重启后会自动恢复为关闭状态。需配合 MZMIX2024 灯效固件 v14 使用。")
                .font(.system(size: 12))
                .foregroundColor(AppTheme.muted)
                .lineSpacing(4)

            HStack(spacing: 10) {
                NinebotActionButton(
                    title: "关闭修复",
                    accent: !enabled,
                    isDisabled: isBusy || !session.isAuthenticated
                ) {
                    apply(false)
                }
                NinebotActionButton(
                    title: "开启修复",
                    accent: enabled,
                    isDisabled: isBusy || !session.isAuthenticated
                ) {
                    apply(true)
                }
            }

            Text(feedback)
                .font(.system(size: 11))
                .foregroundColor(AppTheme.muted)
                .frame(maxWidth: .infinity, alignment: .center)

            Spacer()
        }
        .padding(22)
        .background(AppTheme.bg.ignoresSafeArea())
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }

    private func apply(_ target: Bool) {
        isBusy = true
        feedback = "正在写入并独立回读确认…"
        Task {
            do {
                let actual = try await session.setDisplayCapAndWait(target)
                enabled = actual
                feedback = actual ? "已确认开启（重启后自动复位）" : "已确认关闭"
            } catch {
                feedback = "失败：\(error.localizedDescription)"
            }
            isBusy = false
        }
    }
}
