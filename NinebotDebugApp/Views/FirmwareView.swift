import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

/// Faithfully restores Android `buildFirmwarePage`:
/// - Model selector dropdown card + active profile subtitle
/// - Featured MZMIX2024 Lighting v14 card
/// - Collapsible sections: 原厂恢复 / 其他固件 / 本地文件 / 运行记录
struct FirmwareView: View {
    @EnvironmentObject private var session: VehicleSessionViewModel
    @State private var showModelPicker = false
    @State private var pickingBoard: FirmwareTargetBoard?
    @State private var pendingTftTransportAsset: FirmwareAssetDescriptor?
    @State private var showCustomTftTransportDialog = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text("选择车型，再选择需要的固件。")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.muted)
                    .padding(.bottom, 16)

                // Model Selector Card
                Button {
                    guard !session.isInteractiveBusy else { return }
                    AppTheme.hapticSelection()
                    showModelPicker = true
                } label: {
                    AppCard(padding: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18)) {
                        HStack(spacing: 14) {
                            Image(systemName: "cpu.fill")
                                .font(.system(size: 22))
                                .foregroundColor(AppTheme.accent)
                            Text(session.selectedProfile.rawValue)
                                .font(.system(size: 16, weight: .bold))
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

                Text("当前方案 · \(session.selectedProfile.rawValue)")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.muted)
                    .padding(.leading, 2)
                    .padding(.top, 10)
                    .padding(.bottom, 12)

                // Featured Card: MZMIX2024 DIS Menu Companion Firmware v14 TFT R4
                if let lightingV14 = featuredLightingV14Asset {
                    AppCard(padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)) {
                        OperationRowButton(
                            icon: "sparkles",
                            title: "DIS 菜单配套固件 v14 TFT R4",
                            subtitle: "P 档与行车灯 · 可调爆闪 · 配套 TFT v19.4 设置通讯",
                            badgeText: "推荐",
                            badgeColor: AppTheme.accent,
                            isDisabled: !canFlash
                        ) {
                            session.requestBuiltInFlash(lightingV14, tftTransport: .ble)
                        }
                    }
                    .padding(.bottom, 6)
                }

                // 1. 原厂恢复 (Expanded by default for fast safe access)
                CollapsibleSection(title: "原厂恢复", initiallyExpanded: true) {
                    AppCard(padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)) {
                        VStack(spacing: 0) {
                            if let disStock = stockDisAsset {
                                OperationRowButton(
                                    icon: "memorychip",
                                    title: "仪表控制器 DIS · \(disStock.title)",
                                    subtitle: "\(disStock.subtitle) · \(formatSize(disStock.expectedSize))",
                                    badgeText: disStock.isThirdParty ? "第三方上传" : "原厂",
                                    badgeColor: disStock.isThirdParty ? .orange : .blue,
                                    isDisabled: !canFlash
                                ) {
                                    session.requestBuiltInFlash(disStock, tftTransport: .ble)
                                }
                            }

                            AppDivider()

                            if let tftStock = stockTftAsset {
                                OperationRowButton(
                                    icon: "display",
                                    title: "显示屏 TFT · 恢复原厂固件",
                                    subtitle: "\(tftStock.subtitle) · \(formatSize(tftStock.expectedSize))",
                                    badgeText: "原厂",
                                    badgeColor: .blue,
                                    isDisabled: !canFlash
                                ) {
                                    pendingTftTransportAsset = tftStock
                                }
                            } else {
                                OperationRowButton(
                                    icon: "display",
                                    title: "显示屏 TFT",
                                    subtitle: "当前型号暂无内置 TFT 固件",
                                    isDisabled: true
                                ) {}
                            }
                        }
                    }
                }

                // 2. 其他固件
                CollapsibleSection(title: "其他固件", initiallyExpanded: true) {
                    AppCard(padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)) {
                        let extras = otherAssets
                        if extras.isEmpty {
                            Text("当前车型方案暂无其他内置扩展固件")
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.muted)
                                .padding(14)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(extras.enumerated()), id: \.element.id) { idx, asset in
                                    if idx > 0 { AppDivider() }
                                    OperationRowButton(
                                        icon: asset.targetBoard == .tft ? "display" : "bolt.fill",
                                        title: "\(asset.targetBoard.rawValue) · \(asset.title)",
                                        subtitle: "\(asset.subtitle) · \(formatSize(asset.expectedSize))",
                                        badgeText: asset.isThirdParty ? "第三方上传" : nil,
                                        badgeColor: .orange,
                                        isDisabled: !canFlash
                                    ) {
                                        if asset.targetBoard == .tft {
                                            pendingTftTransportAsset = asset
                                        } else {
                                            session.requestBuiltInFlash(asset, tftTransport: .ble)
                                        }
                                    }

                                    if asset.id == "mzmix2024-tft-menu-v19-4" {
                                        Text("需要配合刷写 DIS v14 TFT R4，否则无法与设置菜单通讯")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(AppTheme.accent)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 16)
                                            .padding(.bottom, 10)
                                    }
                                }
                            }
                        }
                    }
                }

                // 3. 本地文件
                CollapsibleSection(title: "本地文件") {
                    AppCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(customSummaryDisplay)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(AppTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 10) {
                                NinebotActionButton(
                                    title: "选择 DIS",
                                    accent: false,
                                    isDisabled: session.isInteractiveBusy
                                ) {
                                    pickingBoard = .dis
                                }
                                NinebotActionButton(
                                    title: "写入 DIS",
                                    accent: true,
                                    isDisabled: !canFlash || session.customDisData == nil
                                ) {
                                    session.requestCustomFlash(board: .dis, tftTransport: .ble)
                                }
                            }

                            HStack(spacing: 10) {
                                NinebotActionButton(
                                    title: "选择 TFT",
                                    accent: false,
                                    isDisabled: session.isInteractiveBusy
                                ) {
                                    pickingBoard = .tft
                                }
                                NinebotActionButton(
                                    title: "写入 TFT",
                                    accent: true,
                                    isDisabled: !canFlash || session.customTftData == nil
                                ) {
                                    showCustomTftTransportDialog = true
                                }
                            }
                        }
                    }
                }

                // 4. 运行记录
                CollapsibleSection(title: "运行记录") {
                    AppCard(padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("BLE / OTA 诊断日志（最近 \(min(80, session.logs.count)) 条）")
                                    .font(.system(size: 11))
                                    .foregroundColor(AppTheme.muted)
                                Spacer()
                                Button("复制") {
                                    #if os(iOS)
                                    UIPasteboard.general.string = session.logs.map(\.formattedLine).joined(separator: "\n")
                                    #endif
                                }
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(AppTheme.accent)
                                Button("清空") {
                                    session.logStore.clear()
                                    session.logs.removeAll()
                                }
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(AppTheme.muted)
                                .padding(.leading, 10)
                            }

                            if session.logs.isEmpty {
                                Text("READY")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AppTheme.muted)
                            } else {
                                Text(session.logs.suffix(80).map(\.formattedLine).joined(separator: "\n"))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(AppTheme.muted)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .background(AppTheme.bg)
        .sheet(isPresented: $showModelPicker) {
            ModelPickerSheet(selection: $session.selectedProfile)
        }
        .fileImporter(
            isPresented: Binding(
                get: { pickingBoard != nil },
                set: { if !$0 { pickingBoard = nil } }
            ),
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { result in
            guard let board = pickingBoard else { return }
            pickingBoard = nil
            if case .success(let urls) = result, let first = urls.first {
                session.importCustomFirmware(url: first, board: board)
            }
        }
        .confirmationDialog(
            "选择 TFT 写入通道",
            isPresented: Binding(
                get: { pendingTftTransportAsset != nil },
                set: { if !$0 { pendingTftTransportAsset = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let asset = pendingTftTransportAsset {
                Button("Wi-Fi 高速写入（手动连热点 · 推荐）") {
                    session.requestBuiltInFlash(asset, tftTransport: .wifiManual)
                }
                Button("Wi-Fi 高速写入（自动加入热点）") {
                    session.requestBuiltInFlash(asset, tftTransport: .wifiAuto)
                }
                Button("蓝牙 BLE 兼容写入（trans_mode=5）") {
                    session.requestBuiltInFlash(asset, tftTransport: .ble)
                }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog(
            "选择自定义 TFT 写入通道",
            isPresented: $showCustomTftTransportDialog,
            titleVisibility: .visible
        ) {
            Button("Wi-Fi 高速写入（手动连热点 · 推荐）") {
                session.requestCustomFlash(board: .tft, tftTransport: .wifiManual)
            }
            Button("Wi-Fi 高速写入（自动加入热点）") {
                session.requestCustomFlash(board: .tft, tftTransport: .wifiAuto)
            }
            Button("蓝牙 BLE 兼容写入") {
                session.requestCustomFlash(board: .tft, tftTransport: .ble)
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var canFlash: Bool {
        session.isAuthenticated && !session.isInteractiveBusy
    }

    private var featuredLightingV14Asset: FirmwareAssetDescriptor? {
        guard session.selectedProfile == .mzmix2024 else { return nil }
        return FirmwareCatalog.disAssets(for: .mzmix2024).first { $0.id == "mzmix2024-dis-lighting-v14" }
    }

    private var stockDisAsset: FirmwareAssetDescriptor? {
        FirmwareCatalog.disAssets(for: session.selectedProfile).first(where: \.isStockRecovery)
    }

    private var stockTftAsset: FirmwareAssetDescriptor? {
        FirmwareCatalog.tftAssets(for: session.selectedProfile).first(where: \.isStockRecovery)
    }

    private var otherAssets: [FirmwareAssetDescriptor] {
        let dis = FirmwareCatalog.disAssets(for: session.selectedProfile).filter {
            !$0.isStockRecovery && $0.id != "mzmix2024-dis-lighting-v14"
        }
        let tft = FirmwareCatalog.tftAssets(for: session.selectedProfile).filter { !$0.isStockRecovery }
        return dis + tft
    }

    private var customSummaryDisplay: String {
        let disLine = session.customDisSummary.isEmpty ? "DIS：未选择 .bin 文件" : "DIS：\(session.customDisSummary)"
        let tftLine = session.customTftSummary.isEmpty ? "TFT：未选择 .bin 文件" : "TFT：\(session.customTftSummary)"
        return "\(disLine)\n\(tftLine)"
    }

    private func formatSize(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
