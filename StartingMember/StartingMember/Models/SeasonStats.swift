import Foundation

// MARK: - 1試合での1選手の関与

struct PlayerMatchLine {
    let playerID: UUID
    var started: Bool = false
    var minuteIn: Int? = nil     // 途中出場の分（先発は nil）
    var minuteOut: Int? = nil    // 交代・退場で下がった分
    var goals = 0
    var assists = 0
    var yellows = 0
    var reds = 0
    var ownGoals = 0

    /// 出場時間が分かるか。先発、または途中出場の分が記録されている場合だけ分かる。
    /// （スタメン未登録の試合で、得点やアシストだけ記録された選手などは「不明」）
    var timeKnown: Bool { started || minuteIn != nil }

    func minutesPlayed(matchMinutes: Int) -> Int {
        max(0, (minuteOut ?? matchMinutes) - (minuteIn ?? 0))
    }
}

/// 試合記録から、出場した選手ごとの関与を計算する
func playerLines(of lineup: Lineup) -> [UUID: PlayerMatchLine] {
    var lines: [UUID: PlayerMatchLine] = [:]
    for a in lineup.assignments {
        lines[a.playerID] = PlayerMatchLine(playerID: a.playerID, started: true)
    }
    guard let record = lineup.record else { return lines }

    func edit(_ id: UUID, _ body: (inout PlayerMatchLine) -> Void) {
        var l = lines[id] ?? PlayerMatchLine(playerID: id)
        body(&l)
        lines[id] = l
    }

    for e in record.sortedEvents {
        switch e.type {
        case .goal:
            if let p = e.playerID { edit(p) { $0.goals += 1 } }
            if let a = e.assistPlayerID { edit(a) { $0.assists += 1 } }
        case .ownGoal:
            if let p = e.playerID { edit(p) { $0.ownGoals += 1 } }
        case .yellow:
            if let p = e.playerID { edit(p) { $0.yellows += 1 } }
        case .red:
            if let p = e.playerID {
                edit(p) {
                    $0.reds += 1
                    if $0.minuteOut == nil { $0.minuteOut = e.minute }
                }
            }
        case .sub:
            if let o = e.playerOutID { edit(o) { $0.minuteOut = e.minute } }
            if let i = e.playerInID { edit(i) { $0.minuteIn = e.minute } }
        case .opponentGoal:
            break
        }
    }
    return lines
}

/// 現時点でピッチにいる選手ID（先発 − 交代で下がった/退場 ＋ 交代で入った）
func onFieldNow(lineup: Lineup, events: [MatchEvent]) -> Set<UUID> {
    var on = Set(lineup.assignments.map(\.playerID))
    for e in events {
        if e.type == .sub {
            if let o = e.playerOutID { on.remove(o) }
            if let i = e.playerInID { on.insert(i) }
        } else if e.type == .red, let p = e.playerID {
            on.remove(p)
        }
    }
    return on
}

// MARK: - シーズン集計

struct PlayerSeasonStat: Identifiable {
    var id: UUID { playerID }
    let playerID: UUID
    let name: String
    let number: Int
    var appearances = 0
    var starts = 0
    var minutes = 0
    var goals = 0
    var assists = 0
    var yellows = 0
    var reds = 0
}

struct SeasonSummary {
    var matches = 0
    var wins = 0
    var draws = 0
    var losses = 0
    var goalsFor = 0
    var goalsAgainst = 0
    var players: [PlayerSeasonStat] = []

    var goalDiff: Int { goalsFor - goalsAgainst }
}

/// シーズンキー。startMonth=1 なら暦年、4 なら4月始まりの年度。
func seasonOf(_ date: Date, startMonth: Int, calendar: Calendar = .current) -> Int {
    let c = calendar.dateComponents([.year, .month], from: date)
    let year = c.year ?? 0, month = c.month ?? 1
    return month >= startMonth ? year : year - 1
}

func seasonLabel(_ season: Int, startMonth: Int) -> String {
    startMonth == 1 ? "\(season)年" : "\(season)年度"
}

func summarize(team: Team, season: Int, startMonth: Int,
               kinds: Set<MatchKind>, calendar: Calendar = .current) -> SeasonSummary {
    var summary = SeasonSummary()
    var byID: [UUID: PlayerSeasonStat] = [:]

    for lineup in team.lineupHistory {
        guard let r = lineup.record, r.isPlayed,
              seasonOf(lineup.date, startMonth: startMonth, calendar: calendar) == season,
              kinds.contains(r.kind) else { continue }

        summary.matches += 1
        summary.goalsFor += r.scoreFor
        summary.goalsAgainst += r.scoreAgainst
        switch r.result {
        case 1:  summary.wins += 1
        case 0:  summary.draws += 1
        default: summary.losses += 1
        }

        for line in playerLines(of: lineup).values {
            let p = team.players.first { $0.id == line.playerID }
            var stat = byID[line.playerID]
                ?? PlayerSeasonStat(playerID: line.playerID,
                                    name: p?.name ?? "（削除済みの選手）",
                                    number: p?.number ?? 0)
            stat.appearances += 1
            if line.started { stat.starts += 1 }
            if line.timeKnown { stat.minutes += line.minutesPlayed(matchMinutes: r.matchMinutes) }
            stat.goals += line.goals
            stat.assists += line.assists
            stat.yellows += line.yellows
            stat.reds += line.reds
            byID[line.playerID] = stat
        }
    }
    summary.players = Array(byID.values)
    return summary
}

/// 結果が入力された試合のあるシーズン一覧（新しい順）
func seasonsWithRecords(team: Team, startMonth: Int, calendar: Calendar = .current) -> [Int] {
    Set(team.lineupHistory.compactMap { l -> Int? in
        guard l.record?.isPlayed == true else { return nil }
        return seasonOf(l.date, startMonth: startMonth, calendar: calendar)
    }).sorted(by: >)
}
