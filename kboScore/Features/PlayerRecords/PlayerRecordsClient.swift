import Foundation

nonisolated struct RecordPlayer: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let team: String
    let position: String
    let retired: Bool
    let isPitcher: Bool

    var recordURL: URL {
        let role = isPitcher ? "Pitcher" : "Hitter"
        let path = retired ? "Retire/\(role).aspx" : "Player/\(role)Detail/Total.aspx"
        return URL(string: "https://www.koreabaseball.com/Record/\(path)?playerId=\(id)")!
    }
}

nonisolated enum PlayerRecordLeaders: String, CaseIterable {
    case hitters = "안타 순위"
    case pitchers = "탈삼진 순위"
}

nonisolated struct PlayerRecordsClient {
    private struct SearchResponse: Decodable {
        struct Entry: Decodable {
            let P_ID: Int
            let P_NM: String
            let T_NM: String?
            let POS_NO: String?
            let P_LINK: String

            func player(retired: Bool) -> RecordPlayer {
                RecordPlayer(id: P_ID, name: P_NM, team: T_NM ?? "", position: POS_NO ?? "",
                             retired: retired, isPitcher: P_LINK.contains("/Pitcher"))
            }
        }
        let code: String
        let now: [Entry]
        let retire: [Entry]
    }

    private struct RankingResponse: Decodable {
        struct Entry: Decodable {
            let P_ID: String
            let P_NM: String
            let T_NM: String
            let RANK_NO: String
        }
        let code: String
        let listKbo: [Entry]
    }

    struct Match: Identifiable {
        let player: RecordPlayer
        let rank: String?
        var id: Int { player.id }
    }

    func search(_ name: String) async throws -> [Match] {
        let base = "https://www.koreabaseball.com"
        let response: SearchResponse = try await post(base + "/ws/Controls.asmx/GetSearchPlayer",
            referer: base + "/Player/Search.aspx", parameters: [.init(name: "name", value: name)])
        guard response.code == "100" else { throw URLError(.badServerResponse) }
        let players = response.now.map { $0.player(retired: false) } + response.retire.map { $0.player(retired: true) }
        var seen = Set<Int>()
        return players.filter { seen.insert($0.id).inserted }.map { Match(player: $0, rank: nil) }
    }

    func leaders(_ category: PlayerRecordLeaders, season: Int) async throws -> [Match] {
        let isPitcher = category == .pitchers
        let section = isPitcher ? "pitcher" : "hitter"
        let base = "https://m.koreabaseball.com"
        let response: RankingResponse = try await post(base + "/ws/Kbo.asmx/GetPersonRecord",
            referer: base + "/Kbo/Record/PersonRecord_\(section).aspx", parameters: [
                .init(name: "sr_id", value: "0"), .init(name: "season_id", value: String(season)),
                .init(name: "sort_data", value: isPitcher ? "KK_CN" : "HIT_CN"),
                .init(name: "sort_order", value: "DESC"), .init(name: "section", value: section)
            ])
        guard response.code == "100" else { throw URLError(.badServerResponse) }
        return try response.listKbo.map { entry in
            guard let id = Int(entry.P_ID) else { throw URLError(.cannotParseResponse) }
            let player = RecordPlayer(id: id, name: entry.P_NM, team: entry.T_NM, position: isPitcher ? "투수" : "타자",
                                      retired: false, isPitcher: isPitcher)
            return Match(player: player, rank: entry.RANK_NO)
        }
    }

    func records(for player: RecordPlayer) async throws -> [PlayerRecordPeriod] {
        var request = URLRequest(url: player.recordURL, timeoutInterval: 15)
        // The mobile website redirects desktop record pages to its landing page for mobile user agents.
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        let data = try await fetch(request)
        guard let html = String(data: data, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
        return try PlayerRecordPeriod.parse(html)
    }

    private func post<Response: Decodable>(_ url: String, referer: String, parameters: [URLQueryItem]) async throws -> Response {
        var form = URLComponents()
        form.queryItems = parameters
        var request = URLRequest(url: URL(string: url)!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        return try JSONDecoder().decode(Response.self, from: await fetch(request))
    }

    private func fetch(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
