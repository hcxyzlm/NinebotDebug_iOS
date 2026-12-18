import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Exact dark automotive aesthetic palette & reusable bespoke UI primitives matching NinebotDebug Android `AppUi.java`.
enum AppTheme {
    static let bg = Color(hex: 0x101216)
    static let surface = Color(hex: 0x191C22)
    static let surfaceAlt = Color(hex: 0x22262D)
    static let border = Color(hex: 0x2C313A)
    static let text = Color(hex: 0xF4F6FA)
    static let muted = Color(hex: 0x929BAA)
    static let disabledText = Color(hex: 0x626B78)
    static let accent = Color(hex: 0xEE4B58)
    static let ink = Color(hex: 0x2A1014)
    static let error = Color(hex: 0xFF9F9F)
    static let crimsonTint = Color(hex: 0x402329)

    static func hapticSelection() {
        #if os(iOS)
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
        #endif
    }

    static func hapticImpact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
        #endif
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(r: UInt8, g: UInt8, b: UInt8) {
        self.init(.sRGB, red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0, opacity: 1.0)
    }
}

/// Tactile spring scale press feedback mirroring `AppMotion.pressFeedback`.
struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// Rounded dark surface card matching `AppUi.card`.
struct AppCard<Content: View>: View {
    var padding: EdgeInsets = EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18)
    var cornerRadius: CGFloat = 20
    var showBorder: Bool = true
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(showBorder ? AppTheme.border : .clear, lineWidth: 1)
            )
    }
}

/// Signature 3×14pt crimson vertical accent bar section header (`createSectionLabel`).
struct SectionAccentHeader: View {
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(AppTheme.accent)
                .frame(width: 3, height: 14)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppTheme.text)
            Spacer()
        }
        .padding(.leading, 2)
        .padding(.top, 18)
        .padding(.bottom, 6)
    }
}

/// Bespoke primary / secondary pill action button matching `AppUi.styleButton`.
struct NinebotActionButton: View {
    let title: String
    var accent: Bool = false
    var isDisabled: Bool = false
    var height: CGFloat = 48
    let action: () -> Void

    var body: some View {
        Button {
            AppTheme.hapticImpact(.light)
            action()
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(isDisabled ? AppTheme.disabledText : (accent ? AppTheme.ink : AppTheme.text))
                .frame(maxWidth: .infinity)
                .frame(minHeight: height)
                .padding(.horizontal, 14)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(isDisabled ? AppTheme.surfaceAlt : (accent ? AppTheme.accent : AppTheme.surfaceAlt))
                )
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(isDisabled)
    }
}

/// Two-line icon tile operation row matching `createOperationButton` (with board/display icon + chevron).
struct OperationRowButton: View {
    let icon: String
    let title: String
    let subtitle: String
    var badgeText: String? = nil
    var badgeColor: Color = AppTheme.accent
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            AppTheme.hapticImpact(.light)
            action()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isDisabled ? AppTheme.surfaceAlt.opacity(0.6) : AppTheme.surfaceAlt)
                        .frame(width: 40, height: 40)
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(isDisabled ? AppTheme.disabledText : AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(isDisabled ? AppTheme.disabledText : AppTheme.text)
                            .lineLimit(1)
                        if let badgeText {
                            Text(badgeText)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(badgeColor.opacity(0.18))
                                .foregroundColor(isDisabled ? AppTheme.disabledText : badgeColor)
                                .clipShape(Capsule())
                        }
                    }
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(isDisabled ? AppTheme.disabledText.opacity(0.8) : AppTheme.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isDisabled ? AppTheme.disabledText.opacity(0.5) : AppTheme.muted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(isDisabled)
    }
}

/// Hairline dark divider inside cards.
struct AppDivider: View {
    var horizontalInset: CGFloat = 12
    var body: some View {
        Rectangle()
            .fill(AppTheme.border.opacity(0.75))
            .frame(height: 1)
            .padding(.horizontal, horizontalInset)
    }
}

/// Collapsible section matching `addCollapsibleSection` on the Firmware page.
struct CollapsibleSection<Content: View>: View {
    let title: String
    @State private var isExpanded: Bool
    @ViewBuilder let content: Content

    init(title: String, initiallyExpanded: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self._isExpanded = State(initialValue: initiallyExpanded)
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                AppTheme.hapticSelection()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(AppTheme.text)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppTheme.muted)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                content
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.top, 6)
    }
}

/// 5-segment crimson pill selector matching `LightingEditorDialog` & `PowerPeakDialog`.
struct CrimsonModeSegmentPicker<T: Hashable>: View {
    let items: [(value: T, label: String)]
    @Binding var selection: T
    var isDisabled: Bool = false
    var onSelect: ((T) -> Void)? = nil

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.value) { item in
                let selected = selection == item.value
                Button {
                    guard !isDisabled else { return }
                    AppTheme.hapticSelection()
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.8)) {
                        selection = item.value
                    }
                    onSelect?(item.value)
                } label: {
                    Text(item.label)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundColor(selected ? AppTheme.ink : AppTheme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(selected ? AppTheme.accent : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppTheme.surface)
        )
        .opacity(isDisabled ? 0.5 : 1.0)
    }
}

/// Custom flat dark slider matching `UiSlider`.
struct SleekSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var isDisabled: Bool = false

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - 24)
            let fraction = (value - range.lowerBound) / max(0.0001, range.upperBound - range.lowerBound)
            let clampedFraction = min(1, max(0, fraction))
            let thumbX = 12 + width * clampedFraction

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppTheme.surfaceAlt)
                    .frame(height: 6)
                    .padding(.horizontal, 12)

                Capsule()
                    .fill(AppTheme.accent)
                    .frame(width: max(6, width * clampedFraction), height: 6)
                    .padding(.leading, 12)

                Circle()
                    .fill(AppTheme.text)
                    .frame(width: 22, height: 22)
                    .overlay(Circle().stroke(AppTheme.accent, lineWidth: 3))
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                    .position(x: thumbX, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard !isDisabled else { return }
                        let rel = min(1, max(0, (drag.location.x - 12) / width))
                        let raw = range.lowerBound + rel * (range.upperBound - range.lowerBound)
                        let stepped = (raw / step).rounded() * step
                        let clamped = min(range.upperBound, max(range.lowerBound, stepped))
                        if clamped != value {
                            value = clamped
                            AppTheme.hapticSelection()
                        }
                    }
            )
        }
        .frame(height: 44)
        .opacity(isDisabled ? 0.45 : 1.0)
    }
}

/// 5pt slim rounded OTA progress bar matching `UiProgressView`.
struct SlimProgressBar: View {
    let progress: Double // 0...1
    var failed: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppTheme.surfaceAlt)
                Capsule()
                    .fill(failed ? AppTheme.error : AppTheme.accent)
                    .frame(width: max(progress > 0 ? 6 : 0, geo.size.width * min(1, max(0, progress))))
                    .animation(.easeOut(duration: 0.16), value: progress)
            }
        }
        .frame(height: 5)
    }
}
