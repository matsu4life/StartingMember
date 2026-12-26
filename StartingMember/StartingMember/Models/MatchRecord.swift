import Foundation

// MARK: - 試合イベント

enum MatchEventType: String, Codable, CaseIterable {
    case goal         // 得点
    case opponentGoal // 失点
    case ownGoal      // オウンゴール（自チームの選手）
    case yellow       // 警告
    case red          // 退場
    case sub          // 交代

    var label: String {
        switch self {
        case .goal:         return "得点"
        case .opponentGoal: return "失点"
        case .ownGoal:      return "オウンゴール"
        case .yellow:       return "警告"
        case .red:          return "退場"
        case .sub:          return "交代"
        }
    }
}

/// 試合の区分（シーズン集計の絞り込みに使う）
enum MatchKind: String, Codable, CaseIterable {
    case league, cup, friendly, other

    var label: String {
        switch self {
        case .league:   return "リーグ戦"
        case .cup:      return "カップ戦"
        case .friendly: return "練習試合"
        case .other:    return "その他"
        }
    }
}

enum StatType: String, Codable, CaseIterable {
    case shots, shotsOnTarget, corners, freeKicks, fouls, offsides

    var label: String {
        switch self {
        case .shots:         return "シュート"
        case .shotsOnTarget: return "枠内シュート"
        case .corners:       return "CK"
        case .freeKicks:     return "FK"
        case .fouls:         return "ファウル"
        case .offsides:      return "オフサイド"
        }
    }
}

/// 試合中の1イベント。
/// - goal:         playerID=得点者（nil=相手OGなど）, assistPlayerID=アシスト
/// - opponentGoal: 選手なし（note に相手の得点者など）
/// - ownGoal:      playerID=オウンゴールした自チーム選手
/// - yellow/red:   playerID=対象選手
/// - sub:          playerOutID → playerInID
struct MatchEvent: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var type: MatchEventType
    var minute: Int = 0          // 0 = 分不明
    var playerID: UUID? = nil
    var assistPlayerID: UUID? = nil
    var playerOutID: UUID? = nil
    var playerInID: UUID? = nil
    var note: String = ""
}

// MARK: - 試合記録（Lineup に1対1でぶら下がる）

struct MatchRecord: Codable, Equatable {
    var events: [MatchEvent] = []
    var statsFor: [String: Int] = [:]      // キー = StatType.rawValue（自チーム）
    var statsAgainst: [String: Int] = [:]  // 相手
    var kind: MatchKind = .league
    var competition: String = ""           // 大会・試合名（自由記入。例：春季リーグ第3節、〇〇杯1回戦、紅白戦）
    var venue: String = ""
    var weather: String = ""
    var comment: String = ""
    var photoFiles: [String] = []          // Documents/match_photos/ 内のファイル名
    var coverPhoto: String? = nil          // 履歴一覧のサムネイルに使う写真（未指定なら最初の1枚）
    var matchMinutes: Int = 90             // 試合の合計時間（分）。出場時間の計算に使う
    var periodCount: Int = 2               // 何本で行うか（前半/後半=2、20分1本=1、15分×3=3 など）
    var scoreForOverride: Int? = nil       // イベントを付けず直接スコアを入れた場合
    var scoreAgainstOverride: Int? = nil

    init(matchMinutes: Int = 90, periodCount: Int = 2) {
        self.matchMinutes = matchMinutes
        self.periodCount = periodCount
    }

    // 古い/新しい保存データでも読み込めるようにする
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        events       = try c.decodeIfPresent([MatchEvent].self,  forKey: .events) ?? []
        statsFor     = try c.decodeIfPresent([String: Int].self, forKey: .statsFor) ?? [:]
        statsAgainst = try c.decodeIfPresent([String: Int].self, forKey: .statsAgainst) ?? [:]
        kind         = try c.decodeIfPresent(MatchKind.self,     forKey: .kind) ?? .league
        competition  = try c.decodeIfPresent(String.self,        forKey: .competition) ?? ""
        venue        = try c.decodeIfPresent(String.self,        forKey: .venue) ?? ""
        weather      = try c.decodeIfPresent(String.self,        forKey: .weather) ?? ""
        comment      = try c.decodeIfPresent(String.self,        forKey: .comment) ?? ""
        photoFiles   = try c.decodeIfPresent([String].self,      forKey: .photoFiles) ?? []
        coverPhoto   = try c.decodeIfPresent(String.self,        forKey: .coverPhoto)
        matchMinutes = try c.decodeIfPresent(Int.self,           forKey: .matchMinutes) ?? 90
        periodCount  = try c.decodeIfPresent(Int.self,           forKey: .periodCount) ?? 2
        scoreForOverride     = try c.decodeIfPresent(Int.self, forKey: .scoreForOverride)
        scoreAgainstOverride = try c.decodeIfPresent(Int.self, forKey: .scoreAgainstOverride)
    }

    // MARK: スコア（イベントから自動計算）

    var derivedFor: Int { events.filter { $0.type == .goal }.count }
    var derivedAgainst: Int {
        events.filter { $0.type == .opponentGoal || $0.type == .ownGoal }.count
    }
    var scoreFor: Int { scoreForOverride ?? derivedFor }
    var scoreAgainst: Int { scoreAgainstOverride ?? derivedAgainst }

    /// 勝ち=1 / 引き分け=0 / 負け=-1
    var result: Int {
        scoreFor == scoreAgainst ? 0 : (scoreFor > scoreAgainst ? 1 : -1)
    }

    /// 試合結果が入力されているか。コメントや写真だけの記録は「未入力」扱いで、
    /// 勝敗やシーズン集計には含めない。
    var isPlayed: Bool {
        !events.isEmpty || scoreForOverride != nil || scoreAgainstOverride != nil || hasAnyStat
    }

    /// 時間順（同じ分は入力順）に並べたイベント
    var sortedEvents: [MatchEvent] {
        events.enumerated()
            .sorted { a, b in
                a.element.minute != b.element.minute
                    ? a.element.minute < b.element.minute
                    : a.offset < b.offset
            }
            .map(\.element)
    }

    /// 履歴一覧に出すサムネイル。指定があればそれ、なければ最初の写真。写真がなければ nil。
    var thumbnailPhoto: String? {
        if let c = coverPhoto, photoFiles.contains(c) { return c }
        return photoFiles.first
    }

    // MARK: 試合時間（1本の長さ × 本数）

    /// 1本あたりの分。合計時間を本数で割ったもの。
    var periodMinutes: Int { max(1, matchMinutes / max(1, periodCount)) }

    mutating func setLength(periodMinutes: Int, periods: Int) {
        let n = min(4, max(1, periods))
        let m = min(60, max(1, periodMinutes))
        periodCount = n
        matchMinutes = n * m
    }

    /// 本の呼び名。2本なら前半/後半、それ以外は「1本目」「2本目」…
    func periodName(_ index: Int) -> String {
        if periodCount == 1 { return "試合" }
        if periodCount == 2 { return index == 0 ? "前半" : "後半" }
        return "\(index + 1)本目"
    }

    // MARK: スタッツ

    func stat(_ t: StatType, mine: Bool) -> Int {
        (mine ? statsFor : statsAgainst)[t.rawValue] ?? 0
    }

    mutating func setStat(_ t: StatType, mine: Bool, value: Int) {
        let v = max(0, value)
        if mine { statsFor[t.rawValue] = v } else { statsAgainst[t.rawValue] = v }
    }

    var hasAnyStat: Bool {
        statsFor.values.contains { $0 > 0 } || statsAgainst.values.contains { $0 > 0 }
    }
}

extension GameFormat {
    /// 試合時間（分）の初期値。試合記録で出場時間を計算するときに使う。
    var defaultMatchMinutes: Int {
        switch self {
        case .five:   return 40
        case .seven:  return 50
        case .eight:  return 60
        case .eleven: return 90
        case .custom: return 60
        }
    }
}
