import Foundation

nonisolated struct PlayerRecordPeriod: Equatable {
    struct Stat: Identifiable, Equatable {
        let id: String
        let label: String
        let value: String
    }

    let title: String
    let stats: [Stat]

    static func parse(_ html: String) throws -> [Self] {
        // Both active and retired profiles publish the regular-season totals in this table.
        guard let table = matches(#"<table\b[^>]*\bsummary="[^"]*통산기록[^"]*"[^>]*>(.*?)</table>"#, in: html).first,
              let head = elements("thead", in: table).first,
              let body = elements("tbody", in: table).first else { throw URLError(.cannotParseResponse) }
        let headers = elements("th", in: head).map(cleanText)
        guard headers.starts(with: ["연도", "팀명"]) else { throw URLError(.cannotParseResponse) }

        let isPitcher = headers.contains("ERA")
        let labels = isPitcher
            ? [("ERA", "평균자책점"), ("G", "경기"), ("IP", "투구 이닝"), ("W", "승"), ("L", "패"),
               ("SV", "세이브"), ("HLD", "홀드"), ("SO", "탈삼진"), ("BB", "볼넷"), ("H", "피안타"),
               ("HR", "피홈런"), ("R", "실점"), ("ER", "자책점")]
            : [("AVG", "타율"), ("G", "경기"), ("H", "안타"), ("HR", "홈런"), ("RBI", "타점"),
               ("R", "득점"), ("SB", "도루"), ("OBP", "출루율"), ("SLG", "장타율"), ("PA", "타석"),
               ("AB", "타수"), ("2B", "2루타"), ("3B", "3루타"), ("BB", "볼넷"), ("SO", "삼진")]
        guard isPitcher || headers.contains("AVG") else { throw URLError(.cannotParseResponse) }
        let columns = labels.compactMap { key, label in headers.firstIndex(of: key).map { (key, label, $0) } }

        func period(_ title: String, cells: [String]) throws -> Self {
            guard cells.count == headers.count else { throw URLError(.cannotParseResponse) }
            return Self(title: title, stats: columns.map { key, label, index in
                Stat(id: key, label: label, value: cells[index].isEmpty ? "—" : cells[index])
            })
        }

        var periods: [Self] = []
        for row in elements("tr", in: body).reversed() {
            let cells = elements("td", in: row).map(cleanText)
            guard let year = cells.first, Int(year) != nil else { continue }
            guard cells.count >= 2 else { throw URLError(.cannotParseResponse) }
            periods.append(try period("\(year) · \(cells[1])", cells: cells))
        }
        if !periods.isEmpty, let foot = elements("tfoot", in: table).first {
            let cells = elements("th", in: foot).map(cleanText)
            if cells.first == "통산" {
                // The label spans the year and team columns.
                periods.append(try period("통산", cells: [""] + cells))
            }
        }
        return periods
    }

    private static func elements(_ tag: String, in html: String) -> [String] {
        matches("<\(tag)\\b[^>]*>(.*?)</\(tag)>", in: html)
    }

    private static func matches(_ pattern: String, in html: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let source = html as NSString
        return expression.matches(in: html, range: NSRange(location: 0, length: source.length)).map {
            source.substring(with: $0.range(at: 1))
        }
    }

    private static func cleanText(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
