import Foundation
import Testing
@testable import StrideCore

/// Named layouts the runner keeps in Edit Home (`SavedHomeLayouts`, `SavedHomeLayoutsStore`).
struct SavedHomeLayoutsTests {

    private let weekday = CustomHomeLayout(cards: [.nextUp, .weekSummary])
    private let weekend = CustomHomeLayout(cards: [.weather, .lastRun])

    @Test func savesUnderATrimmedName() throws {
        var saved = SavedHomeLayouts()
        let entry1 = saved.save(weekday, as: "  Weekday \n")
        let entry = try #require(entry1)
        #expect(entry.name == "Weekday")
        #expect(saved.all.count == 1)
        let result6 = saved.save(weekend, as: "   ")
        #expect(result6 == nil)
        #expect(!saved.canSave(as: ""))
    }

    @Test func sameNameReplacesInPlace() throws {
        var saved = SavedHomeLayouts()
        let entry2 = saved.save(weekday, as: "Weekday")
        let first = try #require(entry2)
        saved.save(weekend, as: "Weekend")
        let entry3 = saved.save(weekend, as: "weekday")
        let again = try #require(entry3)
        #expect(again.id == first.id)
        #expect(saved.all.count == 2)
        #expect(saved.all[0].layout == weekend)
        #expect(saved.all[0].name == "weekday")
    }

    @Test func stopsAtTheLimitButStillReplaces() {
        var saved = SavedHomeLayouts()
        for index in 0..<SavedHomeLayouts.limit {
            saved.save(weekday, as: "Layout \(index)")
        }
        #expect(!saved.canSave(as: "One more"))
        let result7 = saved.save(weekend, as: "One more")
        #expect(result7 == nil)
        #expect(saved.canSave(as: "Layout 2"))
        let result8 = saved.save(weekend, as: "Layout 2")
        #expect(result8 != nil)
        #expect(saved.all.count == SavedHomeLayouts.limit)
    }

    @Test func longNamesAreCut() {
        let long = String(repeating: "a", count: 40)
        #expect(SavedHomeLayouts.cleaned(long)?.count == SavedHomeLayouts.nameLimit)
    }

    @Test func renameRefusesATakenOrEmptyName() throws {
        var saved = SavedHomeLayouts()
        let entry4 = saved.save(weekday, as: "Weekday")
        let first = try #require(entry4)
        saved.save(weekend, as: "Weekend")
        let result9 = saved.rename(first.id, to: "WEEKEND")
        #expect(!result9)
        let result10 = saved.rename(first.id, to: " ")
        #expect(!result10)
        let result11 = saved.rename(first.id, to: "Workdays")
        #expect(result11)
        #expect(saved.all[0].name == "Workdays")
        // Its own name in another case is fine.
        let result12 = saved.rename(first.id, to: "workdays")
        #expect(result12)
    }

    @Test func updateDeleteAndMatch() throws {
        var saved = SavedHomeLayouts()
        let entry5 = saved.save(weekday, as: "Weekday")
        let first = try #require(entry5)
        #expect(saved.matching(weekday)?.id == first.id)
        saved.update(first.id, to: weekend)
        #expect(saved.matching(weekday) == nil)
        #expect(saved.matching(weekend)?.id == first.id)
        saved.delete(first.id)
        #expect(saved.all.isEmpty)
    }

    @Test func storeRoundTrips() {
        let name = "SavedHomeLayoutsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        #expect(SavedHomeLayoutsStore.load(from: defaults).all.isEmpty)
        var saved = SavedHomeLayouts()
        saved.save(weekday, as: "Weekday")
        SavedHomeLayoutsStore.save(saved, in: defaults)
        #expect(SavedHomeLayoutsStore.load(from: defaults) == saved)
    }
}
