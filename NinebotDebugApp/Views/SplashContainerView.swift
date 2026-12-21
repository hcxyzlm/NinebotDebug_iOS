import SwiftUI

/// Faithfully restores Android `SplashActivity` (v2.9.1 build 85) + `GlitchSplashView`
/// + `StartupNoticeDialog` + release announcement + remote update check flow.
struct SplashContainerView: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var introStartDate = Date()
    @State private var introFinished = false
    @State private var versionCheckFinished = false
    @State private var enteredMain = false
    @State private var updateInfo: VersionChecker.UpdateInfo?
    @State private var activeNotice: StartupNotice?
    @State private var noticeUnlockAt: TimeInterval = 0
    @State private var noticeSecondsLeft: Int = 5
    @State private var showReleaseAnnouncement = false
    @State private var showUpdateAlert = false

    private static let currentVersionCode = 85
    private static let currentVersionName = "2.9.1"
    private static let lastAnnouncedVersionKey = "release_announcement.last_announced_version"

    var body: some View {
        ZStack {
            if enteredMain {
                RootTabView()
                    .transition(.opacity)
            } else {
                splashBody
                    .transition(.opacity)
            }

            if let notice = activeNotice {
                startupNoticeModal(notice)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .background(AppTheme.bg.ignoresSafeArea())
        .task {
            introStartDate = Date()
            async let remote = VersionChecker.fetch(currentVersionCode: Self.currentVersionCode)
            if reduceMotion {
                introFinished = true
            } else {
                try? await Task.sleep(nanoseconds: UInt64(GlitchSplashTimeline.durationSeconds * 1_000_000_000))
                introFinished = true
            }
            let fetched = await remote
            updateInfo = fetched
            versionCheckFinished = true
            advanceStartupFlow()
        }
        .alert("\(Self.currentVersionName) 更新公告", isPresented: $showReleaseAnnouncement) {
            Button("知道了") {
                UserDefaults.standard.set(Self.currentVersionCode, forKey: Self.lastAnnouncedVersionKey)
                showReleaseAnnouncement = false
                advanceStartupFlow()
            }
        } message: {
            Text("更新 MZMIX2024 菜单固件，TFT v19.4 需与 DIS v14 TFT R4 配套刷写。\n新增 VZ MIX 和 MZ1 30 第三方固件，以及九号调试故障风格开屏动画。")
        }
        .alert("有新版本可用", isPresented: $showUpdateAlert) {
            if let urlStr = updateInfo?.downloadUrl, let url = URL(string: urlStr), !urlStr.isEmpty {
                Button("打开下载") {
                    #if os(iOS)
                    UIApplication.shared.open(url)
                    #endif
                    if updateInfo?.force != true {
                        enterMain()
                    }
                }
            }
            if updateInfo?.force != true {
                Button("稍后", role: .cancel) {
                    enterMain()
                }
            }
        } message: {
            Text("当前 \(Self.currentVersionName)  →  \(updateInfo?.remoteVersionName ?? "")\n\n\(updateInfo?.releaseNotes ?? "")")
        }
    }

    private var splashBody: some View {
        ZStack(alignment: .bottom) {
            if introFinished {
                GlitchSplashView(progress: 1.0)
                    .ignoresSafeArea()
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(introStartDate)
                    let fraction = GlitchSplashTimeline.clampedProgress(elapsed / GlitchSplashTimeline.durationSeconds)
                    GlitchSplashView(progress: fraction)
                        .ignoresSafeArea()
                }
            }

            if introFinished && !versionCheckFinished {
                Text("正在检查版本")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.muted)
                    .padding(.bottom, 46)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.bg.ignoresSafeArea())
    }

    private func startupNoticeModal(_ notice: StartupNotice) -> some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                Text("寻犬求助 · 请帮忙留意")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppTheme.accent)

                Text(notice.title.isEmpty ? "洪山区寻犬启事" : notice.title)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(AppTheme.text)
                    .lineSpacing(3)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !notice.contact.isEmpty {
                            Text("联系：\(notice.contact)")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(AppTheme.accent)
                                .textSelection(.enabled)
                        }

                        Image("LostDog")
                            .resizable()
                            .scaledToFill()
                            .frame(height: 200)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .background(AppTheme.surfaceAlt)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Text(highlightedNoticeContent(notice.content))
                            .font(.system(size: 15))
                            .foregroundColor(AppTheme.text)
                            .lineSpacing(5)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxHeight: 360)

                NinebotActionButton(
                    title: noticeSecondsLeft == 0 ? "我已看到，继续使用" : "请帮忙留意 · \(noticeSecondsLeft) 秒后可关闭",
                    accent: true,
                    isDisabled: noticeSecondsLeft > 0,
                    height: 50
                ) {
                    activeNotice = nil
                    advanceStartupFlow()
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(AppTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(AppTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 18)
        }
        .task(id: notice.identity) {
            noticeUnlockAt = ProcessInfo.processInfo.systemUptime + StartupNotice.lockDurationSeconds
            while true {
                let left = StartupNotice.secondsRemaining(deadline: noticeUnlockAt, now: ProcessInfo.processInfo.systemUptime)
                noticeSecondsLeft = left
                if left <= 0 { break }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
    }

    private func advanceStartupFlow() {
        guard introFinished, versionCheckFinished, !enteredMain else { return }
        if let notice = updateInfo?.startupNotice, notice.enabled, activeNotice == nil {
            let shownKey = "startup_notice_seen_\(notice.identity)"
            if !UserDefaults.standard.bool(forKey: shownKey) {
                UserDefaults.standard.set(true, forKey: shownKey)
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    activeNotice = notice
                }
                return
            }
        }
        let lastAnnounced = UserDefaults.standard.integer(forKey: Self.lastAnnouncedVersionKey)
        if lastAnnounced < Self.currentVersionCode {
            showReleaseAnnouncement = true
            return
        }
        if let info = updateInfo, info.updateAvailable {
            showUpdateAlert = true
            return
        }
        enterMain()
    }

    private func enterMain() {
        withAnimation(.easeOut(duration: 0.18)) {
            enteredMain = true
        }
    }

    private func highlightedNoticeContent(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        if let regex = try? NSRegularExpression(pattern: "(?:1[,.]?000|800)\\s*元") {
            let ns = text as NSString
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if let range = Range(match.range, in: text),
                   let attrRange = Range(range, in: attributed) {
                    attributed[attrRange].foregroundColor = AppTheme.accent
                    attributed[attrRange].font = .system(size: 15, weight: .bold)
                }
            }
        }
        return attributed
    }
}
