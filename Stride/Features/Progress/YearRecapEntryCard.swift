import SwiftUI

/// The way into the year-in-running recap: a card with the app mark, "Your 2026 in
/// running", and a line saying what's inside. Tapping it opens `YearRecapView` full screen.
///
/// Used at the top of Achievements all year, and on Home in December and January with a
/// close button (`onDismiss`). A plain card rather than a hero: both screens already have
/// their hero, and Route Loop allows one per screen.
///
/// In December Home shows it `featured`: higher up, with a larger mark, a title-sized
/// line and a "See your year" button, so the recap is hard to miss in the month people
/// look back (`YearRecapSeason.isFeaturedSeason`). Still a card, not a second hero.
struct YearRecapEntryCard: View {
    let year: Int
    /// The larger December layout on Home.
    var featured = false
    /// Shown on Home only; Achievements keeps the card for good.
    var onDismiss: (() -> Void)?

    @Environment(AppSettings.self) private var appSettings
    @State private var isPresenting = false

    private var isInProgress: Bool {
        Calendar.current.component(.year, from: Date()) == year
    }

    var body: some View {
        Group {
            if featured {
                featuredBody
            } else {
                compactBody
            }
        }
        .padding(AppSpacing.lg)
        .strideCard()
        .fullScreenCover(isPresented: $isPresenting) {
            YearRecapView(year: year)
                .environment(appSettings)
        }
    }

    // MARK: - Featured (Home in December)

    private var featuredBody: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                StrideAppMark(size: 64)
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(isInProgress ? "\(String(year)) so far" : String(year))
                        .strideEyebrow()
                        .foregroundStyle(Color.brandText)
                    Text("Your year in running")
                        .font(.dsTitle3)
                        .foregroundStyle(.primary)
                    Text("Your distance, streaks and best times, ready to share.")
                        .font(.dsFootnote)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let onDismiss {
                    dismissButton(onDismiss)
                        .padding(.top, -AppSpacing.sm)
                        .padding(.trailing, -AppSpacing.sm)
                }
            }
            // Secondary, not the route: Home's one primary action is today's Start.
            Button("See your \(String(year))") {
                isPresenting = true
            }
            .buttonStyle(.strideButton(.secondary))
            .accessibilityHint("Opens your year in running")
        }
    }

    // MARK: - Compact (Achievements, Home in January)

    private var compactBody: some View {
        HStack(spacing: AppSpacing.md) {
            Button {
                isPresenting = true
            } label: {
                HStack(spacing: AppSpacing.md) {
                    StrideAppMark(size: 48)
                    VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                        Text(isInProgress ? "\(String(year)) so far" : String(year))
                            .strideEyebrow()
                            .foregroundStyle(.textSecondary)
                        Text("Your year in running")
                            .font(.bodyStrong)
                            .foregroundStyle(.primary)
                        Text("Your distance, streaks and best times, ready to share.")
                            .font(.dsFootnote)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if onDismiss == nil {
                        StrideIcon(name: .chevronRight, size: 12, color: .secondary, strokeWeight: 2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(BouncyButtonStyle())
            .accessibilityHint("Opens your year in running")

            if let onDismiss {
                dismissButton(onDismiss)
            }
        }
    }

    private func dismissButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            StrideIcon(name: .close, size: 12, color: .secondary, strokeWeight: 2)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide year in running")
    }
}
