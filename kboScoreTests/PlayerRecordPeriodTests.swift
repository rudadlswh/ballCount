import Foundation
import Testing
@testable import kboScore

struct PlayerRecordPeriodTests {
    @Test func mapsReorderedPitcherStatsAndMergedCareerLabel() throws {
        let html = """
        <table summary="통산기록"><thead><tr><th>연도</th><th>팀명</th>
        <th><a>SO</a></th><th>IP</th><th>ERA</th></tr></thead>
        <tfoot><tr><th colspan="2">통산</th><th>8</th><th>6 2/3</th><th>1.35</th></tr></tfoot>
        <tbody><tr><td>2025</td><td>KT</td><td>3</td><td>2</td><td>4.50</td></tr>
        <tr><td>2026</td><td>KT</td><td>5</td><td>4 2/3</td><td>0.00</td></tr></tbody></table>
        """
        let periods = try PlayerRecordPeriod.parse(html)
        #expect(periods.map(\.title) == ["2026 · KT", "2025 · KT", "통산"])
        #expect(periods.first?.stats.map(\.value) == ["0.00", "4 2/3", "5"])
        #expect(periods.last?.stats.map(\.label) == ["평균자책점", "투구 이닝", "탈삼진"])
        #expect(periods.last?.stats.map(\.value) == ["1.35", "6 2/3", "8"])
    }

    @Test func distinguishesNoAppearancesFromAnInvalidResponse() throws {
        let html = """
        <table summary="선수 통산기록"><thead><tr><th>연도</th><th>팀명</th><th>AVG</th></tr></thead>
        <tbody><tr><td colspan="3">기록 없음</td></tr></tbody></table>
        """
        #expect(try PlayerRecordPeriod.parse(html).isEmpty)
        #expect(throws: URLError.self) { try PlayerRecordPeriod.parse("<html>서버 오류</html>") }
    }
}
