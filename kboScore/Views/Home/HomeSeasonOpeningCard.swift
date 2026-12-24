import SwiftUI

struct HomeSeasonOpeningCard: View {
    let countdown: SeasonOpeningCountdown
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let palette = StadiumPalette.app

    private var title: String {
        countdown.daysRemaining == 0 ? "오늘 정규시즌이 개막합니다" : "정규시즌 개막까지"
    }

    private var dateText: String {
        var style = Date.FormatStyle(locale: Locale(identifier: "ko_KR"), timeZone: PostseasonBracket.calendar.timeZone)
        style = style.year().month(.wide).day().weekday(.abbreviated)
        return countdown.openingDate.formatted(style)
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textPrimary)
                Text(dateText).font(.caption).foregroundStyle(palette.textSecondary)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(countdown.badgeText)
                .font(.title.weight(.bold)).monospacedDigit()
                .foregroundStyle(palette.tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(padding: 16, cornerRadius: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(countdown.daysRemaining == 0
            ? "\(title), \(dateText)"
            : "\(title) \(countdown.daysRemaining)일 남음, \(dateText)")
        .accessibilityIdentifier("homeSeasonOpeningCountdown")
    }
}

struct HomeSeasonOpeningGameCard: View {
    let game: SeasonOpeningGame
    let favoriteTeamID: String?
    private let palette = StadiumPalette.app

    private var scheduleText: String {
        var style = Date.FormatStyle(locale: Locale(identifier: "ko_KR"), timeZone: PostseasonBracket.calendar.timeZone)
        style = style.month(.wide).day().weekday(.abbreviated)
        let date = game.scheduledStart.formatted(game.hasStartTime ? style.hour().minute() : style)
        return game.venue.isEmpty ? date : "\(date) · \(game.venue)"
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                side(game.awayName, role: "원정")
                Text("vs").font(.subheadline).foregroundStyle(palette.textSecondary)
                side(game.homeName, role: "홈")
            }
            Text(scheduleText).font(.subheadline).foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .cardSurface(padding: 16, cornerRadius: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("시즌 첫 경기, 원정 \(game.awayName) 대 홈 \(game.homeName), \(scheduleText)")
        .accessibilityIdentifier("homeSeasonOpeningGame")
    }

    private func side(_ name: String, role: String) -> some View {
        let isFavorite = favoriteTeamID != nil && SeasonOpeningGame.teamID(for: name) == favoriteTeamID
        return VStack(spacing: 6) {
            Text(name).font(.title2.weight(.bold)).foregroundStyle(isFavorite ? palette.tint : palette.textPrimary)
            Text(role).font(.caption).foregroundStyle(palette.textSecondary)
        }.frame(maxWidth: .infinity)
    }
}
