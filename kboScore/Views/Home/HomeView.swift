import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var postseason = HomePostseasonModel()
    @State private var seasonOpening = SeasonOpeningModel()
    @State private var isVisible = false

    private var liveRefreshTaskID: String? {
        guard isVisible, scenePhase == .active, appModel.selectedTab == .home else { return nil }
        return appModel.settings.favoriteTeamID
    }

    private var postseasonBracket: PostseasonBracket? {
        postseason.bracket(standings: appModel.standingsSnapshots, liveGames: appModel.games)
    }

    private var showsSeasonRecord: Bool {
        let bracket = postseason.season.map {
            PostseasonBracket.make(season: $0, schedules: postseason.schedules,
                                  standings: appModel.standingsSnapshots, liveGames: appModel.games)
        }
        return HomeSeasonRecordVisibility.isOffseason(at: Date(), postseason: bracket)
    }

    private var openingCountdown: SeasonOpeningCountdown? {
        postseasonBracket == nil ? seasonOpening.countdown : nil
    }

    private var openingGame: SeasonOpeningGame? {
        guard let openingCountdown, openingCountdown.daysRemaining > 0 || appModel.todayGames.isEmpty else { return nil }
        return .featured(in: seasonOpening.games, favoriteTeamID: appModel.settings.favoriteTeamID)
    }

    var body: some View {
        NavigationStack {
            DashboardScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    AppScreenHeader(title: "볼카운트", subtitle: "오늘도, \(appModel.favoriteTeam?.identity.displayName ?? "야구")와 함께")
                    favoriteTeamMenu
                    if let message = appModel.statusMessage(for: .home) {
                        DataStatusBannerView(message: message)
                    }
                    if let bracket = postseasonBracket {
                        HomePostseasonBracketView(bracket: bracket, favoriteTeamID: appModel.settings.favoriteTeamID)
                    } else if let countdown = openingCountdown {
                        HomeSeasonOpeningCard(countdown: countdown)
                    }
                    if let message = postseason.errorMessage { DataStatusBannerView(message: message) }
                    DashboardColumns {
                        VStack(alignment: .leading, spacing: 18) {
                            if let openingGame {
                                AppSectionTitle(title: "시즌 첫 경기")
                                HomeSeasonOpeningGameCard(game: openingGame, favoriteTeamID: appModel.settings.favoriteTeamID)
                            }
                            if appModel.isLoading && appModel.games.isEmpty && openingGame == nil {
                                ProgressView("경기를 불러오는 중")
                                    .frame(maxWidth: .infinity, minHeight: 200)
                            } else if let message = appModel.loadErrorMessage, appModel.games.isEmpty {
                                ContentUnavailableView {
                                    Label("경기를 불러오지 못했습니다", systemImage: "wifi.exclamationmark")
                                } description: { Text(message) } actions: {
                                    Button("다시 시도") { Task { await appModel.refreshHome() } }
                                }
                            } else {
                                gameSection
                            }
                        }
                    } secondary: {
                        VStack(alignment: .leading, spacing: 18) {
                            if let snapshot = appModel.standingsSnapshots.first(where: { $0.team.id == appModel.settings.favoriteTeamID }) {
                                seasonSummary(snapshot)
                            }
                            if let nextGame {
                                NavigationLink(value: nextGame) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "calendar").foregroundStyle(StadiumPalette.app.textSecondary)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("다음 경기 · \(nextGame.awayTeam.identity.shortLabel) vs \(nextGame.homeTeam.identity.shortLabel)")
                                                .font(.subheadline.weight(.semibold))
                                            Text("\(nextGame.scheduledStart.formatted(.dateTime.month().day().hour().minute())) · \(nextGame.venue)")
                                                .font(.caption).foregroundStyle(StadiumPalette.app.textSecondary)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(StadiumPalette.app.textSecondary)
                                    }
                                    .cardSurface(padding: 18, cornerRadius: 20)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 18)
            }
            .dashboardScreen()
            .refreshable {
                await appModel.refreshHome()
                await postseason.refresh(force: true)
                await seasonOpening.refresh(force: true)
            }
            .task { await appModel.loadStandingsIfNeeded() }
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .task(id: liveRefreshTaskID) {
                guard liveRefreshTaskID != nil else { return }
                while !Task.isCancelled {
                    await appModel.refreshHomeAutomatically()
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                }
            }
            .task(id: scenePhase == .active && appModel.selectedTab == .home) {
                guard scenePhase == .active, appModel.selectedTab == .home else { return }
                while !Task.isCancelled {
                    await postseason.refresh()
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
            .task(id: scenePhase == .active && appModel.selectedTab == .home) {
                guard scenePhase == .active, appModel.selectedTab == .home else { return }
                while !Task.isCancelled {
                    await seasonOpening.refresh()
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
            .navigationDestination(for: String.self) { GameDetailView(gameIdentity: $0) }
            .navigationDestination(for: GameDetail.self) { GameDetailView(game: $0) }
        }
    }

    private var favoriteTeamMenu: some View {
        Menu {
            ForEach(appModel.teams) { team in
                Button(team.identity.displayName) { appModel.settings.favoriteTeamID = team.id }
            }
        } label: {
            HStack(spacing: 10) {
                FavoriteTeamBadge(teamID: appModel.settings.favoriteTeamID)
                Text(appModel.favoriteTeam?.identity.displayName ?? "응원 팀 선택").font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Text("응원팀").font(.caption).foregroundStyle(StadiumPalette.app.textSecondary)
                Image(systemName: "chevron.down").font(.caption).foregroundStyle(StadiumPalette.app.textSecondary)
            }
            .padding(.trailing, 8)
            .cardSurface(padding: 6, cornerRadius: 30)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("favoriteTeamMenu")
    }

    @ViewBuilder private var gameSection: some View {
        switch homeContentState {
        case .noGames where openingGame != nil:
            EmptyView()
        case .noGames, .noFilteredGames:
            EmptyStateView(systemImage: "sportscourt", title: "표시할 경기가 없습니다", message: "오늘 등록된 경기가 없습니다.")
        case let .fallbackStandings(title, subtitle, snapshots):
            HomeFallbackStandingsSection(title: title, subtitle: subtitle, snapshots: snapshots)
        case let .games(games):
            AppSectionTitle(title: "오늘의 경기", detail: games.first?.scheduledStart.formatted(.dateTime.month().day().weekday()) ?? "")
            if let featured = games.first {
                NavigationLink(value: featured) {
                    HomeHeroGameCard(summary: featured.summary(isMyTeamGame: featured.involves(teamID: appModel.settings.favoriteTeamID)), palette: .app)
                }.buttonStyle(.plain)
            }
        }
    }

    private func seasonSummary(_ snapshot: TeamStandingsSnapshot) -> some View {
        VStack(spacing: 12) {
            Button { appModel.selectedTab = .standings } label: {
                HStack {
                    Text("\(snapshot.team.identity.shortLabel)의 시즌").font(.title3.weight(.semibold)).tracking(-0.5).foregroundStyle(StadiumPalette.app.textPrimary)
                    Spacer()
                    Text("전체 순위  ›").font(.subheadline.weight(.medium)).foregroundStyle(StadiumPalette.app.tint)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 16) {
                if showsSeasonRecord {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("시즌 총 성적 · 정규시즌 \(snapshot.gamesPlayed)경기")
                            .font(.caption).foregroundStyle(StadiumPalette.app.textSecondary)
                        Text(snapshot.recordText)
                            .font(.title.weight(.semibold)).tracking(-1).monospacedDigit()
                            .foregroundStyle(StadiumPalette.app.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    Divider()
                }
                let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout())
                layout {
                    AppMetric(value: "\(snapshot.rank)위", label: "리그 순위", highlighted: true)
                    if !dynamicTypeSize.isAccessibilitySize { Divider().frame(height: 44) }
                    AppMetric(value: snapshot.winPercentageText, label: "승률")
                    if !dynamicTypeSize.isAccessibilitySize { Divider().frame(height: 44) }
                    AppMetric(value: snapshot.currentStreakText, label: "최근 흐름")
                }
            }.cardSurface(padding: 20, cornerRadius: 20)
        }
    }

    private var nextGame: GameDetail? {
        HomeGameSelector.nextGame(in: appModel.games, favoriteTeamID: appModel.settings.favoriteTeamID, openingGame: openingGame)
    }

    // 개막일이 발표되기 전의 비시즌에도 숨기도록 시즌 종료 여부를 함께 봅니다.
    private var hidesWeeklyStandings: Bool { openingCountdown != nil || showsSeasonRecord }

    private var homeContentState: HomeContentState {
        HomeContentState.make(todayGames: appModel.todayGames, filteredGames: appModel.filteredHomeGames,
                              filteredGameDetails: appModel.filteredHomeGameDetails,
                              fallbackTitle: appModel.homeFallbackTitleText, fallbackSubtitle: appModel.homeFallbackSubtitleText,
                              fallbackSnapshots: hidesWeeklyStandings ? [] : appModel.homeFallbackStandingsSnapshots)
    }
}

private struct HomeHeroGameCard: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize = 100.0
    let summary: GameSummary
    let palette: StadiumPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    statusBadge
                    Text(HomeHeroGamePresentation.timeText(for: summary)).font(.caption.weight(.semibold))
                    Spacer(minLength: 0)
                    Text(summary.venue).font(.caption).foregroundStyle(palette.onHeroSecondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    statusBadge
                    Text("\(HomeHeroGamePresentation.timeText(for: summary)) · \(summary.venue)").font(.caption)
                }
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 16) {
                    teamSide(summary.awayTeam, score: summary.awayScore, role: "원정", pitcher: summary.awayStartingPitcherName)
                    teamSide(summary.homeTeam, score: summary.homeScore, role: "홈", pitcher: summary.homeStartingPitcherName)
                }
            } else {
                HStack(spacing: 12) {
                    teamSide(summary.awayTeam, score: summary.awayScore, role: "원정", pitcher: summary.awayStartingPitcherName)
                    Text(":").font(.largeTitle.weight(.medium)).foregroundStyle(palette.onHeroSecondary)
                    teamSide(summary.homeTeam, score: summary.homeScore, role: "홈", pitcher: summary.homeStartingPitcherName)
                }
            }
            if summary.status.isLiveLike {
                Rectangle().fill(palette.onHeroBorder).frame(height: 1)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(liveSituation).font(.caption)
                        Spacer(minLength: 8)
                        countIndicators
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(liveSituation).font(.caption)
                        countIndicators
                    }
                }
            }
            Text("경기 자세히 보기")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(palette.onHero, in: Capsule())
        }
        .foregroundStyle(palette.onHero)
        .spotlightCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeHeroGamePresentation.accessibilityLabel(for: summary))
        .accessibilityHint("경기 상세 정보를 엽니다")
    }

    private var statusBadge: some View {
        StatusBadge(status: summary.status, tintColor: summary.status.isLiveLike ? palette.signalFill : palette.onHero,
                    backgroundColor: summary.status.isLiveLike ? palette.onHero : .black.opacity(0.3))
    }

    private var liveSituation: String {
        [summary.outs.map { "\($0)사" }, HomeHeroGamePresentation.basesText(for: summary)].compactMap { $0 }.joined(separator: " · ")
    }

    private var countIndicators: some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            count("B", value: KBOCountDisplay.balls(summary.balls), total: 3)
            count("S", value: KBOCountDisplay.strikes(summary.strikes), total: 2)
            count("O", value: KBOCountDisplay.outs(summary.outs), total: 2)
        }
    }

    private func count(_ label: String, value: Int?, total: Int) -> some View {
        HStack(spacing: 3) {
            Text("\(label) \(value.map(String.init) ?? "–")").font(.caption.weight(.semibold)).foregroundStyle(palette.onHeroSecondary)
            ForEach(0..<total, id: \.self) { i in
                Circle().fill(i < (value ?? 0) ? palette.onHero : palette.onHeroBorder).frame(width: 7, height: 7)
            }
        }.accessibilityLabel("\(label) \(value.map(String.init) ?? "정보 없음")")
    }

    private func teamSide(_ team: Team, score: Int?, role: String, pitcher: String?) -> some View {
        let isFavorite = team.id == appModel.settings.favoriteTeamID
        return VStack(spacing: 10) {
            // 그라데이션 위에서는 강조색이 묻혀서 응원 팀을 흰 알약으로 구분합니다.
            Text(team.identity.shortLabel).font(.title3.weight(.semibold))
                .foregroundStyle(isFavorite ? .black : palette.onHero)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .background(isFavorite ? palette.onHero : .clear, in: Capsule())
            if summary.showsLiveOrFinalScore {
                Text(score.map(String.init) ?? "–")
                    .font(.system(size: scoreSize, weight: .semibold)).tracking(-2).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.vertical, -10)
                    .foregroundStyle(palette.onHero)
            } else {
                Text(HomeHeroGamePresentation.pitcherText(pitcher)).font(.subheadline).multilineTextAlignment(.center)
            }
            Text(role).font(.caption).foregroundStyle(palette.onHeroSecondary)
        }.frame(maxWidth: .infinity)
    }
}

// HomeFallbackStandingsSection 구조체는 HomeFallbackStandingsSection 타입의 역할과 값을 정의합니다.
private struct HomeFallbackStandingsSection: View {
    @Environment(AppModel.self) private var appModel
    let title: String
    let subtitle: String
    let snapshots: [TeamStandingsSnapshot]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(appModel.favoriteStadiumPalette?.tint ?? .primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(appModel.favoriteStadiumPalette?.textSecondary ?? .secondary)
            }

            DisclosureGroup {
                LazyVStack(spacing: 8) {
                    ForEach(snapshots) { snapshot in
                        HomeFallbackStandingsRow(snapshot: snapshot)
                    }
                }
                .padding(.top, 8)
            } label: {
                Text("전체 팀 기록 보기").font(.subheadline.weight(.semibold))
            }
            .cardSurface(padding: 16, cornerRadius: 18)
        }
    }
}

// HomeFallbackStandingsRow 구조체는 HomeFallbackStandingsRow 타입의 역할과 값을 정의합니다.
private struct HomeFallbackStandingsRow: View {
    @Environment(AppModel.self) private var appModel

    let snapshot: TeamStandingsSnapshot

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("\(snapshot.rank)")
                .font(.headline.weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(appModel.favoriteStadiumPalette?.tint ?? appModel.currentTheme.accent)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(snapshot.team.displayName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(StadiumPalette.app.textPrimary)
                        .lineLimit(1)
                    Text(snapshot.recordText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(appModel.favoriteStadiumPalette?.textSecondary ?? .secondary)
                }

                HStack(spacing: 10) {
                    metric(title: "승률", value: snapshot.winPercentageText)
                    metric(title: snapshot.recentResultsMetricTitle, value: snapshot.recentResultsText)
                }
            }

            Spacer(minLength: 8)
        }
        .cardSurface(
            padding: 12,
            cornerRadius: 18
        )
    }

    // metric 메서드는 이 타입의 주요 동작을 수행합니다.
    private func metric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(appModel.favoriteStadiumPalette?.textSecondary ?? .secondary)
            Text(value)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(appModel.favoriteStadiumPalette?.textPrimary ?? .primary)
                .lineLimit(1)
        }
    }
}

#Preview {
    HomeView()
        .environment(AppModel.previewModel())
}
