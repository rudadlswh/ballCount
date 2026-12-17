import SwiftUI

struct PlayerRecordsView: View {
    let season: Int
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category = PlayerRecordLeaders.hitters
    @State private var matches: [PlayerRecordsClient.Match] = []
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0

    private var query: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private struct RequestID: Equatable {
        let query: String
        let category: PlayerRecordLeaders
        let retry: Int
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    Section {
                        Picker("순위 항목", selection: $category) {
                            ForEach(PlayerRecordLeaders.allCases, id: \.self) { Text($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                    } header: { Text("\(String(season)) 정규시즌") }
                }
                if loading {
                    ProgressView("선수를 불러오는 중")
                } else if failed {
                    Section {
                        Text("선수 목록을 불러오지 못했습니다.")
                        Button("다시 시도") { retry += 1 }
                    }
                } else if matches.isEmpty {
                    Text(query.isEmpty ? "아직 이 시즌의 순위가 없습니다." : "‘\(query)’ 검색 결과가 없습니다.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(matches) { match in
                        NavigationLink {
                            PlayerRecordDetailView(player: match.player)
                        } label: {
                            HStack(spacing: 14) {
                                if let rank = match.rank {
                                    Text("\(rank)위").font(.subheadline.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(StadiumPalette.app.tint)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(match.player.name).font(.headline)
                                    Text([match.player.team, match.player.position, match.player.retired ? "역대 선수" : ""]
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .navigationTitle("선수 기록")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $name, placement: .navigationBarDrawer(displayMode: .always), prompt: "선수 이름 검색")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
            .task(id: RequestID(query: query, category: category, retry: retry)) {
                await load(query: query, category: category)
            }
        }
        .tint(StadiumPalette.app.tint)
    }

    private func load(query: String, category: PlayerRecordLeaders) async {
        loading = true
        failed = false
        do {
            let client = PlayerRecordsClient()
            let result: [PlayerRecordsClient.Match]
            if query.isEmpty {
                result = try await client.leaders(category, season: season)
            } else {
                try await Task.sleep(for: .milliseconds(300))
                result = try await client.search(query)
            }
            try Task.checkCancellation()
            matches = result
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
        }
        loading = false
    }
}

private struct PlayerRecordDetailView: View {
    let player: RecordPlayer
    @State private var periods: [PlayerRecordPeriod] = []
    @State private var selection = 0
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        List {
            Section {
                LabeledContent("소속팀", value: player.team.isEmpty ? "—" : player.team)
                LabeledContent("포지션", value: player.position.isEmpty ? "—" : player.position)
            }
            Section("정규시즌 기록") {
                if loading {
                    ProgressView("기록을 불러오는 중")
                } else if failed {
                    Text("선수 기록을 불러오지 못했습니다.")
                    Button("다시 시도") { retry += 1 }
                } else if periods.isEmpty {
                    Text("등록된 정규시즌 기록이 없습니다.").foregroundStyle(.secondary)
                } else {
                    Picker("시즌", selection: $selection) {
                        ForEach(periods.indices, id: \.self) { index in
                            Text(periods[index].title).tag(index)
                        }
                    }
                    ForEach(periods[selection].stats) { stat in
                        LabeledContent(stat.label) { Text(stat.value).monospacedDigit() }
                    }
                }
            }
            Link("KBO 공식 기록 보기", destination: player.recordURL)
        }
        .navigationTitle(player.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: retry) {
            loading = true
            failed = false
            do {
                let result = try await PlayerRecordsClient().records(for: player)
                try Task.checkCancellation()
                selection = 0
                periods = result
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
            loading = false
        }
    }
}
