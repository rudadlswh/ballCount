import Foundation
import Testing
@testable import kboScore

@MainActor
struct SeasonOpeningCountdownTests {
    @Test func countsCalendarDaysInKorea() {
        let opening = date("2027-03-20T00:00:00+09:00")
        func text(_ now: String) -> String? { SeasonOpeningCountdown(openingDate: opening, now: date(now))?.badgeText }
        #expect(text("2026-12-24T12:45:00+09:00") == "D-86")
        #expect(text("2027-03-18T15:00:00Z") == "D-1")
        #expect(text("2027-03-19T14:59:59Z") == "D-1")
        #expect(text("2027-03-19T15:00:00Z") == "D-DAY")
        #expect(text("2027-03-20T23:59:59+09:00") == "D-DAY")
        #expect(text("2027-03-21T00:00:00+09:00") == nil)
    }

    @Test func choosesSeasonAwaitingOpening() {
        #expect(SeasonOpeningCountdown.upcomingSeason(at: date("2026-10-31T12:00:00+09:00")) == nil)
        #expect(SeasonOpeningCountdown.upcomingSeason(at: date("2026-11-01T00:00:00+09:00")) == 2027)
        #expect(SeasonOpeningCountdown.upcomingSeason(at: date("2027-03-01T12:00:00+09:00")) == 2027)
        #expect(SeasonOpeningCountdown.upcomingSeason(at: date("2027-05-01T12:00:00+09:00")) == nil)
    }

    @Test func parsesFutureGamesWithoutGameCenterLinks() throws {
        let games = try SeasonOpeningGame.parse(Data(Self.schedule.utf8), season: 2027)
        #expect(games.count == 3)
        #expect(games.first == game("한화", "LG", "2027-03-20T14:00:00+09:00", "잠실"))
        #expect(games[1].scheduledStart == date("2027-03-20T14:00:00+09:00"))
        #expect(games.last == game("키움", "KIA", "2027-03-23T18:30:00+09:00", "광주"))
        #expect(try SeasonOpeningGame.parse(Data(#"{"rows":[]}"#.utf8), season: 2028).isEmpty)
        #expect(throws: (any Error).self) { try SeasonOpeningGame.parse(Data("{}".utf8), season: 2027) }
    }

    @Test func featuresFavoriteTeamsFirstGame() throws {
        let games = try SeasonOpeningGame.parse(Data(Self.schedule.utf8), season: 2027)
        #expect(SeasonOpeningGame.featured(in: games, favoriteTeamID: "samsung")?.homeName == "삼성")
        #expect(SeasonOpeningGame.featured(in: games, favoriteTeamID: "kia")?.venue == "광주")
        #expect(SeasonOpeningGame.featured(in: games, favoriteTeamID: nil)?.homeName == "LG")
        #expect(SeasonOpeningGame.featured(in: [], favoriteTeamID: "lg") == nil)
    }

    @Test func matchesEveryOfficialTeamName() {
        let ids = ["두산", "한화", "KIA", "키움", "KT", "LG", "롯데", "NC", "삼성", "SSG"].compactMap(SeasonOpeningGame.teamID)
        #expect(Set(ids) == Set(TeamIdentity.catalog.keys))
    }

    @Test func hidesWhenUnpublishedAndKeepsCachedGamesOnFailure() async throws {
        let suite = "SeasonOpeningCountdownTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = date("2026-12-24T12:00:00+09:00")
        let opener = game("한화", "LG", "2027-03-20T14:00:00+09:00", "잠실")

        let unpublished = SeasonOpeningModel(defaults: defaults) { _ in [] }
        await unpublished.refresh(now: now)
        #expect(unpublished.countdown == nil)

        let published = SeasonOpeningModel(defaults: defaults) { $0 == 2027 ? [opener] : [] }
        await published.refresh(now: now)
        #expect(published.countdown?.daysRemaining == 86)
        #expect(published.games == [opener])

        let offline = SeasonOpeningModel(defaults: defaults) { _ in throw URLError(.notConnectedToInternet) }
        await offline.refresh(now: now)
        #expect(offline.countdown?.daysRemaining == 86)
        #expect(offline.games == [opener])
        await offline.refresh(now: date("2027-12-01T12:00:00+09:00"))
        #expect(offline.countdown == nil)
        #expect(offline.games.isEmpty)
    }

    private static let schedule = #"""
    {"rows":[
    {"row":[{"Text":"03.20(토)","Class":"day"},{"Text":"<b>14:00</b>","Class":"time"},{"Text":"<span>한화</span><em><span>vs</span></em><span>LG</span>","Class":"play"},{"Text":"","Class":"relay"},{"Text":"잠실","Class":null},{"Text":"-","Class":null}]},
    {"row":[{"Text":"<b>14:00</b>","Class":"time"},{"Text":"<span>NC</span><em><span>vs</span></em><span>삼성</span>","Class":"play"},{"Text":"","Class":"relay"},{"Text":"대구","Class":null},{"Text":"-","Class":null}]},
    {"row":[{"Text":"03.23(화)","Class":"day"},{"Text":"<b>18:30</b>","Class":"time"},{"Text":"<span>키움</span><em><span>vs</span></em><span>KIA</span>","Class":"play"},{"Text":"","Class":"relay"},{"Text":"광주","Class":null},{"Text":"-","Class":null}]}
    ]}
    """#

    private func game(_ away: String, _ home: String, _ start: String, _ venue: String) -> SeasonOpeningGame {
        SeasonOpeningGame(scheduledStart: date(start), hasStartTime: true, awayName: away, homeName: home, venue: venue)
    }

    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
}
