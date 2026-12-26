import SwiftUI

/// 記録した試合から、シーズンの成績・得点者・アシストなどを集計して表示する。
struct SeasonStatsView: View {
    @EnvironmentObject var store: AppStore
    let teamID: UUID

    enum Column: String, CaseIterable {
        case number, appearances, starts, minutes, goals, assists, yellows, reds
    }

    @State private var startMonth = 4          // 4=年度（4月始まり） / 1=暦年
    @State private var selectedSeason: Int?
    @State private var kinds: Set<MatchKind> = Set(MatchKind.allCases)
    @State private var sortColumn: Column = .goals
    @State private var ascending = false
    @State private var showExport = false

    private var team: Team? { store.teams.first { $0.id == teamID } }

    private func value(_ p: PlayerSeasonStat, _ c: Column) -> Int {
        switch c {
        case .number:      return p.number
        case .appearances: return p.appearances
        case .starts:      return p.starts
        case .minutes:     return p.minutes
        case .goals:       return p.goals
        case .assists:     return p.assists
        case .yellows:     return p.yellows
        case .reds:        return p.reds
        }
    }

    var body: some View {
        Group {
            if let team {
                let seasons = seasonsWithRecords(team: team, startMonth: startMonth)
                if seasons.isEmpty {
                    ContentUnavailableView(
                        "記録した試合がありません",
                        systemImage: "chart.bar",
                        description: Text("試合を記録すると、得点・アシスト・出場などの通算成績がここに集まります")
                    )
                } else {
                    let season = (selectedSeason.flatMap { seasons.contains($0) ? $0 : nil }) ?? seasons[0]
                    seasonContent(team: team, seasons: seasons, season: season)
                }
            }
        }
        .navigationTitle("シーズン成績")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func seasonContent(team: Team, seasons: [Int], season: Int) -> some View {
        let summary = summarize(team: team, season: season, startMonth: startMonth, kinds: kinds)
        let players = summary.players.sorted { a, b in
            let va = value(a, sortColumn), vb = value(b, sortColumn)
            if va != vb { return ascending ? va < vb : va > vb }
            return a.number < b.number
        }
        let topScorer = summary.players.filter { $0.goals > 0 }.max { $0.goals < $1.goals }
        let topAssist = summary.players.filter { $0.assists > 0 }.max { $0.assists < $1.assists }

        return ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Picker("シーズン", selection: Binding(get: { season }, set: { selectedSeason = $0 })) {
                        ForEach(seasons, id: \.self) { Text(seasonLabel($0, startMonth: startMonth)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    Spacer()
                    Picker("", selection: Binding(get: { startMonth }, set: { startMonth = $0; selectedSeason = nil })) {
                        Text("年度").tag(4)
                        Text("暦年").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }

                HStack {
                    ForEach(MatchKind.allCases, id: \.self) { k in
                        Button {
                            if kinds.contains(k) { if kinds.count > 1 { kinds.remove(k) } } else { kinds.insert(k) }
                        } label: {
                            Text(k.label)
                                .font(.footnote)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(kinds.contains(k) ? Color.accentColor : Color(.secondarySystemFill))
                                .foregroundColor(kinds.contains(k) ? .white : .primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }

                // チーム成績
                HStack {
                    big("\(summary.matches)", "試合")
                    big("\(summary.wins)-\(summary.draws)-\(summary.losses)", "勝-分-敗")
                    big("\(summary.goalsFor)", "得点")
                    big("\(summary.goalsAgainst)", "失点")
                    big(summary.goalDiff > 0 ? "+\(summary.goalDiff)" : "\(summary.goalDiff)", "得失点差")
                }
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                HStack(spacing: 10) {
                    leader("得点王", topScorer, topScorer?.goals, "点", "soccerball")
                    leader("アシスト王", topAssist, topAssist?.assists, "A", "figure.soccer")
                }

                // 選手成績
                VStack(alignment: .leading, spacing: 4) {
                    Text("選手成績（見出しタップで並べ替え）").font(.caption).foregroundColor(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(spacing: 0) {
                            tableHeader
                            Divider()
                            ForEach(players) { p in
                                tableRow(p)
                                Divider()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showExport = true } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("AIに渡す（書き出し）")
            }
        }
        .sheet(isPresented: $showExport) {
            ExportSheet(
                title: "シーズン成績を書き出す",
                kind: .markdown,
                fileBaseName: "シーズン成績"
            ) { mode in
                seasonMarkdown(team: team, season: season, startMonth: startMonth, kinds: kinds, mode: mode)
            }
        }
    }

    // MARK: 部品

    private func big(_ v: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.title3.bold()).monospacedDigit()
            Text(label).font(.caption2).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func leader(_ title: String, _ p: PlayerSeasonStat?, _ n: Int?, _ unit: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundColor(.yellow)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2).foregroundColor(.secondary)
                Text(p.map { "#\($0.number) \($0.name)" } ?? "—").font(.subheadline).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let n { Text("\(n)\(unit)").font(.headline) }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private let widths: [Column: CGFloat] = [
        .number: 30, .appearances: 38, .starts: 38, .minutes: 44, .goals: 38, .assists: 32, .yellows: 32, .reds: 32,
    ]
    private let titles: [Column: String] = [
        .number: "背", .appearances: "出場", .starts: "先発", .minutes: "分", .goals: "得点", .assists: "A", .yellows: "警", .reds: "退",
    ]

    private var tableHeader: some View {
        HStack(spacing: 0) {
            headerCell(.number)
            Text("名前").font(.caption.bold()).foregroundColor(.secondary)
                .frame(width: 84, alignment: .leading)
            ForEach(Column.allCases.filter { $0 != .number }, id: \.self) { headerCell($0) }
        }
        .padding(.vertical, 8)
    }

    private func headerCell(_ c: Column) -> some View {
        Button {
            if sortColumn == c { ascending.toggle() } else { sortColumn = c; ascending = false }
        } label: {
            HStack(spacing: 1) {
                Text(titles[c] ?? "")
                if sortColumn == c {
                    Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.system(size: 8))
                }
            }
            .font(.caption.bold())
            .foregroundColor(sortColumn == c ? .accentColor : .secondary)
            .frame(width: widths[c] ?? 36)
        }
        .buttonStyle(.plain)
    }

    private func tableRow(_ p: PlayerSeasonStat) -> some View {
        HStack(spacing: 0) {
            Text("\(p.number)").frame(width: widths[.number]!)
            Text(p.name).lineLimit(1).frame(width: 84, alignment: .leading)
            cell(p.appearances, .appearances)
            cell(p.starts, .starts)
            cell(p.minutes, .minutes)
            cell(p.goals, .goals, highlight: true)
            cell(p.assists, .assists, highlight: true)
            cell(p.yellows, .yellows)
            cell(p.reds, .reds)
        }
        .font(.subheadline)
        .padding(.vertical, 8)
    }

    private func cell(_ v: Int, _ c: Column, highlight: Bool = false) -> some View {
        Text("\(v)")
            .monospacedDigit()
            .fontWeight(highlight && v > 0 ? .bold : .regular)
            .foregroundColor(v == 0 ? .secondary : .primary)
            .frame(width: widths[c] ?? 36)
    }
}

/// 選手一覧画面からシートで開くためのラッパー
struct SeasonStatsSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let teamID: UUID

    var body: some View {
        NavigationStack {
            SeasonStatsView(teamID: teamID)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                        }
                    }
                }
        }
    }
}
