import SwiftUI

/// Faithfully restores Android `SplashActivity` + `StartupNoticeDialog` + release announcement + update check flow.
struct SplashContainerView: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @State private var introVisible = false
    @State private var enteredMain = false
    @State private var startupStatus = "正在检查版本"
    @State private var updateInfo: VersionChecker.UpdateInfo?
    @State private var activeNotice: StartupNotice?
    @State private var noticeUnlockAt: TimeInterval = 0
    @State private var noticeSecondsLeft: Int = 5
    @State private var showReleaseAnnouncement = false
    @State private var showUpdateAlert = false

    private static let currentVersionCode = 84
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
            withAnimation(.easeOut(duration: 0.62)) {
                introVisible = true
            }
            async let minDelay: Void = { try? await Task.sleep(nanoseconds: 680_000_000) }()
            async let remote = VersionChecker.fetch(currentVersionCode: Self.currentVersionCode)
            let (_, fetched) = await (minDelay, remote)
            updateInfo = fetched
            startupStatus = ""
            advanceStartupFlow()
        }
        .alert("2.9.0 更新公告", isPresented: $showReleaseAnnouncement) {
            Button("知道了") {
                UserDefaults.standard.set(Self.currentVersionCode, forKey: Self.lastAnnouncedVersionKey)
                showReleaseAnnouncement = false
                advanceStartupFlow()
            }
        } message: {
            Text("回退 NZMIX 解速固件。")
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
            Text("当前 2.9.0  →  \(updateInfo?.remoteVersionName ?? "")\n\n\(updateInfo?.releaseNotes ?? "")")
        }
    }

    private var splashBody: some View {
        VStack {
            Spacer()

            VStack(spacing: 0) {
                Image("AppIconEye")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 156, height: 156)
                    .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                    .shadow(color: AppTheme.accent.opacity(0.18), radius: 28, y: 10)

                Text("九号调试")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(AppTheme.text)
                    .padding(.top, 26)

                Text("连接 · 调试 · 自定义")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.muted)
                    .padding(.top, 10)
            }
            .opacity(introVisible ? 1 : 0)
            .offset(y: introVisible ? 0 : 12)
            .padding(.bottom, 40)

            Spacer()

            VStack(spacing: 6) {
                Text(startupStatus)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.muted)
                    .frame(height: 22)

                Text("恶世科技")
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.muted.opacity(0.55))
            }
            .padding(.bottom, 30)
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
        withAnimation(.easeOut(duration: 0.25)) {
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
