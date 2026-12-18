import SwiftUI

/// Faithfully restores Android `ContributorsActivity.java` with all 11 contributors
/// and crimson-tinted rounded monogram avatars (`#402329` bg, `#EE4B58` initial).
struct ContributorsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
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

                Text("贡献人员")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(AppTheme.text)
                Spacer()
            }
            .padding(.horizontal, 22)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("\(ContributorInfo.all.count) 位伙伴，一起让调试更好用。")
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.muted)
                        .padding(.leading, 2)

                    AppCard(padding: EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)) {
                        VStack(spacing: 0) {
                            ForEach(Array(ContributorInfo.all.enumerated()), id: \.element.id) { idx, person in
                                if idx > 0 {
                                    AppDivider(horizontalInset: 0)
                                }
                                HStack(spacing: 16) {
                                    Text(person.name.prefix(1).uppercased())
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundColor(AppTheme.accent)
                                        .frame(width: 48, height: 48)
                                        .background(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .fill(AppTheme.crimsonTint)
                                        )

                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(person.name)
                                            .font(.system(size: 17, weight: .bold))
                                            .foregroundColor(AppTheme.text)
                                        Text(person.role)
                                            .font(.system(size: 12))
                                            .foregroundColor(AppTheme.muted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 16)
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
            }
        }
        .background(AppTheme.bg.ignoresSafeArea())
        .navigationBarHidden(true)
    }
}
