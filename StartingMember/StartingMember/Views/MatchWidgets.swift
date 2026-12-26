import SwiftUI

// MARK: - 表示用ヘルパー

func playerLabel(_ team: Team, _ id: UUID?) -> String {
    guard let id else { return "不明" }
    guard let p = team.players.first(where: { $0.id == id }) else { return "（削除済み）" }
    return "#\(p.number) \(p.name)"
}

func minuteLabel(_ m: Int) -> String { m <= 0 ? "--" : "\(m)'" }

func eventText(_ team: Team, _ e: MatchEvent) -> String {
    switch e.type {
    case .goal:
        let who = e.playerID == nil ? (e.note.isEmpty ? "得点" : e.note) : playerLabel(team, e.playerID)
        let ast = e.assistPlayerID != nil ? "  （A: \(playerLabel(team, e.assistPlayerID))）" : ""
        return who + ast
    case .opponentGoal:
        return e.note.isEmpty ? "失点" : "失点  \(e.note)"
    case .ownGoal:
        return "オウンゴール  \(playerLabel(team, e.playerID))"
    case .yellow, .red:
        return playerLabel(team, e.playerID)
    case .sub:
        return "OUT \(playerLabel(team, e.playerOutID))\nIN  \(playerLabel(team, e.playerInID))"
    }
}

// MARK: - アイコン

struct CardIcon: View {
    let color: Color
    var size: CGFloat = 18
    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .frame(width: size * 0.72, height: size)
    }
}

struct EventIcon: View {
    let type: MatchEventType
    var size: CGFloat = 20

    var body: some View {
        switch type {
        case .goal:
            Image(systemName: "soccerball").font(.system(size: size)).foregroundColor(.primary)
        case .opponentGoal:
            Image(systemName: "soccerball").font(.system(size: size)).foregroundColor(.secondary)
        case .ownGoal:
            Image(systemName: "soccerball").font(.system(size: size)).foregroundColor(.orange)
        case .yellow:
            CardIcon(color: Color(red: 0.98, green: 0.8, blue: 0.08), size: size)
        case .red:
            CardIcon(color: Color(red: 0.86, green: 0.15, blue: 0.15), size: size)
        case .sub:
            Image(systemName: "arrow.left.arrow.right").font(.system(size: size - 2)).foregroundColor(.cyan)
        }
    }
}

/// タイムラインの1行
struct EventRow: View {
    let team: Team
    let event: MatchEvent

    var body: some View {
        HStack(alignment: event.type == .sub ? .top : .center, spacing: 10) {
            Text(minuteLabel(event.minute))
                .font(.subheadline.bold())
                .foregroundColor(.secondary)
                .frame(width: 38, alignment: .leading)
            EventIcon(type: event.type)
                .frame(width: 26)
            Text(eventText(team, event))
                .font(.subheadline)
                .foregroundColor(event.type == .opponentGoal ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - 選手ボタン（背番号つき・片手で押せるサイズ）

struct PlayerPickButton: View {
    let player: Player
    var dim: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text("\(player.number)")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.white)
                Text(player.name)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(dim ? Color(.systemGray3) : Color.accentColor)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - イベント入力フロー（得点→アシスト／交代 OUT→IN など）

enum EventFlowKind: String, Identifiable {
    case goal, yellow, red, sub, ownGoal
    var id: String { rawValue }

    var firstTitle: String {
        switch self {
        case .goal:    return "得点したのは？"
        case .yellow:  return "警告を受けたのは？"
        case .red:     return "退場になったのは？"
        case .sub:     return "OUT（下がる選手）"
        case .ownGoal: return "オウンゴールしたのは？"
        }
    }
}

struct EventFlowSheet: View {
    let kind: EventFlowKind
    let team: Team
    let lineup: Lineup
    let minute: Int
    let onComplete: (MatchEvent) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var step = 0
    @State private var firstID: UUID?        // 得点者 / OUT の選手
    @State private var finished = false

    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 8)]

    private var sortedPlayers: [Player] { team.players.sorted { $0.number < $1.number } }

    /// 現在ピッチにいる選手。先発が未登録の試合は全選手を候補にする。
    /// 先発（スタメン）を登録している試合か。
    /// 登録していなければ、「いまピッチにいるのは誰か」は分からないので、
    /// ピッチ上／ベンチの区別はせず、いつでも全選手を候補にする。
    private var hasStarters: Bool { !lineup.assignments.isEmpty }

    private var onFieldIDs: Set<UUID> {
        onFieldNow(lineup: lineup, events: lineup.record?.events ?? [])
    }
    private var onField: [Player] {
        guard hasStarters else { return sortedPlayers }
        let ids = onFieldIDs
        return sortedPlayers.filter { ids.contains($0.id) }
    }
    private var offField: [Player] {
        guard hasStarters else { return [] }
        let ids = onFieldIDs
        return sortedPlayers.filter { !ids.contains($0.id) }
    }

    /// 先発を登録していない試合では「ピッチ上」の区別ができないので、ただ「選手」と出す
    private var onFieldTitle: String {
        hasStarters ? "ピッチ上" : "選手"
    }

    private var title: String {
        switch (kind, step) {
        case (.goal, 1): return "アシストは？"
        case (.sub, 1):  return "IN（入る選手）"
        default:         return kind.firstTitle
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if kind == .goal && step == 0 {
                        noneButton("不明 / 相手のオウンゴール") { chooseScorer(nil) }
                    }
                    if kind == .goal && step == 1 {
                        noneButton("アシストなし") { completeGoal(assist: nil) }
                    }

                    switch (kind, step) {
                    case (.sub, 1) where !hasStarters:
                        // 先発未登録：ピッチの内外が分からないので、OUTに選んだ選手以外の全員から選ぶ
                        section("選手", sortedPlayers.filter { $0.id != firstID }) { pickIn($0) }
                    case (.sub, 1):
                        // IN: ピッチ外の選手。ベンチ指定があればそれを先に出す
                        let bench = offField.filter { lineup.benchPlayerIDs.contains($0.id) }
                        let rest  = offField.filter { !lineup.benchPlayerIDs.contains($0.id) }
                        section(bench.isEmpty ? "ベンチ・控え" : "ベンチ", bench.isEmpty ? rest : bench) { pickIn($0) }
                        if !bench.isEmpty { section("その他", rest, dim: true) { pickIn($0) } }
                    case (.goal, 1):
                        section(onFieldTitle, onField.filter { $0.id != firstID }) { completeGoal(assist: $0.id) }
                        section("ベンチ・その他", offField, dim: true) { completeGoal(assist: $0.id) }
                    case (.goal, _):
                        section(onFieldTitle, onField) { chooseScorer($0.id) }
                        section("ベンチ・その他", offField, dim: true) { chooseScorer($0.id) }
                    case (.sub, _):
                        section(onFieldTitle, onField) { pickOut($0) }
                    default:
                        section(onFieldTitle, onField) { completeSingle($0.id) }
                        section("ベンチ・その他", offField, dim: true) { completeSingle($0.id) }
                    }
                }
                .padding(16)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { finished = true; dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .onDisappear {
            // アシスト選択を閉じても、得点そのものは残す（あとから直せる）
            if kind == .goal, step == 1, !finished {
                finished = true
                onComplete(MatchEvent(type: .goal, minute: minute, playerID: firstID))
            }
        }
    }

    // MARK: 部品

    @ViewBuilder
    private func section(_ title: String, _ players: [Player], dim: Bool = false,
                         onPick: @escaping (Player) -> Void) -> some View {
        if !players.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.caption).foregroundColor(.secondary)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(players) { p in
                        PlayerPickButton(player: p, dim: dim) { onPick(p) }
                    }
                }
            }
        }
    }

    private func noneButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color(.secondarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    // MARK: 動作

    private func finish(_ e: MatchEvent) {
        finished = true
        onComplete(e)
        dismiss()
    }

    private func completeSingle(_ id: UUID) {
        let type: MatchEventType = kind == .yellow ? .yellow : (kind == .red ? .red : .ownGoal)
        finish(MatchEvent(type: type, minute: minute, playerID: id))
    }

    private func chooseScorer(_ id: UUID?) {
        firstID = id
        step = 1
    }

    private func completeGoal(assist: UUID?) {
        finish(MatchEvent(type: .goal, minute: minute, playerID: firstID, assistPlayerID: assist))
    }

    private func pickOut(_ p: Player) {
        firstID = p.id
        step = 1
    }

    private func pickIn(_ p: Player) {
        finish(MatchEvent(type: .sub, minute: minute, playerOutID: firstID, playerInID: p.id))
    }
}

// MARK: - イベントの修正・削除

struct EventEditSheet: View {
    let team: Team
    @State var event: MatchEvent
    let onSave: (MatchEvent) -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var players: [Player] { team.players.sorted { $0.number < $1.number } }

    private func picker(_ title: String, _ selection: Binding<UUID?>, none: String) -> some View {
        Picker(title, selection: selection) {
            Text(none).tag(UUID?.none)
            ForEach(players) { p in
                Text("#\(p.number) \(p.name)").tag(UUID?.some(p.id))
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $event.minute, in: 0...150) {
                        HStack {
                            EventIcon(type: event.type)
                            Text(event.type.label)
                            Spacer()
                            Text(minuteLabel(event.minute)).bold()
                        }
                    }
                }

                Section("選手") {
                    switch event.type {
                    case .goal:
                        picker("得点者", $event.playerID, none: "不明 / 相手OG")
                        picker("アシスト", $event.assistPlayerID, none: "なし")
                    case .ownGoal, .yellow, .red:
                        picker("選手", $event.playerID, none: "不明")
                    case .sub:
                        picker("OUT", $event.playerOutID, none: "不明")
                        picker("IN", $event.playerInID, none: "不明")
                    case .opponentGoal:
                        Text("相手の得点です").foregroundColor(.secondary)
                    }
                }

                Section(event.type == .opponentGoal ? "メモ（相手の得点者など）" : "メモ（PK・FKなど）") {
                    TextField("任意", text: $event.note)
                }

                Section {
                    Button("このイベントを削除", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .navigationTitle("\(event.type.label)を修正")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(event)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}
