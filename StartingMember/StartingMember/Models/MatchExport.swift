import Foundation

// MARK: - 名前の扱い

/// 書き出すときの、選手名の扱い。外部のAIサービスに貼る前に、本人が選べる。
enum NameMode: String, CaseIterable, Identifiable {
    case full        // #9 小林
    case numberOnly  // #9
    case anonymous   // 選手A（背番号も出さない）

    var id: String { rawValue }

    var label: String {
        switch self {
        case .full:       return "名前あり"
        case .numberOnly: return "背番号のみ"
        case .anonymous:  return "伏せる"
        }
    }

    var detail: String {
        switch self {
        case .full:       return "背番号と名前をそのまま出します。（例：#9 小林）"
        case .numberOnly: return "名前を出さず、背番号だけにします。（例：#9）"
        case .anonymous:  return "名前も背番号も出さず、「選手A」「選手B」に置き換えます。"
        }
    }
}

/// 選手の表示名を決める。コメントなど自由記入の文章に含まれる名前も置き換える。
struct PlayerNamer {
    let team: Team
    let mode: NameMode
    private let alias: [UUID: String]

    init(team: Team, mode: NameMode) {
        self.team = team
        self.mode = mode
        // 背番号順に A, B, C…（26人を超えたら数字）
        let sorted = team.players.sorted {
            $0.number != $1.number ? $0.number < $1.number : $0.name < $1.name
        }
        var a: [UUID: String] = [:]
        for (i, p) in sorted.enumerated() {
            let letter = i < 26 ? String(UnicodeScalar(UInt8(65 + i))) : "\(i + 1)"
            a[p.id] = "選手\(letter)"
        }
        alias = a
    }

    func label(_ id: UUID?) -> String {
        guard let id else { return "不明" }
        guard let p = team.players.first(where: { $0.id == id }) else { return "（削除済みの選手）" }
        switch mode {
        case .full:       return "#\(p.number) \(p.name)"
        case .numberOnly: return "#\(p.number)"
        case .anonymous:  return alias[id] ?? "選手"
        }
    }

    private func replacement(for p: Player) -> String {
        mode == .numberOnly ? "#\(p.number)" : (alias[p.id] ?? "選手")
    }

    /// 文章に含まれる選手名を、モードに合わせて置き換える（名前ありのときは何もしない）。
    /// あだ名など、登録名と違う書き方までは分からないので、完全ではない。
    func scrub(_ text: String) -> String {
        guard mode != .full, !text.isEmpty else { return text }
        var out = text
        // 長い名前から置き換える（短い名前が長い名前の一部に当たるのを減らす）
        for p in team.players.sorted(by: { $0.name.count > $1.name.count }) where !p.name.isEmpty {
            out = out.replacingOccurrences(of: p.name, with: replacement(for: p))
        }
        return out
    }
}

// MARK: - 共通の整形

private func dateText(_ d: Date, weekday: Bool = true) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "ja_JP")
    f.dateFormat = weekday ? "yyyy/M/d（E）" : "yyyy/M/d"
    return f.string(from: d)
}

private func isoDate(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

private func resultText(_ r: MatchRecord) -> String {
    r.result > 0 ? "勝ち" : (r.result < 0 ? "負け" : "引き分け")
}

private func eventLine(_ e: MatchEvent, _ n: PlayerNamer) -> String {
    let minute = e.minute > 0 ? "\(e.minute)'" : "--"
    let note = e.note.isEmpty ? "" : "（\(n.scrub(e.note))）"
    switch e.type {
    case .goal:
        let who = e.playerID == nil ? "得点（選手不明・相手のオウンゴールなど）" : "得点 \(n.label(e.playerID))"
        let ast = e.assistPlayerID != nil ? "（アシスト \(n.label(e.assistPlayerID))）" : ""
        return "\(minute) \(who)\(ast)\(note)"
    case .opponentGoal:
        return "\(minute) 失点\(note)"
    case .ownGoal:
        return "\(minute) オウンゴール \(n.label(e.playerID))\(note)"
    case .yellow:
        return "\(minute) 警告 \(n.label(e.playerID))\(note)"
    case .red:
        return "\(minute) 退場 \(n.label(e.playerID))\(note)"
    case .sub:
        return "\(minute) 交代 OUT \(n.label(e.playerOutID)) → IN \(n.label(e.playerInID))\(note)"
    }
}

private func modeNote(_ mode: NameMode) -> String {
    "名前の扱い: \(mode.label)"
}

// MARK: - 1試合のMarkdown

/// 1試合分の記録を、AIに貼りやすい文章（Markdown）にする。
func matchMarkdown(team: Team, lineup: Lineup, mode: NameMode) -> String {
    let n = PlayerNamer(team: team, mode: mode)
    let opponent = lineup.opponentName.isEmpty ? "相手" : lineup.opponentName
    let r = lineup.record
    var out: [String] = []

    let score = (r?.isPlayed == true) ? "\(r!.scoreFor)-\(r!.scoreAgainst)" : "（結果未入力）"
    out.append("# 試合記録：\(team.name) \(score) \(opponent)")
    out.append("")

    var meta: [String] = [dateText(lineup.date)]
    if let r {
        meta.append(r.kind.label)
        if !r.competition.isEmpty { meta.append(r.competition) }
        if !r.venue.isEmpty { meta.append("会場: \(r.venue)") }
        if !r.weather.isEmpty { meta.append("天候: \(r.weather)") }
        meta.append("\(r.periodMinutes)分×\(r.periodCount)本")
        if r.isPlayed { meta.append("結果: \(resultText(r))") }
    }
    meta.append("\(lineup.formation.name) \(lineup.gameFormat.rawValue)")
    out.append(meta.joined(separator: " / "))

    guard let r else {
        out.append("")
        out.append("試合の記録はまだありません。")
        out.append("")
        let starters = lineup.assignments.map { n.label($0.playerID) }
        if !starters.isEmpty { out.append("スタメン: " + starters.joined(separator: "、")) }
        out.append("")
        out.append("（StartingMember から書き出し／\(modeNote(mode))）")
        return out.joined(separator: "\n")
    }

    // 経過
    out.append("")
    out.append("## 経過")
    if r.events.isEmpty {
        out.append("イベントの記録はありません。")
    } else {
        for e in r.sortedEvents { out.append(eventLine(e, n)) }
    }

    // スタッツ
    let statLines = StatType.allCases.compactMap { t -> String? in
        let a = r.stat(t, mine: true), b = r.stat(t, mine: false)
        return (a > 0 || b > 0) ? "\(t.label) \(a) - \(b)" : nil
    }
    if !statLines.isEmpty {
        out.append("")
        out.append("## スタッツ（自チーム - 相手）")
        out.append(statLines.joined(separator: " / "))
    }

    // 出場
    let lines = playerLines(of: lineup).values.sorted { a, b in
        if a.started != b.started { return a.started }
        let na = team.players.first { $0.id == a.playerID }?.number ?? 999
        let nb = team.players.first { $0.id == b.playerID }?.number ?? 999
        return na < nb
    }
    if !lines.isEmpty {
        func describe(_ l: PlayerMatchLine) -> String {
            var marks: [String] = []
            if l.goals > 0 { marks.append("得点\(l.goals)") }
            if l.assists > 0 { marks.append("アシスト\(l.assists)") }
            if l.yellows > 0 { marks.append("警告") }
            if l.reds > 0 { marks.append("退場") }
            if !l.started, let i = l.minuteIn { marks.append("\(i)'IN") }
            if let o = l.minuteOut { marks.append("\(o)'OUT") }
            let time = l.timeKnown ? "\(l.minutesPlayed(matchMinutes: r.matchMinutes))分" : "出場時間不明"
            let tail = marks.isEmpty ? "" : "（\(marks.joined(separator: "、"))）"
            return "\(n.label(l.playerID)) \(time)\(tail)"
        }
        let starters = lines.filter { $0.started }.map(describe)
        let subs = lines.filter { !$0.started }.map(describe)
        out.append("")
        out.append("## 出場")
        if !starters.isEmpty { out.append("先発: " + starters.joined(separator: "、")) }
        if !subs.isEmpty { out.append("途中出場: " + subs.joined(separator: "、")) }
    }

    // コメント
    if !r.comment.isEmpty {
        out.append("")
        out.append("## コメント")
        out.append(n.scrub(r.comment))
    }

    out.append("")
    out.append("（StartingMember から書き出し／\(modeNote(mode))／分は試合開始からの通しの分。出場時間は交代・退場から計算）")
    return out.joined(separator: "\n")
}

// MARK: - シーズンのMarkdown

func seasonMarkdown(team: Team, season: Int, startMonth: Int,
                    kinds: Set<MatchKind>, mode: NameMode) -> String {
    let n = PlayerNamer(team: team, mode: mode)
    let summary = summarize(team: team, season: season, startMonth: startMonth, kinds: kinds)
    let kindText = kinds.count == MatchKind.allCases.count
        ? "すべての区分"
        : MatchKind.allCases.filter { kinds.contains($0) }.map(\.label).joined(separator: "・")

    var out: [String] = []
    out.append("# シーズン成績：\(team.name) \(seasonLabel(season, startMonth: startMonth))")
    out.append("")
    out.append("対象: \(kindText)")
    out.append("\(summary.matches)試合 \(summary.wins)勝\(summary.draws)分\(summary.losses)敗 / 得点 \(summary.goalsFor) 失点 \(summary.goalsAgainst)（得失点差 \(summary.goalDiff >= 0 ? "+" : "")\(summary.goalDiff)）")

    // 試合結果の一覧
    let matches = team.lineupHistory
        .filter { l in
            guard let r = l.record, r.isPlayed else { return false }
            return seasonOf(l.date, startMonth: startMonth) == season && kinds.contains(r.kind)
        }
        .sorted { $0.date < $1.date }
    out.append("")
    out.append("## 試合結果")
    if matches.isEmpty {
        out.append("対象の試合はありません。")
    } else {
        for l in matches {
            guard let r = l.record else { continue }
            let opp = l.opponentName.isEmpty ? "相手" : l.opponentName
            let comp = r.competition.isEmpty ? "" : "［\(r.competition)］"
            out.append("- \(dateText(l.date, weekday: false)) \(r.kind.label)\(comp) vs \(opp) \(r.scoreFor)-\(r.scoreAgainst)（\(resultText(r))）")
        }
    }

    // 選手成績
    out.append("")
    out.append("## 選手成績")
    let players = summary.players.sorted {
        if $0.goals != $1.goals { return $0.goals > $1.goals }
        if $0.assists != $1.assists { return $0.assists > $1.assists }
        return $0.number < $1.number
    }
    if players.isEmpty {
        out.append("対象の選手はいません。")
    } else {
        out.append("| 選手 | 出場 | 先発 | 出場時間(分) | 得点 | アシスト | 警告 | 退場 |")
        out.append("|---|--:|--:|--:|--:|--:|--:|--:|")
        for p in players {
            out.append("| \(n.label(p.playerID)) | \(p.appearances) | \(p.starts) | \(p.minutes) | \(p.goals) | \(p.assists) | \(p.yellows) | \(p.reds) |")
        }
    }

    out.append("")
    out.append("（StartingMember から書き出し／\(modeNote(mode))／年度は4月始まり、暦年は1月始まり。結果を入力していない試合は集計に含まれない）")
    return out.joined(separator: "\n")
}

// MARK: - 全データのJSON

private struct ExportRoot: Encodable {
    let format = "StartingMember export"
    let version = 1
    let exportedAt: String
    let appVersion: String
    let nameMode: String
    let readme: [String: String]
    let teams: [ExportTeam]
}

private struct ExportTeam: Encodable {
    let name: String
    let players: [ExportPlayer]
    let matches: [ExportMatch]
}

private struct ExportPlayer: Encodable {
    let label: String
    let number: Int?     // 背番号（名前あり・背番号のみのときだけ）
    let name: String?    // 名前（名前ありのときだけ）
}

private struct ExportMatch: Encodable {
    let date: String
    let opponent: String?
    let competition: String?
    let kind: String?
    let venue: String?
    let weather: String?
    let formation: String
    let gameFormat: String
    let periodMinutes: Int?
    let periodCount: Int?
    let score: ExportScore?
    let result: String?
    let lineupStarters: [String]
    let events: [ExportEvent]
    let stats: [String: ExportStat]?
    let participation: [ExportParticipation]
    let comment: String?
    let photoCount: Int
}

private struct ExportScore: Encodable { let team: Int; let opponent: Int }
private struct ExportStat: Encodable { let team: Int; let opponent: Int }

private struct ExportEvent: Encodable {
    let minute: Int
    let type: String
    let player: String?
    let assist: String?
    let playerOut: String?
    let playerIn: String?
    let note: String?
}

private struct ExportParticipation: Encodable {
    let player: String
    let started: Bool
    let minutesPlayed: Int?   // 出場時間が分からない選手は省く
    let goals: Int
    let assists: Int
    let yellowCards: Int
    let redCards: Int
}

private func blankToNil(_ s: String) -> String? { s.isEmpty ? nil : s }

private let exportReadme: [String: String] = [
    "players": "label が、試合データの中で選手を指す名前。nameMode に応じて、名前・背番号が省かれる。",
    "matches.events.minute": "試合開始からの通しの分（0は不明）。",
    "matches.events.type": "goal=得点 / opponentGoal=失点 / ownGoal=自チームのオウンゴール / yellow=警告 / red=退場 / sub=交代。",
    "matches.events.player": "得点者・カードを受けた選手など。得点で未設定なら不明または相手のオウンゴール。",
    "matches.score": "team=自チーム、opponent=相手。",
    "matches.stats": "シュート等の回数。team=自チーム、opponent=相手。",
    "matches.participation": "出場した選手ごとの成績。minutesPlayed は交代・退場から計算した出場時間（分）。スタメン未登録などで分からない選手は省かれる。",
    "matches.periodMinutes": "1本の長さ（分）。periodCount は本数。",
    "kind": "league=リーグ戦 / cup=カップ戦 / friendly=練習試合 / other=その他。",
]

/// 全チーム・全試合のデータをJSONにする（写真そのものは含めず、枚数だけ）。
func exportJSON(teams: [Team], mode: NameMode, appVersion: String, now: Date = Date()) -> String {
    let isoFormatter = ISO8601DateFormatter()
    let exportTeams: [ExportTeam] = teams.map { team in
        let n = PlayerNamer(team: team, mode: mode)

        let players = team.players.sorted { $0.number < $1.number }.map { p in
            ExportPlayer(
                label: n.label(p.id),
                number: mode == .anonymous ? nil : p.number,
                name: mode == .full ? p.name : nil
            )
        }

        let matches: [ExportMatch] = team.lineupHistory.sorted { $0.date < $1.date }.map { l in
            let r = l.record
            let played = r?.isPlayed == true
            let participation: [ExportParticipation] = playerLines(of: l).values
                .sorted { a, b in
                    if a.started != b.started { return a.started }
                    let na = team.players.first { $0.id == a.playerID }?.number ?? 999
                    let nb = team.players.first { $0.id == b.playerID }?.number ?? 999
                    return na < nb
                }
                .map { line in
                    ExportParticipation(
                        player: n.label(line.playerID),
                        started: line.started,
                        minutesPlayed: line.timeKnown
                            ? line.minutesPlayed(matchMinutes: r?.matchMinutes ?? l.gameFormat.defaultMatchMinutes)
                            : nil,
                        goals: line.goals, assists: line.assists,
                        yellowCards: line.yellows, redCards: line.reds
                    )
                }
            var stats: [String: ExportStat] = [:]
            if let r {
                for t in StatType.allCases {
                    let a = r.stat(t, mine: true), b = r.stat(t, mine: false)
                    if a > 0 || b > 0 { stats[t.rawValue] = ExportStat(team: a, opponent: b) }
                }
            }
            return ExportMatch(
                date: isoDate(l.date),
                opponent: blankToNil(l.opponentName),
                competition: r.flatMap { blankToNil($0.competition) },
                kind: r?.kind.rawValue,
                venue: r.flatMap { blankToNil($0.venue) },
                weather: r.flatMap { blankToNil($0.weather) },
                formation: l.formation.name,
                gameFormat: l.gameFormat.rawValue,
                periodMinutes: r?.periodMinutes,
                periodCount: r?.periodCount,
                score: played ? ExportScore(team: r!.scoreFor, opponent: r!.scoreAgainst) : nil,
                result: played ? (r!.result > 0 ? "win" : (r!.result < 0 ? "loss" : "draw")) : nil,
                lineupStarters: l.assignments.map { n.label($0.playerID) },
                events: (r?.sortedEvents ?? []).map { e in
                    ExportEvent(
                        minute: e.minute,
                        type: e.type.rawValue,
                        player: e.playerID == nil ? nil : n.label(e.playerID),
                        assist: e.assistPlayerID == nil ? nil : n.label(e.assistPlayerID),
                        playerOut: e.playerOutID == nil ? nil : n.label(e.playerOutID),
                        playerIn: e.playerInID == nil ? nil : n.label(e.playerInID),
                        note: blankToNil(n.scrub(e.note))
                    )
                },
                stats: stats.isEmpty ? nil : stats,
                participation: participation,
                comment: r.flatMap { blankToNil(n.scrub($0.comment)) },
                photoCount: r?.photoFiles.count ?? 0
            )
        }
        return ExportTeam(name: team.name, players: players, matches: matches)
    }

    let root = ExportRoot(
        exportedAt: isoFormatter.string(from: now),
        appVersion: appVersion,
        nameMode: mode.rawValue,
        readme: exportReadme,
        teams: exportTeams
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(root), let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}
