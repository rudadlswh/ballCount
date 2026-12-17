import Foundation

nonisolated enum HomeSeasonRecordVisibility {
    static func isOffseason(at now: Date, postseason: PostseasonBracket?) -> Bool {
        let calendar = PostseasonBracket.calendar
        let year = calendar.component(.year, from: now)
        if let postseason, postseason.season == year,
           postseason.series.contains(where: { $0.games.contains(where: { $0.status != .cancelled }) }) {
            guard postseason.champion != nil,
                  let lastFinal = postseason.series.last?.games
                    .filter({ $0.status == .final }).map(\.scheduledStart).max() else { return false }
            return calendar.startOfDay(for: now) > calendar.startOfDay(for: lastFinal)
        }
        // shortcut: 종료 정보가 없으면 11~2월 기준, 시즌 기간 API 제공 시 교체.
        let month = calendar.component(.month, from: now)
        return month >= 11 || month <= 2
    }
}
