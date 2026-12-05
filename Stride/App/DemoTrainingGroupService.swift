import Foundation

// MARK: - DemoTrainingGroupService

/// ``TrainingGroupSyncing`` for `--seed-demo-data` launches: one group of three friends
/// with this week's training, so the App Store and What's New screenshots can show
/// "Train with friends" with people in it. A UI-test build has no iCloud, so without this
/// the page only ever shows its empty state.
///
/// Like the rest of the demo data it is deterministic apart from today's date: the friends'
/// weeks are built around today's weekday, with workouts done on the days already past and
/// sessions still to come after it. Nothing is written anywhere; this runner's own week is
/// kept in memory when the publisher hands it over.
actor DemoTrainingGroupService: TrainingGroupSyncing {

    static var groupTitle: String {
        longNames ? "Saturday Long Run Crew of the Greater Riverside Running Club 🏃" : "Saturday long run crew"
    }
    private static var longNames: Bool { DemoDataSeed.seedsLongNames }
    private static let myMemberID = "demo-me"
    private static let myName = "Sam"

    private let group = TrainingGroup(
        zoneName: TrainingGroupNames.zonePrefix + "demo",
        ownerName: "demo-owner",
        title: DemoTrainingGroupService.groupTitle,
        isOwner: true,
        shareURL: URL(string: "https://www.icloud.com/share/demo")
    )
    private var myWeek: FriendWeek?
    private var sentCheers: [FriendCheer] = []

    func createGroup(title: String) async throws -> TrainingGroup { group }

    func groups() async throws -> [TrainingGroup] {
        let defaults = UserDefaults.standard
        if (defaults.string(forKey: TrainingGroup.displayNameKey) ?? "").isEmpty {
            defaults.set(Self.myName, forKey: TrainingGroup.displayNameKey)
        }
        return [group]
    }

    func publish(_ week: FriendWeek, to groups: [TrainingGroup]) async throws {
        var week = week
        if week.name == FriendWeek.tidiedName("") { week.name = Self.myName }
        myWeek = week
    }

    func contents(of group: TrainingGroup) async throws -> TrainingGroupContents {
        let now = Date()
        let calendar = Calendar.current
        var weeks = Self.friends(now: now, calendar: calendar)
        if let myWeek {
            weeks.append(FriendsBoard.MemberWeek(memberID: Self.myMemberID, week: myWeek))
        }
        return TrainingGroupContents(weeks: weeks, cheers: Self.cheersForMe(now: now) + sentCheers)
    }

    func send(_ cheer: FriendCheer, in group: TrainingGroup) async throws {
        sentCheers.append(cheer)
    }

    func myMemberID() async throws -> String { Self.myMemberID }

    func leave(_ group: TrainingGroup) async throws {}

    func accept(_ invite: TrainingGroupInvite) async throws -> TrainingGroup { group }

    // MARK: The friends

    private struct Session {
        /// Days after Monday.
        let day: Int
        let type: WorkoutType
        let km: Double
        /// Pace in seconds per km, for the time of a done run.
        let pace: Double
        /// Skipped even though its day has passed: nobody's week is perfect.
        var missed = false
    }

    private static func friends(now: Date, calendar baseCalendar: Calendar) -> [FriendsBoard.MemberWeek] {
        let maya: [Session] = [
            Session(day: 0, type: .easy, km: 8, pace: 330),
            Session(day: 1, type: .interval, km: 10, pace: 290),
            Session(day: 3, type: .tempo, km: 11, pace: 285),
            Session(day: 4, type: .easy, km: 6, pace: 335),
            Session(day: 5, type: .longRun, km: 24, pace: 320),
        ]
        let leo: [Session] = [
            Session(day: 0, type: .easy, km: 5, pace: 360),
            Session(day: 2, type: .interval, km: 7, pace: 320),
            Session(day: 3, type: .easy, km: 5, pace: 365, missed: true),
            Session(day: 5, type: .longRun, km: 14, pace: 355),
        ]
        let priya: [Session] = [
            Session(day: 1, type: .easy, km: 6, pace: 345),
            Session(day: 2, type: .strength, km: 0, pace: 0),
            Session(day: 3, type: .tempo, km: 8, pace: 305),
            Session(day: 5, type: .longRun, km: 16, pace: 340),
            Session(day: 6, type: .easy, km: 5, pace: 350),
        ]
        let race = mondayFirst(baseCalendar)
            .date(byAdding: .day, value: 75, to: now)
            .flatMap { RaceInvite(name: "City Marathon", raceType: .marathon, raceDate: $0, calendar: baseCalendar) }

        // `--seed-long-names`: long, accented, CJK and emoji, as real runners type them.
        let names = longNames
            ? ["Maximiliana Featherstonehaugh-Wolfeschlegelstein", "李小龍", "Zoë 🏃‍♀️🔥"]
            : ["Maya", "Leo", "Priya"]
        return [
            member(1, names[0], maya, race: race, now: now, calendar: baseCalendar),
            member(2, names[1], leo, race: nil, now: now, calendar: baseCalendar),
            member(3, names[2], priya, race: nil, now: now, calendar: baseCalendar),
        ]
    }

    private static func mondayFirst(_ base: Calendar) -> Calendar {
        var calendar = base
        calendar.firstWeekday = 2
        return calendar
    }

    private static func member(
        _ number: Int,
        _ name: String,
        _ sessions: [Session],
        race: RaceInvite?,
        now: Date,
        calendar baseCalendar: Calendar
    ) -> FriendsBoard.MemberWeek {
        let calendar = mondayFirst(baseCalendar)
        let monday = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let today = calendar.dateComponents([.day], from: monday, to: calendar.startOfDay(for: now)).day ?? 0

        var planned: [FriendWeek.PlannedSession] = []
        var done: [FriendWeek.FinishedWorkout] = []
        for (index, session) in sessions.enumerated() {
            guard let date = calendar.date(byAdding: .hour, value: 24 * session.day + 12, to: monday) else { continue }
            planned.append(.init(date: date, type: session.type, targetMeters: session.km > 0 ? session.km * 1000 : nil))
            guard session.day <= today, !session.missed else { continue }
            let seconds = session.type == .strength ? 40 * 60 : session.km * session.pace
            done.append(.init(id: workoutID(number, index), date: date, type: session.type, meters: session.km * 1000, seconds: seconds))
        }
        let week = FriendWeek.make(name: name, planned: planned, done: done, race: race, now: now, calendar: baseCalendar)
        return FriendsBoard.MemberWeek(memberID: "demo-\(name.lowercased())", week: week)
    }

    /// A stable id per friend and session, so the screens are the same run to run.
    private static func workoutID(_ member: Int, _ index: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", member * 100 + index)) ?? UUID()
    }

    /// Two friends cheering this runner's latest workout, shown on their own card.
    private static func cheersForMe(now: Date) -> [FriendCheer] {
        let workout = FriendWeek.Done(id: UUID(uuidString: "00000000-0000-4000-8000-00000000c0de") ?? UUID(),
                                      kind: .long, meters: 18000, seconds: 5800)
        return [
            FriendCheer(workout: workout, to: myMemberID, from: "demo-maya", fromName: "Maya", at: now.addingTimeInterval(-3600)),
            FriendCheer(workout: workout, to: myMemberID, from: "demo-priya", fromName: "Priya", at: now.addingTimeInterval(-1800)),
        ]
    }
}
