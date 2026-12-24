import SwiftUI
import Testing
import UIKit
@testable import kboScore

@MainActor
struct TeamColorsTests {
    @Test func everyTeamHasColors() {
        #expect(Set(TeamColors.byTeamID.keys) == Set(TeamIdentity.catalog.keys))
    }

    // 작은 글자에도 쓰이므로 WCAG AA 기준 4.5:1을 모든 구단과 두 표시 모드에서 지킵니다.
    @Test(arguments: TeamColors.byTeamID.keys.sorted(), [UIUserInterfaceStyle.light, .dark])
    func teamColorsStayReadable(teamID: String, style: UIUserInterfaceStyle) throws {
        let colors = try #require(TeamColors.resolve(teamID))
        #expect(contrast(.white, colors.fill, style) >= 4.5)
        #expect(contrast(colors.accent, StadiumPalette.app.elevatedCard, style) >= 4.5)
        #expect(contrast(colors.accent, StadiumPalette.app.recessedSurface, style) >= 4.5)
    }

    private func contrast(_ first: Color, _ second: Color, _ style: UIUserInterfaceStyle) -> Double {
        let values = [luminance(first, style), luminance(second, style)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    private func luminance(_ color: Color, _ style: UIUserInterfaceStyle) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            .getRed(&red, green: &green, blue: &blue, alpha: nil)
        let linear = [red, green, blue].map { $0 <= 0.04045 ? Double($0) / 12.92 : pow((Double($0) + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
