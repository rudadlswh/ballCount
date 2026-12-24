import SwiftUI

struct HomeSeasonOpeningCard: View {
    let countdown: SeasonOpeningCountdown
    let favoriteTeamID: String?
    @ScaledMetric(relativeTo: .largeTitle) private var countdownSize = 92.0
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
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).foregroundStyle(palette.onHero)
            Text(countdown.badgeText)
                .font(.system(size: countdownSize, weight: .semibold)).tracking(-2).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.4)
                .foregroundStyle(palette.onHero)
            Text(dateText).font(.subheadline.weight(.medium)).foregroundStyle(palette.onHeroSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .heroCard(team: TeamColors.resolve(favoriteTeamID))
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
                Text("VS").font(.subheadline.weight(.medium)).foregroundStyle(palette.textSecondary)
                side(game.homeName, role: "홈")
            }
            Text(scheduleText).font(.subheadline).foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .cardSurface(padding: 20, cornerRadius: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("시즌 첫 경기, 원정 \(game.awayName) 대 홈 \(game.homeName), \(scheduleText)")
        .accessibilityIdentifier("homeSeasonOpeningGame")
    }

    private func side(_ name: String, role: String) -> some View {
        let teamID = SeasonOpeningGame.teamID(for: name)
        let isFavorite = favoriteTeamID != nil && teamID == favoriteTeamID
        return VStack(spacing: 6) {
            TeamNamePill(name: name, teamID: teamID)
            Text(isFavorite ? "\(role) · 응원팀" : role).font(.caption).foregroundStyle(palette.textSecondary)
        }.frame(maxWidth: .infinity)
    }
}
