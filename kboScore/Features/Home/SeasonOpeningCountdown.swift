import Foundation
import Observation

nonisolated struct SeasonOpeningCountdown: Equatable, Sendable {
    let openingDate: Date
    let daysRemaining: Int

    var season: Int { PostseasonBracket.calendar.component(.year, from: openingDate) }
    var badgeText: String { daysRemaining == 0 ? "D-DAY" : "D-\(daysRemaining)" }

    init?(openingDate: Date, now: Date) {
        let calendar = PostseasonBracket.calendar
        guard let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: openingDate)
        ).day, days >= 0 else { return nil }
        self.openingDate = openingDate
        self.daysRemaining = days
    }

    /// 개막을 기다리는 시즌. 11월부터는 다음 해, 4월까지는 올해, 그 외에는 시즌 중이라 nil입니다.
    static func upcomingSeason(at now: Date) -> Int? {
        let components = PostseasonBracket.calendar.dateComponents([.year, .month], from: now)
        guard let year = components.year, let month = components.month else { return nil }
        if month >= 11 { return year + 1 }
        return month <= 4 ? year : nil
    }
}

nonisolated struct SeasonOpeningGame: Codable, Equatable, Sendable {
    let scheduledStart: Date
    let hasStartTime: Bool
    let awayName: String
    let homeName: String
    let venue: String

    /// 응원팀의 첫 경기. 응원팀이 없거나 일정에 없으면 공식 개막전 중 첫 경기입니다.
    static func featured(in games: [SeasonOpeningGame], favoriteTeamID: String?) -> SeasonOpeningGame? {
        let favorite = favoriteTeamID.flatMap { id in
            games.filter { teamID(for: $0.awayName) == id || teamID(for: $0.homeName) == id }
                .min { $0.scheduledStart < $1.scheduledStart }
        }
        return favorite ?? games.min { $0.scheduledStart < $1.scheduledStart }
    }

    /// 일정표의 "KIA", "삼성" 같은 이름을 "KIA 타이거즈" 형태의 구단명과 맞춥니다.
    static func teamID(for name: String) -> String? {
        TeamIdentity.catalog.values.first { $0.displayName.hasPrefix(name + " ") }?.id
    }

    /// 미래 경기는 게임센터 링크가 없어 KBOExternalResponseAdapter가 건너뛰므로 행을 직접 읽습니다.
    /// 날짜는 연도 없이 "03.20(토)"로 내려와 요청한 시즌의 연도를 붙입니다.
    static func parse(_ data: Data, season: Int) throws -> [SeasonOpeningGame] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["rows"] as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        let calendar = PostseasonBracket.calendar
        var day: DateComponents?
        return rows.compactMap { row in
            let cells = row["row"] as? [[String: Any]] ?? []
            func text(_ cell: [String: Any]?) -> String {
                (cell?["Text"] as? String ?? "")
                    .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            func cell(_ name: String) -> [String: Any]? { cells.first { $0["Class"] as? String == name } }
            if let dayCell = cell("day") {
                let parts = text(dayCell).prefix(5).split(separator: ".").compactMap { Int($0) }
                day = parts.count == 2 ? DateComponents(year: season, month: parts[0], day: parts[1]) : nil
            }
            let names = text(cell("play")).split(separator: " ").map(String.init)
            guard var components = day, let separator = names.firstIndex(of: "vs"),
                  let away = names.first, let home = names.last,
                  separator > 0, separator < names.count - 1 else { return nil }
            let time = text(cell("time")).split(separator: ":").compactMap { Int($0) }
            if time.count == 2 { components.hour = time[0]; components.minute = time[1] }
            guard let start = calendar.date(from: components) else { return nil }
            return SeasonOpeningGame(
                scheduledStart: start, hasStartTime: time.count == 2, awayName: away, homeName: home,
                venue: cells.count >= 2 ? text(cells[cells.count - 2]) : ""
            )
        }
    }
}

struct SeasonOpeningClient: Sendable {
    /// 정규시즌(srIdList=0) 공식 일정의 첫 달 경기. 일정 발표 전이면 비어 있습니다.
    nonisolated func fetchGames(season: Int) async throws -> [SeasonOpeningGame] {
        for month in ["03", "04"] {
            let data = try await KBOScheduleListRequest.fetch(seriesID: "0", season: season, month: month)
            let games = try SeasonOpeningGame.parse(data, season: season)
            if !games.isEmpty { return games }
        }
        return []
    }
}

@MainActor @Observable
final class SeasonOpeningModel {
    private(set) var countdown: SeasonOpeningCountdown?
    private(set) var games: [SeasonOpeningGame] = []
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fetchGames: @Sendable (Int) async throws -> [SeasonOpeningGame]
    private static let cacheKey = "home.seasonOpeningGames"

    init(
        defaults: UserDefaults = .standard,
        fetchGames: @escaping @Sendable (Int) async throws -> [SeasonOpeningGame] = {
            try await SeasonOpeningClient().fetchGames(season: $0)
        }
    ) {
        self.defaults = defaults
        self.fetchGames = fetchGames
    }

    func refresh(now: Date = Date(), force: Bool = false) async {
        guard let season = SeasonOpeningCountdown.upcomingSeason(at: now) else { update([], now: now); return }
        let stored = defaults.data(forKey: Self.cacheKey)
            .flatMap { try? JSONDecoder().decode([SeasonOpeningGame].self, from: $0) } ?? []
        let cached = stored.filter { PostseasonBracket.calendar.component(.year, from: $0.scheduledStart) == season }
        update(cached, now: now)
        if !cached.isEmpty, countdown == nil { return }

        // 확인된 개막일은 6시간마다, 미발표나 실패는 15분마다 다시 확인합니다.
        let interval: TimeInterval = cached.isEmpty ? 15 * 60 : 6 * 60 * 60
        guard force || (lastAttempt.map { now.timeIntervalSince($0) >= interval } ?? true) else { return }
        lastAttempt = now
        do {
            let fetched = try await fetchGames(season)
            guard !fetched.isEmpty else { return }
            defaults.set(try JSONEncoder().encode(fetched), forKey: Self.cacheKey)
            update(fetched, now: now)
        } catch is CancellationError {
            lastAttempt = nil
        } catch {
            // 보조 정보라 오류 배너 없이 저장된 개막 일정을 유지합니다.
            if Task.isCancelled { lastAttempt = nil }
        }
    }

    private func update(_ newGames: [SeasonOpeningGame], now: Date) {
        let value = newGames.map(\.scheduledStart).min().flatMap { SeasonOpeningCountdown(openingDate: $0, now: now) }
        if value != countdown { countdown = value }
        if newGames != games { games = newGames }
    }
}
