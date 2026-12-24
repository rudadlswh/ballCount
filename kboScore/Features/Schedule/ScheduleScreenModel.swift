//
//  ScheduleScreenModel.swift
//  kboScore
//  기능 설명: 일정 화면의 월 이동, 필터, 경기 목록 상태를 관리합니다.
//  월별·일별 일정 상태를 일관되게 계산해 홈, 일정, 위젯이 같은 경기 선택 기준을 공유합니다.
//  우천 취소, 더블헤더, 시간 미정, 오래된 캐시가 섞일 수 있어 날짜 키와 동기화 순서를 엄격히 다룹니다.
//  TODO : 공식 일정 변경 감지와 보정 로직을 더 작은 단위로 검증합니다.
//
//  Created by Codex on 6/5/26.
//

import Combine
import Foundation

// ScheduleSelectedGamesContentState 열거형는 화면이나 도메인 흐름에서 사용하는 상태 값을 표현합니다.
enum ScheduleSelectedGamesContentState: Equatable, Sendable {
    case initialLoading
    case loadedEmpty
    case loaded
}

@MainActor
final class ScheduleViewModel: ObservableObject {
    @Published var displayedMonth = Date()
    @Published var selectedDate = Date()
    @Published var scheduleFilter: ScheduleFilter = .all
    private(set) var calendarDays: [MyTeamCalendarDay] = []
    private(set) var selectedDateGames: [GameDetail] = []
    private(set) var isDisplayedMonthAvailable = false
    private(set) var hasAvailableMonths = false
    private(set) var previousAvailableMonth: Date?
    private(set) var nextAvailableMonth: Date?
    private(set) var isLoadingDisplayedMonth = true
    private(set) var statusMessage: String?
    private(set) var monthGameCount = 0
#if DEBUG
    private(set) var debugSummary: String?
#endif

    private let refreshCoordinator = ScheduleRefreshCoordinator()
    private var pendingAutomaticSelectionMonthKey: KBOMonthScheduleKey?
    private var latestPublishedMonth: Date?
    private var navigationLimitTask: Task<Void, Never>?
    private var presentationGeneration = 0
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        return calendar
    }

    var displayedMonthKey: KBOMonthScheduleKey {
        monthKey(for: displayedMonth)
    }

    private var latestAllowedMonth: Date {
        ScheduleNavigationLimit.latestAllowedMonth(
            currentDate: Date(), latestPublishedMonth: latestPublishedMonth, calendar: calendar
        )
    }

    func canSelectDate(_ date: Date) -> Bool {
        startOfMonth(for: date) <= latestAllowedMonth
    }

    var selectedGamesContentState: ScheduleSelectedGamesContentState {
        if selectedDateGames.isEmpty == false {
            return .loaded
        }
        if isLoadingDisplayedMonth, monthGameCount == 0 {
            return .initialLoading
        }
        return .loadedEmpty
    }

    // loadDisplayedMonth 메서드는 필요한 데이터를 조회하고 로딩 상태를 갱신합니다.
    func loadDisplayedMonth(appModel: AppModel) async {
        await loadMonth(
            displayedMonth,
            forceRefresh: false,
            appModel: appModel
        )
        await normalizeDisplayedMonth(appModel: appModel)
    }

    // refreshDisplayedMonth 메서드는 최신 상태를 다시 가져오고 관련 화면 데이터를 동기화합니다.
    func refreshDisplayedMonth(appModel: AppModel) async {
        await loadMonth(
            displayedMonth,
            forceRefresh: true,
            appModel: appModel
        )
        await refreshCoordinator.refreshTodayLiveIfNeeded(
            selectedDate: selectedDate,
            displayedMonthKey: displayedMonthKey,
            appModel: appModel,
            callSite: "ScheduleViewModel.refreshDisplayedMonth"
        )
        await rebuildPresentation(
            favoriteTeamID: appModel.settings.favoriteTeamID,
            attendedGameKeys: appModel.attendedGameKeys
        )
        await refreshCoordinator.reconcileStalePastGamesIfNeeded(
            displayedMonthKey: displayedMonthKey,
            appModel: appModel,
            callSite: "ScheduleViewModel.refreshDisplayedMonth"
        )
        await rebuildPresentation(
            favoriteTeamID: appModel.settings.favoriteTeamID,
            attendedGameKeys: appModel.attendedGameKeys
        )
    }

    func refreshLiveScoresIfNeeded(appModel: AppModel) async {
        await refreshCoordinator.refreshTodayLiveIfNeeded(
            selectedDate: selectedDate,
            displayedMonthKey: displayedMonthKey,
            appModel: appModel,
            callSite: "ScheduleViewModel.refreshLiveScoresIfNeeded"
        )
        await rebuildPresentation(
            favoriteTeamID: appModel.settings.favoriteTeamID,
            attendedGameKeys: appModel.attendedGameKeys
        )
    }

    func shouldPollLiveScores(appModel: AppModel) -> Bool {
        let selectedDayKey = ScheduleDateKeyFormatter.dayKey(for: selectedDate)
        let todayKey = ScheduleDateKeyFormatter.dayKey(for: appModel.currentScheduleRefreshDate())
        return selectedDayKey == todayKey
    }

    // changeDisplayedMonth 메서드는 이 타입의 주요 동작을 수행합니다.
    func changeDisplayedMonth(
        to month: Date,
        favoriteTeamID: String?,
        attendedGameKeys: Set<String>
    ) {
        let previousKey = displayedMonthKey
        let requestedMonth = startOfMonth(for: month)
        let requestedKey = monthKey(for: requestedMonth)
        guard requestedKey != previousKey, canSelectDate(requestedMonth) else { return }

#if DEBUG
        print("ScheduleMonthChanged from=\(previousKey.yearMonthText) to=\(requestedKey.yearMonthText)")
#endif
        let hasCachedRequestedMonth = refreshCoordinator.hasCachedMonth(requestedKey)
        setLoadingDisplayedMonth(hasCachedRequestedMonth == false)
        displayedMonth = requestedMonth
        selectedDate = preferredSelectedDate(for: requestedKey)
        pendingAutomaticSelectionMonthKey = requestedKey
        Task {
            await rebuildPresentation(
                favoriteTeamID: favoriteTeamID,
                attendedGameKeys: attendedGameKeys
            )
        }
    }

    // selectDate 메서드는 입력 데이터를 판별하거나 정렬해 사용할 대상을 결정합니다.
    func selectDate(
        _ date: Date,
        favoriteTeamID: String?,
        attendedGameKeys: Set<String>
    ) {
        guard canSelectDate(date) else { return }
        let startedAt = Date()
        selectedDate = date
        pendingAutomaticSelectionMonthKey = nil
        Task {
            await rebuildPresentation(
                favoriteTeamID: favoriteTeamID,
                attendedGameKeys: attendedGameKeys
            )
            refreshCoordinator.logDateSelectionLocalOnly(
                date: date,
                selectedGame: selectedDateGames.first,
                callSite: "ScheduleViewModel.selectDate"
            )
            #if DEBUG
            print("[ScheduleRefreshCoordinator] callSite=ScheduleViewModel.selectDate reason=dateSelection durationMs=\(Int(Date().timeIntervalSince(startedAt) * 1_000))")
            #endif
        }
    }

    // rebuildPresentation 메서드는 이 타입의 주요 동작을 수행합니다.
    func rebuildPresentation(
        favoriteTeamID: String?,
        attendedGameKeys: Set<String>
    ) async {
        presentationGeneration += 1
        let generation = presentationGeneration
        let presentation = await SchedulePresentation.build(
            displayedMonth: displayedMonth,
            selectedDate: selectedDate,
            filter: scheduleFilter,
            favoriteTeamID: favoriteTeamID,
            attendedGameKeys: attendedGameKeys,
            cachedMonthEntries: refreshCoordinator.cachedMonthEntries,
            failedMonthKeys: refreshCoordinator.failedMonthKeys,
            currentDate: Date(),
            latestPublishedMonth: latestPublishedMonth
        )
        // 계산하는 동안 더 최신 상태로 다시 그리기 시작했으면 늦게 끝난 결과는 버립니다.
        guard generation == presentationGeneration else { return }
        apply(presentation)
    }

    // normalizeDisplayedMonth 메서드는 외부 값이나 원본 데이터를 앱에서 쓰는 형태로 변환합니다.
    private func normalizeDisplayedMonth(appModel: AppModel) async {
        if calendar.isDate(selectedDate, equalTo: displayedMonth, toGranularity: .month) == false {
            selectedDate = preferredSelectedDate(for: displayedMonthKey)
        }
        await rebuildPresentation(
            favoriteTeamID: appModel.settings.favoriteTeamID,
            attendedGameKeys: appModel.attendedGameKeys
        )
    }

    // loadMonth 메서드는 필요한 데이터를 조회하고 로딩 상태를 갱신합니다.
    private func loadMonth(
        _ month: Date,
        forceRefresh: Bool,
        appModel: AppModel
    ) async {
        let key = monthKey(for: month)
        // 저장된 일정(만료되었어도)이 있으면 네트워크를 기다리지 않고 먼저 그립니다.
        if await refreshCoordinator.primeMonthFromDiskCacheIfNeeded(
            key,
            appModel: appModel,
            callSite: "ScheduleViewModel.loadMonth"
        ) {
            applyPendingAutomaticSelectionIfNeeded(for: key)
            setLoadingDisplayedMonth(false, for: key)
            await rebuildPresentation(
                favoriteTeamID: appModel.settings.favoriteTeamID,
                attendedGameKeys: appModel.attendedGameKeys
            )
        }
        let hasCachedMonth = refreshCoordinator.hasCachedMonth(key)

        setLoadingDisplayedMonth(hasCachedMonth == false, for: key)
        if forceRefresh, hasCachedMonth {
            await rebuildPresentation(
                favoriteTeamID: appModel.settings.favoriteTeamID,
                attendedGameKeys: appModel.attendedGameKeys
            )
        }
        defer {
            setLoadingDisplayedMonth(false, for: key)
        }
        await refreshCoordinator.loadMonth(
            key,
            forceRefresh: forceRefresh,
            appModel: appModel,
            callSite: "ScheduleViewModel.loadMonth",
            reason: forceRefresh ? "refreshDisplayedMonth" : "loadDisplayedMonth"
        )

        applyKnownNavigationLimit(appModel: appModel)
        applyPendingAutomaticSelectionIfNeeded(for: key)
        await rebuildPresentation(
            favoriteTeamID: appModel.settings.favoriteTeamID,
            attendedGameKeys: appModel.attendedGameKeys
        )
        checkNextPublishedMonthIfNeeded(appModel: appModel)
    }

    private func applyKnownNavigationLimit(appModel: AppModel) {
        if let knownMonth = appModel.nearestScheduleMonth(to: .distantFuture, filter: .all) {
            latestPublishedMonth = max(latestPublishedMonth ?? knownMonth, knownMonth)
        }
    }

    // 이동 가능한 마지막 달이면 다음 달 공개 여부를 확인합니다. 일정 표시와 새로고침이 기다리지 않도록 별도 작업으로 실행합니다.
    private func checkNextPublishedMonthIfNeeded(appModel: AppModel) {
        guard !Task.isCancelled, navigationLimitTask == nil,
              startOfMonth(for: displayedMonth) == latestAllowedMonth else { return }
        navigationLimitTask = Task {
            await updateNavigationLimit(appModel: appModel)
            navigationLimitTask = nil
        }
    }

    private func updateNavigationLimit(appModel: AppModel) async {
        // Check the month beyond the published range so newly registered games unlock navigation.
        let nextMonth = shiftedMonth(from: latestAllowedMonth, by: 1)
        let key = monthKey(for: nextMonth)
        guard let games = try? await appModel.fetchScheduleTabMonth(
            for: key,
            bypassingCache: true,
            callSite: "ScheduleViewModel.updateNavigationLimit",
            reason: "nextPublishedMonth"
        ), games.contains(where: { monthKey(for: $0.scheduledStart) == key }) else { return }
        let updatedMonth = max(latestPublishedMonth ?? nextMonth, nextMonth)
        guard updatedMonth != latestPublishedMonth else { return }
        latestPublishedMonth = updatedMonth
        // 선택한 날짜와 로딩 상태는 건드리지 않고 현재 화면의 이동 범위만 다시 계산합니다.
        await rebuildPresentation(
            favoriteTeamID: appModel.settings.favoriteTeamID,
            attendedGameKeys: appModel.attendedGameKeys
        )
    }

    // apply 메서드는 전달된 값을 반영하고 내부 저장 상태를 갱신합니다.
    private func apply(_ presentation: SchedulePresentation) {
        objectWillChange.send()
        calendarDays = presentation.calendarDays
        selectedDateGames = presentation.selectedDateGames
        isDisplayedMonthAvailable = presentation.isDisplayedMonthAvailable
        hasAvailableMonths = presentation.hasAvailableMonths
        previousAvailableMonth = presentation.previousAvailableMonth
        nextAvailableMonth = presentation.nextAvailableMonth
        statusMessage = presentation.statusMessage
        monthGameCount = presentation.monthGameCount
#if DEBUG
        debugSummary = presentation.debugSummary
#endif
    }

    // setLoadingDisplayedMonth 메서드는 이 타입의 주요 동작을 수행합니다.
    private func setLoadingDisplayedMonth(_ isLoading: Bool) {
        guard isLoadingDisplayedMonth != isLoading else { return }
        objectWillChange.send()
        isLoadingDisplayedMonth = isLoading
    }

    // 다른 달로 이동한 뒤 이어진 이전 달 작업이 현재 달의 로딩 상태를 바꾸지 않게 합니다.
    private func setLoadingDisplayedMonth(_ isLoading: Bool, for key: KBOMonthScheduleKey) {
        guard displayedMonthKey == key else { return }
        setLoadingDisplayedMonth(isLoading)
    }

    // applyPendingAutomaticSelectionIfNeeded 메서드는 전달된 값을 반영하고 내부 저장 상태를 갱신합니다.
    private func applyPendingAutomaticSelectionIfNeeded(for key: KBOMonthScheduleKey) {
        guard pendingAutomaticSelectionMonthKey == key else { return }
        selectedDate = preferredSelectedDate(for: key)
        pendingAutomaticSelectionMonthKey = nil
    }

    // startOfMonth 메서드는 비동기 작업이나 시스템 연동 흐름을 제어합니다.
    private func startOfMonth(for date: Date) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
    }

    // shiftedMonth 메서드는 이 타입의 주요 동작을 수행합니다.
    private func shiftedMonth(from date: Date, by offset: Int) -> Date {
        calendar.date(byAdding: .month, value: offset, to: startOfMonth(for: date)) ?? date
    }

    // preferredSelectedDate 메서드는 이 타입의 주요 동작을 수행합니다.
    private func preferredSelectedDate(for key: KBOMonthScheduleKey) -> Date {
        let monthStart = monthStart(for: key)
        let today = Date()
        if monthKey(for: today) == key {
            return today
        }
        if let firstGameDate = refreshCoordinator.firstGameDate(in: key) {
            return calendar.startOfDay(for: firstGameDate)
        }
        return monthStart
    }

    // monthStart 메서드는 이 타입의 주요 동작을 수행합니다.
    private func monthStart(for key: KBOMonthScheduleKey) -> Date {
        calendar.date(from: DateComponents(year: key.year, month: key.month, day: 1)) ?? Date()
    }

    // monthKey 메서드는 이 타입의 주요 동작을 수행합니다.
    private func monthKey(for date: Date) -> KBOMonthScheduleKey {
        KBOMonthScheduleKey(date: date, calendar: calendar)
    }

    // adjacentMonth 메서드는 이 타입의 주요 동작을 수행합니다.
    func adjacentMonth(offset: Int) -> Date {
        shiftedMonth(from: displayedMonth, by: offset)
    }
}
