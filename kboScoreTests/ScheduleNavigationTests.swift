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
