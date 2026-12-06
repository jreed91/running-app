import SwiftUI
import MapKit

// Part of `RunSummaryView` (D1).
// The run's own summary: the plan link, the hero (numbers, vitals and the plan
// verdict), the route map, and the conditions row — the parts of the screen that
// describe the run itself rather than reading it back to the runner.

extension RunSummaryView {

    // MARK: Link to planned workout

    var linkToPlannedWorkoutButton: some View {
        Button {
            showAssociateSheet = true
        } label: {
            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .link, size: 16, color: .brand, strokeWeight: 2)
                Text("Link to a planned workout")
                    .font(.dsSubhead.weight(.semibold))
                    .foregroundStyle(.brandText)
                Spacer()
                StrideIcon(name: .chevronRight, size: 12, color: .secondary, strokeWeight: 2)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.md)
            .strideCard()
        }
        .buttonStyle(.plain)
    }

    // MARK: Title block

    /// The screen's hero: what the run was, its distance (or time), its time and pace, the
    /// vitals that used to fill a separate stats grid, and how it went against the plan.
    var titleBlock: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(spacing: AppSpacing.sm) {
                Circle()
                    .fill(workoutTone)
                    .frame(width: 8, height: 8)
                    // The tinted glow that used to sit here had `radius: 0` at zero
                    // offset, so it drew the shape exactly behind itself and rendered
                    // nothing. The stroke below is what actually halos the dot (U1).
                    .overlay(Circle().stroke(workoutTone.opacity(0.25), lineWidth: 6))
                // The dot carries the workout type's colour; the words stay neutral, since
                // zone colours are data, not text decoration.
                Text(kickerTitle)
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Circle()
                    .fill(.tertiary)
                    .frame(width: 3, height: 3)
                Text(workout.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))
                    .font(.dsCaption2.weight(.semibold))
                    .foregroundStyle(.textSecondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xsPlus) {
                Text(heroMetric.value)
                    // The card's hero number keeps its 56pt design size and scales
                    // from there, rather than snapping down to `dsLargeTitle` (U2).
                    .font(.system(size: heroMetricSize, weight: .semibold, design: .rounded).monospacedDigit())
                    .kerning(-2.2)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Text(heroMetric.unit)
                    .font(.dsCallout.weight(.semibold))
                    .foregroundStyle(.textSecondary)
            }

            // A cross-training session with no distance already leads with its time, and
            // has no running pace to follow it with (B8).
            if !leadsWithDuration {
                HStack(spacing: AppSpacing.md) {
                    metricInline(value: workout.durationSeconds.durationString, label: "total")
                    if showsPace {
                        Text("·").foregroundStyle(.tertiary)
                        metricInline(
                            value: workout.averagePaceSecondsPerKm.paceValueString(unit: appSettings.unitPreference),
                            label: appSettings.unitPreference.paceLabel
                        )
                    }
                }
            }

            let vitals = heroVitals
            if !vitals.isEmpty {
                Divider()
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 68), spacing: AppSpacing.sm, alignment: .leading)],
                    alignment: .leading,
                    spacing: AppSpacing.sm
                ) {
                    ForEach(vitals) { vital in
                        vitalCell(vital)
                    }
                }
            }

            planVerdict
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .heroCard()
        .padding(.top, AppSpacing.sm)
    }

    private func metricInline(value: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
            Text(value)
                .font(.dsFootnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
            Text(label)
                .font(.dsFootnote.weight(.medium))
                .foregroundStyle(.textSecondary)
        }
    }

    // MARK: Route map

    /// The route, drawn by its own view so it decodes the route once per change of the
    /// stored route rather than on every redraw of this screen. This screen redraws for
    /// each word of a streaming coach read, and each redraw decoded the whole GPS trace
    /// (thousands of points of JSON) two or three times and rebuilt the map's polyline.
    var routeMap: some View {
        RunRouteMap(routeData: workout.routeData)
            .equatable()
    }

    // MARK: Vitals

    /// One of the run's secondary figures in the hero.
    struct RunVital: Identifiable {
        let label: String
        let value: String
        let unit: String?
        var id: String { label }
    }

    /// Heart rate, cadence and climb. Distance, time and pace are the hero's own lines and
    /// are not repeated. The estimated VO₂ max cell is gone from this screen: Progress
    /// carries fitness, and a tempo run's pace insights page still shows this run's VDOT.
    var heroVitals: [RunVital] {
        var vitals: [RunVital] = []
        if let hr = workout.averageHeartRate {
            vitals.append(RunVital(
                label: String(localized: "Avg HR"), value: "\(Int(hr))", unit: "bpm"
            ))
        }
        if let maxHR = workout.maxHeartRate {
            vitals.append(RunVital(
                label: String(localized: "Max HR"), value: "\(Int(maxHR))", unit: "bpm"
            ))
        }
        // Cadence was live-only until A5 — the HUD showed it mid-run and nothing kept
        // it, so the run you had just finished could not tell you what it was.
        if let cadence = workout.averageCadenceStepsPerMinute, cadence > 0 {
            vitals.append(RunVital(
                label: String(localized: "Cadence"), value: "\(Int(cadence.rounded()))", unit: "spm"
            ))
        }
        if let gain = workout.elevationGainMeters {
            vitals.append(RunVital(
                label: String(localized: "Elevation"),
                // Rounded, as the share card and Progress write it, so one run never
                // reads 193 ft here and 194 ft there.
                value: gain.elevationValue(unit: appSettings.unitPreference).decimalString(fractionDigits: 0),
                unit: appSettings.unitPreference.elevationLabel
            ))
        }
        return vitals
    }

    private func vitalCell(_ vital: RunVital) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(vital.value)
                    .font(.dsHeadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if let unit = vital.unit {
                    Text(unit)
                        .font(.dsCaption2.weight(.medium))
                        .foregroundStyle(.textSecondary)
                }
            }
            Text(vital.label)
                .font(.dsCaption2.weight(.semibold))
                .foregroundStyle(.textSecondary)
        }
        // One element per figure, or VoiceOver reads a number with no hint which metric
        // it belongs to (N18).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(vital.label)
        .accessibilityValue(SpokenMetric.spoken(value: vital.value, unit: vital.unit))
    }

    // MARK: Conditions

    /// The weather as one row rather than a headed three-column card: it is context for
    /// the run, not a reading of it.
    @ViewBuilder
    var weatherSection: some View {
        if let w = workout.weather {
            let unit = appSettings.unitPreference
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                HStack(spacing: AppSpacing.md) {
                    Image(systemName: w.conditionSymbol)
                        .font(.dsTitle3)
                        .symbolRenderingMode(.multicolor)
                        .frame(width: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                        Text("\(w.temperatureString(unit: unit)) · \(w.conditionDescription)")
                            .font(.dsSubhead.weight(.semibold))
                            .foregroundStyle(.primary)
                        let feels = w.feelsLikeString(unit: unit)
                        let wind = w.windString(unit: unit)
                        Text("Feels \(feels) · \(Int(w.humidityPercent))% humidity · \(wind) wind")
                            .font(.dsCaption)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                AppleWeatherAttribution()
                    .padding(.leading, 44) // under the text, past the 32 pt symbol and its 12 pt gap
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.md)
            .strideCard(cornerRadius: AppRadius.md)
        }
    }
}

// MARK: - RunRouteMap

/// The run screen's route map. Equatable on the stored route, so a redraw of the screen
/// around it (a coach read streaming in, a chart selection) skips it entirely.
struct RunRouteMap: View, Equatable {
    let routeData: Data?

    var body: some View {
        let coordinates = (routeData?.decode([Coordinate].self) ?? []).map(\.clCoordinate)
        Group {
            if coordinates.isEmpty {
                RoundedRectangle(cornerRadius: AppRadius.md)
                    .fill(.surfaceSecondary)
                    .frame(height: 180)
                    .overlay {
                        Label("No route data", systemImage: "map")
                            .font(.dsCaption.weight(.semibold))
                            .foregroundStyle(.textSecondary)
                    }
            } else {
                // No label on the map: the run's type is already the title and the hero's
                // eyebrow, and a third "Easy" on the route only crowded it.
                // Pinch to zoom, but no panning: a one-finger drag that started on the map
                // moved the map instead of scrolling the summary.
                Map(interactionModes: [.zoom]) {
                    MapPolyline(coordinates: coordinates)
                        .stroke(.route, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    if let start = coordinates.first {
                        Annotation("Start", coordinate: start, anchor: .center) {
                            StartPin(diameter: 18)
                                .appShadow(.e2)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                // Muted, so the route reads first — the night map of the Route Loop.
                .mapStyle(.standard(emphasis: .muted))
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.md))
            }
        }
    }
}
