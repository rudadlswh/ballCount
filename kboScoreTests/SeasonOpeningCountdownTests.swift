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

    @Test func hidesNextGameWhenNearestGameIsOpeningGame() {
        let opening = game("한화", "LG", "2027-03-20T14:00:00+09:00", "잠실")
        let exhibition = upcomingGame("2027-03-14T13:00:00+09:00")
        let openingDay = upcomingGame("2027-03-20T14:00:00+09:00")
        let dayAfter = upcomingGame("2027-03-21T14:00:00+09:00")
        func next(_ games: [GameDetail], opening: SeasonOpeningGame?) -> GameDetail? {
            HomeGameSelector.nextGame(in: games, favoriteTeamID: "lg", openingGame: opening)
        }
        #expect(next([dayAfter, openingDay], opening: opening) == nil)
        #expect(next([dayAfter, openingDay, exhibition], opening: opening)?.id == exhibition.id)
        #expect(next([dayAfter, openingDay], opening: nil)?.id == openingDay.id)
        #expect(next([], opening: opening) == nil)
        // 한국 시간으로는 개막 전날 밤이라 UTC 날짜와 관계없이 다른 날입니다.
        let previousNight = upcomingGame("2027-03-19T23:30:00+09:00")
        #expect(next([openingDay, previousNight], opening: opening)?.id == previousNight.id)
    }

    private func upcomingGame(_ start: String) -> GameDetail {
        GameDetail(
            id: UUID(), scheduledStart: date(start), venue: "잠실",
            awayTeam: Team(id: "hanwha", name: "한화", shortName: "한화", englishName: "Hanwha", markText: "H"),
            homeTeam: Team(id: "lg", name: "LG", shortName: "LG", englishName: "LG", markText: "L"),
            awayScore: nil, homeScore: nil, status: .upcoming,
            seasonClassification: .regularSeason,
            inningText: "", bases: nil, balls: nil, strikes: nil, outs: nil,
            highlightText: nil, events: [], note: nil,
            providerGameID: nil,
            awayStartingPitcherName: nil, homeStartingPitcherName: nil
        )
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
