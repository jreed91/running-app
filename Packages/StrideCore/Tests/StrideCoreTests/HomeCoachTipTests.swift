import Foundation
import Testing
@testable import StrideCore

/// Home's AI-written coach tip: the prompt, the checks on a draft, what Home draws and
/// the cache (`HomeCoachTip`, `HomeCoachTipStore`).
struct HomeCoachTipTests {

    private let calendar = Calendar.current
    private let now = Calendar.current.date(
        from: DateComponents(year: 2027, month: 3, day: 17, hour: 7)
    ) ?? .now

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: now) ?? now
    }

    private func facts(runs: [HomeLayoutFacts.Run]? = nil, now override: Date? = nil) -> HomeLayoutFacts {
        HomeLayoutFacts(
            now: override ?? now,
            runs: runs ?? [
                .init(
                    date: day(-1), type: .easy, meters: 8_000, seconds: 2_880, feel: .easy,
                    effort: RunEffortCheck(hardEffortPercent: 41, maxHRIsEstimated: false)
                ),
                .init(date: day(-3), type: .tempo, meters: 10_000, seconds: 3_000, feel: nil)
            ],
            week: [
                .init(date: day(-1), type: .easy, meters: 8_000, isCompleted: true),
                .init(date: day(0), type: .longRun, meters: 18_000, isCompleted: false)
            ],
            race: nil,
            weather: nil,
            breakNote: nil,
            coachTip: nil,
            offered: []
        )
    }

    private let fuel = SmartCoachCard(
        kind: .longRunFuel,
        title: "Practise your fuelling",
        message: "Take 65 g an hour from about forty-five minutes in, with 450 ml an hour of fluid.",
        glance: "65 g an hour, with 450 ml an hour of fluid.",
        tone: .neutral,
        score: 0.6,
        derivation: "0.9 g/kg/h · 72 kg · ~1.9 h"
    )

    private let load = SmartCoachCard(
        kind: .load,
        title: "Big week — hold it there",
        message: "You've covered 52.0 km in the last seven days, 26% up on the seven before.",
        glance: "Volume is up sharply.",
        tone: .caution,
        score: 0.42
    )

    private func validated(_ draft: HomeCoachTipDraft, findings: [SmartCoachCard]? = nil) -> HomeCoachTip? {
        HomeCoachTip.validated(
            draft,
            facts: facts(),
            findings: findings ?? [fuel, load],
            unit: .metric,
            modelName: "Apple Intelligence",
            calendar: calendar
        )
    }

    // MARK: Prompt

    @Test func promptCarriesTheSituationTheHeartRateReadAndTheFindings() {
        let prompt = HomeCoachTip.prompt(facts: facts(), findings: [fuel, load], unit: .metric, calendar: calendar)
        #expect(prompt.contains("Today: Wednesday"))
        #expect(prompt.contains("run too hard"))
        #expect(prompt.contains("id: longRunFuel"))
        #expect(prompt.contains("id: load"))
        #expect(prompt.contains("65 g an hour"))
        // The working stays out: its figures aren't advice.
        #expect(!prompt.contains("0.9 g/kg/h"))
    }

    @Test func promptSaysWhenNothingWasNoticed() {
        let prompt = HomeCoachTip.prompt(facts: facts(), findings: [], unit: .metric, calendar: calendar)
        #expect(prompt.contains("noticed nothing"))
    }

    @Test func findingsAreCappedAndOnePerKind() {
        let many = [fuel, load, fuel, load, fuel]
        #expect(HomeCoachTip.findings(many).map(\.kind) == [.longRunFuel, .load])
    }

    // MARK: Validation

    @Test func acceptsAFindingInItsOwnWords() {
        let tip = validated(HomeCoachTipDraft(
            topic: "longRunFuel",
            title: "Fuel today's long run",
            message: "From forty-five minutes in, take 65 g an hour and drink 450 ml an hour."
        ))
        #expect(tip?.topic == "longRunFuel")
        #expect(tip?.modelName == "Apple Intelligence")
    }

    @Test func refusesAFuellingTipThatDropsAnAmount() {
        let tip = validated(HomeCoachTipDraft(
            topic: "longRunFuel",
            title: "Fuel today's long run",
            message: "Take 65 g an hour from forty-five minutes in."
        ))
        #expect(tip == nil)
    }

    @Test func refusesANumberThatIsNowhereInTheFacts() {
        let tip = validated(HomeCoachTipDraft(
            topic: "load",
            title: "Hold the volume",
            message: "You ran 52.0 km this week, so keep the next one under 45 km."
        ))
        #expect(tip == nil)
    }

    @Test func acceptsFactNumbersInAnyFormat() {
        // "18 km" against the facts' "18.0 km" is the same number.
        let tip = validated(HomeCoachTipDraft(
            topic: "own",
            title: "Slow the long run down",
            message: "Yesterday's easy run was too hard by heart rate. Keep today's 18 km truly easy."
        ))
        #expect(tip?.topic == HomeCoachTip.ownTopic)
    }

    @Test func anOwnTipCannotBorrowAFindingsAmount() {
        let tip = validated(HomeCoachTipDraft(
            topic: "own",
            title: "Eat on the move",
            message: "Take 65 g an hour on today's long run."
        ))
        #expect(tip == nil)
    }

    @Test func refusesAnUnknownTopicAndBlankOrOverlongText() {
        #expect(validated(HomeCoachTipDraft(topic: "cadence", title: "Quick feet", message: "Turn over faster.")) == nil)
        #expect(validated(HomeCoachTipDraft(topic: "own", title: " ", message: "Go easy today.")) == nil)
        let long = String(repeating: "Go easy. ", count: 60)
        #expect(validated(HomeCoachTipDraft(topic: "own", title: "Easy", message: long)) == nil)
    }

    // MARK: Showing

    @Test func aFindingTipKeepsTheFindingsPresentation() throws {
        let tip = try #require(validated(HomeCoachTipDraft(
            topic: "load",
            title: "Hold this week's volume",
            message: "52.0 km is 26% up on the week before. Repeat it before adding more."
        )))
        guard case .finding(let card) = tip.content(findings: [fuel, load]) else {
            Issue.record("expected a finding")
            return
        }
        #expect(card.kind == .load)
        #expect(card.tone == .caution)
        #expect(card.title == "Hold this week's volume")
        #expect(card.glance == load.glance)
    }

    @Test func aTipWhoseFindingWentAwayIsNotShown() throws {
        let tip = try #require(validated(HomeCoachTipDraft(
            topic: "load",
            title: "Hold this week's volume",
            message: "52.0 km is 26% up on the week before."
        )))
        #expect(tip.content(findings: [fuel]) == nil)
        let own = try #require(validated(HomeCoachTipDraft(topic: "own", title: "Easy today", message: "Keep it relaxed.")))
        #expect(own.content(findings: []) == .own(title: "Easy today", message: "Keep it relaxed."))
    }

    // MARK: Refresh and cache

    @Test func refreshesOnANewDayOrANewSituation() throws {
        let tip = try #require(validated(HomeCoachTipDraft(topic: "own", title: "Easy today", message: "Keep it relaxed.")))
        let same = HomeCoachTip.fingerprint(facts: facts(), findings: [fuel, load], unit: .metric, calendar: calendar)
        #expect(!HomeCoachTip.needsRefresh(tip, fingerprint: same, now: now, calendar: calendar))
        #expect(HomeCoachTip.needsRefresh(tip, fingerprint: same, now: day(1), calendar: calendar))
        let changed = HomeCoachTip.fingerprint(facts: facts(), findings: [fuel], unit: .metric, calendar: calendar)
        #expect(changed != same)
        #expect(HomeCoachTip.needsRefresh(tip, fingerprint: changed, now: now, calendar: calendar))
        #expect(HomeCoachTip.needsRefresh(nil, fingerprint: same, now: now, calendar: calendar))
    }

    @Test func storeRoundTripsAndThrottlesFailures() throws {
        let defaults = try #require(UserDefaults(suiteName: "HomeCoachTipTests-\(UUID().uuidString)"))
        let tip = try #require(validated(HomeCoachTipDraft(topic: "own", title: "Easy today", message: "Keep it relaxed.")))
        HomeCoachTipStore.save(tip, in: defaults)
        #expect(HomeCoachTipStore.load(from: defaults) == tip)

        HomeCoachTipStore.recordAttempt(fingerprint: "a", at: now, in: defaults)
        #expect(!HomeCoachTipStore.mayAttempt(fingerprint: "a", now: now.addingTimeInterval(60), in: defaults))
        #expect(HomeCoachTipStore.mayAttempt(fingerprint: "b", now: now.addingTimeInterval(60), in: defaults))
        #expect(HomeCoachTipStore.mayAttempt(
            fingerprint: "a", now: now.addingTimeInterval(HomeLayout.retryInterval), in: defaults
        ))
        HomeCoachTipStore.clear(in: defaults)
        #expect(HomeCoachTipStore.load(from: defaults) == nil)
    }
}
