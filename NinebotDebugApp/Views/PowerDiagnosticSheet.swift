import SwiftUI

/// Faithfully restores Android `PowerDiagnosticDialog.java` (F4 live raw power telemetry + staleness detection).
struct PowerDiagnosticSheet: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var latestSample: PowerDiagnosticProtocol.Sample?
    @State private var isRunning = false
    @State private var statusLine = "尚未开始"
    @State private var lastSuccessUptime: TimeInterval = 0
    @State private var lastSuccessWall = "尚无回执"
    @State private var isStale = false
    @State private var latestFailed = false
    @State private var showDetails = false
    @State private var ageTickerText = "上次回执 尚无回执"

    private let poller = PowerDiagnosticPoller<PowerDiagnosticProtocol.Sample>()

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(AppTheme.text)
                        .frame(width: 44, height: 48)
                }
                Text("功率诊断")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(AppTheme.text)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Live Telemetry Card
                    VStack(alignment: .leading, spacing: 0) {
                        Text("当前 raw")
                            .font(.system(size: 13))
                            .foregroundColor(AppTheme.muted)

                        Text(displayValue)
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AppTheme.accent)
                            .padding(.vertical, 12)

                        Text(statusLine)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(AppTheme.text)

                        Text(ageTickerText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppTheme.muted)
                            .padding(.top, 10)
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(AppTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )
                    .padding(.top, 18)

                    Text("原始数值，未标定为瓦数。")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.muted)
                        .padding(.leading, 4)
                        .padding(.top, 12)
                        .padding(.bottom, 22)

                    NinebotActionButton(title: showDetails ? "收起数据" : "详细数据", accent: false, height: 50) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            showDetails.toggle()
                        }
                    }

                    if showDetails {
                        VStack(alignment: .leading, spacing: 8) {
                            if isHistorical {
                                Text("上次数值")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.accent)
                            }
                            Text("车速字段：\(latestSample?.divisorText ?? "—")")
                            Text("功率 / 车速比值：\(latestSample?.normalizedText ?? "—")")
                            if let tick = latestSample?.tick {
                                Text("ECU Tick：\(tick)")
                            }
                        }
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(AppTheme.muted)
                        .textSelection(.enabled)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(AppTheme.surface)
                        )
                        .padding(.top, 10)
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 20)
            }

            NinebotActionButton(
                title: !session.isAuthenticated ? "已断开" : (isRunning ? "暂停读取" : (latestSample == nil ? "开始读取" : "继续读取")),
                accent: true,
                isDisabled: !session.isAuthenticated,
                height: 52
            ) {
                togglePolling()
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 18)
        }
        .background(AppTheme.bg.ignoresSafeArea())
        .onDisappear {
            poller.pause()
        }
        .onChange(of: session.isAuthenticated) { authed in
            if !authed {
                poller.pause()
                isRunning = false
                statusLine = "已停止：蓝牙连接已断开"
            }
        }
        .task {
            while !Task.isCancelled {
                refreshAge()
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    private var isHistorical: Bool {
        !isRunning || latestFailed || isStale
    }

    private var displayValue: String {
        guard !isHistorical, let sample = latestSample, sample.isRawValid else {
            return "—"
        }
        return sample.rawText
    }

    private func togglePolling() {
        if isRunning {
            poller.pause()
            isRunning = false
            statusLine = "已暂停"
        } else {
            isRunning = true
            latestFailed = false
            isStale = false
            statusLine = "正在读取…"
            poller.start(
                read: { try await session.readPowerDiagnosticSample() },
                onSample: { sample in
                    Task { @MainActor in
                        latestSample = sample
                        latestFailed = false
                        isStale = false
                        lastSuccessUptime = ProcessInfo.processInfo.systemUptime
                        let fmt = DateFormatter()
                        fmt.dateFormat = "HH:mm:ss.SSS"
                        lastSuccessWall = fmt.string(from: Date())
                        statusLine = sample.isRawValid ? "已更新" : "功率 raw 不可用"
                        refreshAge()
                    }
                },
                onError: { error in
                    Task { @MainActor in
                        latestFailed = true
                        statusLine = "读取失败：\(error.localizedDescription)"
                    }
                }
            )
        }
    }

    private func refreshAge() {
        guard lastSuccessUptime > 0 else {
            ageTickerText = "上次回执 尚无回执"
            return
        }
        let age = ProcessInfo.processInfo.systemUptime - lastSuccessUptime
        ageTickerText = String(format: "上次回执 %@ · %.1f 秒前", lastSuccessWall, age)
        if isRunning && age > 2.5 && !latestFailed && latestSample != nil {
            isStale = true
            statusLine = "等待更新"
        }
    }
}
