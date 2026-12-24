import Foundation
import Testing
@testable import kboScore

@MainActor
struct ScheduleNavigationTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    @Test func navigationStopsAfterSeptemberUntilLaterScheduleIsPublished() async {
        let august = month(2027, 8)
        let september = month(2027, 9)
        let october = month(2027, 10)
        let currentDate = month(2026, 12)

        let augustPresentation = await presentation(for: august, currentDate: currentDate)
        #expect(augustPresentation.nextAvailableMonth == september)

        let septemberPresentation = await presentation(for: september, currentDate: currentDate)
        #expect(septemberPresentation.previousAvailableMonth == august)
        #expect(septemberPresentation.nextAvailableMonth == nil)

        let updatedPresentation = await presentation(
            for: september, currentDate: currentDate, latestPublishedMonth: october
        )
        #expect(updatedPresentation.nextAvailableMonth == october)
    }

    @Test func viewModelRejectsMonthAndDateBeyondNavigationLimit() {
        let viewModel = ScheduleViewModel()
        let allowedMonth = ScheduleNavigationLimit.latestAllowedMonth(
            currentDate: Date(), latestPublishedMonth: nil, calendar: calendar
        )
        let followingMonth = calendar.date(byAdding: .month, value: 1, to: allowedMonth)!
        viewModel.displayedMonth = allowedMonth
        viewModel.selectedDate = allowedMonth

        viewModel.changeDisplayedMonth(to: followingMonth, favoriteTeamID: nil, attendedGameKeys: [])
        viewModel.selectDate(followingMonth, favoriteTeamID: nil, attendedGameKeys: [])

        #expect(viewModel.displayedMonth == allowedMonth)
        #expect(viewModel.selectedDate == allowedMonth)
        #expect(!viewModel.canSelectDate(followingMonth))
    }

    @Test(arguments: [false, true])
    func showsLastMonthBeforeNextMonthCheckFinishes(isRefresh: Bool) async throws {
        let gate = NextMonthGate()
        let lastMonth = ScheduleNavigationLimit.latestAllowedMonth(
            currentDate: Date(), latestPublishedMonth: nil, calendar: calendar
        )
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: lastMonth)!
        let nextKey = KBOMonthScheduleKey(date: nextMonth, calendar: calendar)
        let current = game(on: lastMonth)
        let next = game(on: nextMonth)
        let appModel = makeAppModel { key in
            guard key == nextKey else { return [current] }
            await gate.wait()
            return [next]
        }
        let viewModel = ScheduleViewModel()
        viewModel.displayedMonth = lastMonth
        viewModel.selectedDate = lastMonth

        // 다음 달 요청이 막혀 있어도 호출이 끝나야 합니다. 기다리는 구현이면 여기서 시간 제한에 걸립니다.
        let finished = FinishedFlag()
        let load = Task {
            if isRefresh {
                await viewModel.refreshDisplayedMonth(appModel: appModel)
            } else {
                await viewModel.loadDisplayedMonth(appModel: appModel)
            }
            finished.value = true
        }
        let finishedBeforeRelease = await eventually { finished.value }
        let requested = await eventually { await gate.started }
        #expect(finishedBeforeRelease)
        #expect(requested)
        #expect(!viewModel.isLoadingDisplayedMonth)
        #expect(viewModel.selectedDateGames.map(\.id) == [current.id])
        #expect(viewModel.nextAvailableMonth == nil)

        await gate.release()
        await load.value
        let unlocked = await eventually { viewModel.nextAvailableMonth == nextMonth }
        #expect(unlocked)
        #expect(viewModel.selectedDate == lastMonth)
    }

    @Test func lateNextMonthCheckKeepsCurrentMonthSelectionAndLoading() async throws {
        let nextGate = NextMonthGate()
        let previousGate = NextMonthGate()
        let lastMonth = ScheduleNavigationLimit.latestAllowedMonth(
            currentDate: Date(), latestPublishedMonth: nil, calendar: calendar
        )
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: lastMonth)!
        let previousMonth = calendar.date(byAdding: .month, value: -1, to: lastMonth)!
        let nextKey = KBOMonthScheduleKey(date: nextMonth, calendar: calendar)
        let previousKey = KBOMonthScheduleKey(date: previousMonth, calendar: calendar)
        let current = game(on: lastMonth)
        let next = game(on: nextMonth)
        let appModel = makeAppModel { key in
            if key == nextKey {
                await nextGate.wait()
                return [next]
            }
            if key == previousKey {
                await previousGate.wait()
                return []
            }
            return [current]
        }
        let viewModel = ScheduleViewModel()
        viewModel.displayedMonth = lastMonth
        viewModel.selectedDate = lastMonth
        let firstLoad = Task { await viewModel.loadDisplayedMonth(appModel: appModel) }
        let requested = await eventually { await nextGate.started }
        #expect(requested)

        viewModel.changeDisplayedMonth(to: previousMonth, favoriteTeamID: nil, attendedGameKeys: [])
        let selectedDate = viewModel.selectedDate
        let secondLoad = Task { await viewModel.loadDisplayedMonth(appModel: appModel) }
        let previousRequested = await eventually { await previousGate.started }
        #expect(previousRequested)

        await nextGate.release()
        await firstLoad.value
        let applied = await eventually { viewModel.canSelectDate(nextMonth) }
        #expect(applied)
        #expect(viewModel.isLoadingDisplayedMonth)
        #expect(viewModel.displayedMonth == previousMonth)
        #expect(viewModel.selectedDate == selectedDate)

        await previousGate.release()
        await secondLoad.value
        #expect(!viewModel.isLoadingDisplayedMonth)
        #expect(viewModel.nextAvailableMonth == lastMonth)
    }

    @Test func finishedPreviousMonthLoadDoesNotClearCurrentMonthLoading() async throws {
        let firstGate = NextMonthGate()
        let secondGate = NextMonthGate()
        let firstMonth = month(2026, 5)
        let secondMonth = month(2026, 6)
        let firstKey = KBOMonthScheduleKey(date: firstMonth, calendar: calendar)
        let appModel = makeAppModel { key in
            await (key == firstKey ? firstGate : secondGate).wait()
            return []
        }
        let viewModel = ScheduleViewModel()
        viewModel.displayedMonth = firstMonth
        viewModel.selectedDate = firstMonth
        let firstLoad = Task { await viewModel.loadDisplayedMonth(appModel: appModel) }
        let firstRequested = await eventually { await firstGate.started }
        viewModel.changeDisplayedMonth(to: secondMonth, favoriteTeamID: nil, attendedGameKeys: [])
        firstLoad.cancel()
        let secondLoad = Task { await viewModel.loadDisplayedMonth(appModel: appModel) }
        let secondRequested = await eventually { await secondGate.started }
        #expect(firstRequested && secondRequested)

        await firstGate.release()
        await firstLoad.value
        #expect(viewModel.isLoadingDisplayedMonth)

        await secondGate.release()
        await secondLoad.value
        #expect(!viewModel.isLoadingDisplayedMonth)
    }

    private func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    private func makeAppModel(
        fetchMonth: @escaping @Sendable (KBOMonthScheduleKey) async -> [GameDetail]
    ) -> AppModel {
        let bootstrap = KBOBootstrapData(
            teams: MockKBOData.makeBootstrap().teams, games: [], notifications: [], settings: .default
        )
        return AppModel(
            repository: MonthScheduleRepository(bootstrap: bootstrap, fetchMonth: fetchMonth),
            bootstrap: bootstrap,
            usePersistedSettings: false
        )
    }

    private func game(on date: Date) -> GameDetail {
        GameDetail(
            id: UUID(), scheduledStart: date.addingTimeInterval(14 * 3_600), venue: "잠실",
            awayTeam: Team(id: "doosan", name: "두산", shortName: "두산", englishName: "Doosan", markText: "D"),
            homeTeam: Team(id: "lg", name: "LG", shortName: "LG", englishName: "LG", markText: "L"),
            awayScore: nil, homeScore: nil, status: .upcoming,
            seasonClassification: .regularSeason,
            inningText: "", bases: nil, balls: nil, strikes: nil, outs: nil,
            highlightText: nil, events: [], note: nil,
            providerGameID: nil,
            awayStartingPitcherName: nil, homeStartingPitcherName: nil
        )
    }

    private func month(_ year: Int, _ month: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: 1))!
    }

    private func presentation(for date: Date, currentDate: Date, latestPublishedMonth: Date? = nil) async -> SchedulePresentation {
        await SchedulePresentation.build(
            displayedMonth: date,
            selectedDate: date,
            filter: .all,
            favoriteTeamID: nil,
            attendedGameKeys: [],
            cachedMonthEntries: [:],
            failedMonthKeys: [],
            currentDate: currentDate,
            latestPublishedMonth: latestPublishedMonth
        )
    }
}

@MainActor
private final class FinishedFlag {
    var value = false
}

private actor NextMonthGate {
    private(set) var started = false
    private var released = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        started = true
        guard !released else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        released = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

private struct MonthScheduleRepository: KBORepository {
    let bootstrap: KBOBootstrapData
    let fetchMonth: @Sendable (KBOMonthScheduleKey) async -> [GameDetail]

    nonisolated func fetchBootstrapData() async throws -> KBOBootstrapData { bootstrap }
    nonisolated func fetchGames() async throws -> [GameDetail] { [] }
    nonisolated func fetchNotifications() async throws -> [NotificationItem] { [] }
    nonisolated func fetchMonthlySchedule(for month: KBOMonthScheduleKey) async throws -> [GameDetail] {
        await fetchMonth(month)
    }
    nonisolated func fetchSchedule(for date: Date) async throws -> [GameDetail] { [] }
    nonisolated func fetchStandings() async throws -> [TeamStandingsSnapshot] { [] }
}
