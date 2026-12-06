import SwiftUI

/// Time in heart-rate zones on Progress: one row per zone, hardest first, with the
/// zone's name, time and share, and the share as a bar under it. Times are totals over
/// the period ("19h 38m"), not clock readings like "19:37:59".
///
/// This was a Swift Charts bar chart over a categorical Z1–Z5 axis, which drew its labels
/// on the gridlines (struck through) and each bar half a row off its label, then repeated
/// the same five rows under it. Rows, as the run summary draws its zones, say it once.
struct HeartRateZoneList: View {
    let slices: [HRZoneSlice]
    /// Which max HR the zones use and where it came from; see `basisNote`.
    let note: String?

    private var total: Double { slices.reduce(0) { $0 + $1.seconds } }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            ForEach(slices.reversed()) { slice in
                row(slice)
            }
            if let note {
                Text(note)
                    .font(.dsCaption2)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ slice: HRZoneSlice) -> some View {
        let share = total > 0 ? slice.seconds / total : 0
        let percent = Int((share * 100).rounded())
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: AppSpacing.smPlus) {
                Circle().fill(slice.zone.color).frame(width: 9, height: 9)
                Text(slice.zone.displayTitle).font(.dsCaption)
                Spacer()
                Text(slice.seconds.totalTimeString).font(.dsCaption).monospacedDigit()
                Text("\(percent)%")
                    .font(.dsCaption2).foregroundStyle(.textSecondary)
                    .frame(minWidth: 38, alignment: .trailing)
            }
            // `GeometryReader` for the bar's width, as the run summary's zone bar does (U7).
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    if slice.seconds > 0 {
                        Capsule()
                            .fill(slice.zone.color)
                            .frame(width: max(4, geo.size.width * CGFloat(share)))
                    }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(slice.zone.displayTitle), \(slice.seconds.totalTimeString), \(percent) percent"))
    }

    /// Where the max HR behind the zones comes from, so a lopsided split can be read
    /// against it. The zones are % of max HR, so an estimate that is too low pushes
    /// ordinary running into Z4 and Z5. `peakBPM` is the highest sample in the period.
    static func basisNote(profile: UserProfile?, maxHR: Double?, peakBPM: Double?) -> String? {
        guard let maxHR, let profile else { return nil }
        let bpm = Int(maxHR.rounded())
        var note: String
        if let set = profile.maxHeartRateBPM, set > 0 {
            note = String(
                localized: "Zones use your max HR of \(bpm) bpm.",
                comment: "Progress, heart-rate zones card: the max HR the zones are built on, set by the runner"
            )
        } else if let age = profile.age, age > 0 {
            note = String(
                localized: "Zones use a max HR of \(bpm) bpm, estimated from your age. Set your own in Settings.",
                comment: "Progress, heart-rate zones card: max HR estimated from the runner's age"
            )
        } else {
            note = String(
                localized: """
                Zones use a max HR of \(bpm) bpm, estimated for age \(UserProfile.assumedAge). \
                Add your age or max HR in Settings.
                """,
                comment: "Progress, heart-rate zones card: max HR estimated for an assumed age, nothing set yet"
            )
        }
        if let peakBPM, peakBPM > maxHR {
            note += " " + String(
                localized: "Your runs in this period reached \(Int(peakBPM.rounded())) bpm, so your max is likely higher.",
                comment: "Progress, heart-rate zones card: a recorded heart rate above the max HR in use"
            )
        }
        return note
    }
}
