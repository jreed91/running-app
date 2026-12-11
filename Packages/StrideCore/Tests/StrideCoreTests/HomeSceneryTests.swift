import Testing
@testable import StrideCore

struct HomeSceneryTests {
    private func scenery(_ lat: Double, _ lon: Double, _ alt: Double? = nil) -> HomeScenery {
        HomeScenery(at: Coordinate(latitude: lat, longitude: lon, altitude: alt))
    }

    @Test func noRunIsHills() {
        #expect(HomeScenery(at: nil) == .hills)
    }

    @Test func iowaIsPrairie() {
        #expect(scenery(41.59, -93.62, 290) == .prairie) // Des Moines
        #expect(scenery(41.59, -93.62) == .prairie)
    }

    @Test func coloradoIsMountains() {
        #expect(scenery(39.74, -104.99, 1_609) == .mountains) // Denver
        #expect(scenery(40.01, -105.27, 1_655) == .mountains) // Boulder
    }

    @Test func southwestIsDesert() {
        #expect(scenery(33.45, -112.07, 331) == .desert) // Phoenix
    }

    @Test func seaLevelIsCoast() {
        #expect(scenery(25.76, -80.19, 2) == .coast) // Miami
        #expect(scenery(37.77, -122.42, 50) == .coast) // San Francisco
    }

    @Test func pacificNorthwestIsForest() {
        #expect(scenery(47.61, -122.33, 60) == .forest) // Seattle
        #expect(scenery(44.26, -72.58, 250) == .forest) // Montpelier
    }

    @Test func elsewhereIsHills() {
        #expect(scenery(36.16, -86.78, 160) == .hills) // Nashville
        #expect(scenery(51.51, -0.13, 30) == .hills) // London
    }

    @Test func choicePinsOrFollows() {
        let denver = Coordinate(latitude: 39.74, longitude: -104.99, altitude: 1_609)
        #expect(HomeSceneryChoice.automatic.scenery(at: denver) == .mountains)
        #expect(HomeSceneryChoice.coast.scenery(at: denver) == .coast)
        #expect(Set(HomeSceneryChoice.allCases.map(\.rawValue)).isSuperset(of: HomeScenery.allCases.map(\.rawValue)))
    }
}
