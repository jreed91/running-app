import Foundation
import Testing
@testable import StrideCore

struct RunnerOutfitTests {

    @Test func hotDayIsASingletAndVisor() {
        let outfit = RunnerOutfit(condition: .clear, temperatureCelsius: 28, sunUp: true)
        #expect(outfit.sleeves == .none)
        #expect(outfit.head == .visor)
        #expect(!outfit.tights)
        #expect(outfit.sunglasses)
    }

    @Test func mildIsATeeAndShorts() {
        let outfit = RunnerOutfit(condition: .cloudy, temperatureCelsius: 16, sunUp: true)
        let tee = RunnerOutfit(sleeves: .short, tights: false, head: .headband, gloves: false, sunglasses: false)
        #expect(outfit == tee)
    }

    @Test func coolIsLongSleevesAndShorts() {
        let outfit = RunnerOutfit(condition: .clear, temperatureCelsius: 8, sunUp: false)
        #expect(outfit.sleeves == .long)
        #expect(!outfit.tights)
        #expect(!outfit.sunglasses)
    }

    @Test func coldIsTightsBeanieAndGloves() {
        let outfit = RunnerOutfit(condition: .clear, temperatureCelsius: -3, sunUp: true)
        #expect(outfit.tights && outfit.gloves)
        #expect(outfit.head == .beanie)
    }

    @Test func rainIsAJacketAndCap() {
        let warm = RunnerOutfit(condition: .rain, temperatureCelsius: 15, sunUp: true)
        #expect(warm.sleeves == .long && warm.head == .cap && !warm.tights && !warm.sunglasses)
        let chilly = RunnerOutfit(condition: .rain, temperatureCelsius: 5, sunUp: true)
        #expect(chilly.tights)
        let hot = RunnerOutfit(condition: .rain, temperatureCelsius: 26, sunUp: true)
        #expect(hot.sleeves == .none && hot.head == .cap)
    }

    @Test func snowIsTheWinterKit() {
        let outfit = RunnerOutfit(condition: .snow, temperatureCelsius: 1, sunUp: true)
        #expect(outfit == RunnerOutfit(sleeves: .long, tights: true, head: .beanie, gloves: true, sunglasses: false))
    }

    @Test func noReadingIsTheMildKit() {
        let outfit = HomeSky(phase: .day, condition: .clear, arc: 0.5).outfit
        #expect(outfit.sleeves == .short && outfit.head == .headband && outfit.sunglasses)
    }

    @Test func skyCarriesTheTemperature() {
        let sky = HomeSky(phase: .night, condition: .clear, arc: 0.5, temperatureCelsius: -5)
        #expect(sky.outfit.head == .beanie && !sky.outfit.sunglasses)
    }

    @Test func christmasIsASantaHatOnEveAndDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Chicago"))
        func day(_ month: Int, _ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 23)))
        }
        #expect(!HomeSky.isChristmas(try day(12, 23), calendar: calendar))
        #expect(HomeSky.isChristmas(try day(12, 24), calendar: calendar))
        #expect(HomeSky.isChristmas(try day(12, 25), calendar: calendar))
        #expect(!HomeSky.isChristmas(try day(12, 26), calendar: calendar))
        var sky = HomeSky(phase: .day, condition: .rain, arc: 0.5, temperatureCelsius: 2)
        #expect(sky.outfit.head == .cap)
        sky.christmas = true
        #expect(sky.outfit.head == .santa)
        // Only the hat changes: rain still means long sleeves and tights.
        #expect(sky.outfit.sleeves == .long && sky.outfit.tights)
    }
}
