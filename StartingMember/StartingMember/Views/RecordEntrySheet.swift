import SwiftUI

/// 「試合を記録」の入口。
/// - 結果をまだ入れていない保存済みの試合があれば、1タップで記録を始められる
/// - なければ（または別の試合なら）、相手と日付だけ入れて、すぐ記録を始められる
///   （スタメンは組まなくてよい。出場時間は「不明」になるが、得点・交代などは残る）
struct RecordEntrySheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let teamID: UUID
    /// 記録を始める試合のIDを渡す（呼び出し側が、画面を閉じて記録画面へ進める）
    let onStart: (UUID) -> Void

    @State private var opponent = ""
    @State private var date = Date()
    @AppStorage("quickRecordFormat") private var formatRaw = GameFormat.eleven.rawValue

    private static let formats: [GameFormat] = [.eleven, .eight, .seven, .five]

    private var team: Team? { store.teams.first { $0.id == teamID } }

    private var format: GameFormat {
        GameFormat.allCases.first { $0.rawValue == formatRaw } ?? .eleven
    }

    /// 結果をまだ入れていない、近い日付の試合（直近1か月前〜未来）。近い順に最大3つ。
    private var pending: [Lineup] {
        guard let team else { return [] }
        let now = Date()
        let from = Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now
        return team.lineupHistory
            .filter { l in
                (l.record?.isPlayed != true) && l.date >= from
            }
            .sorted { abs($0.date.timeIntervalSince(now)) < abs($1.date.timeIntervalSince(now)) }
            .prefix(3)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            List {
                if !pending.isEmpty {
                    Section {
                        ForEach(pending) { l in
                            Button {
                                onStart(l.id)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(l.opponentName.isEmpty ? "（対戦相手未設定）" : "vs \(l.opponentName)")
                                            .foregroundColor(.primary)
                                        Text(Self.relativeDate(l.date) + "  " + l.gameFormat.rawValue)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Label("記録する", systemImage: "square.and.pencil")
                                        .font(.subheadline.bold())
                                }
                            }
                        }
                    } header: {
                        Text("保存済みの試合から")
                    } footer: {
                        Text("スタメンを組んで保存した試合のうち、結果をまだ入れていないものです。")
                    }
                }

                Section {
                    TextField("対戦相手（任意）", text: $opponent)
                    DatePicker("試合日", selection: $date, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "ja_JP"))
                    Picker("試合形式", selection: $formatRaw) {
                        ForEach(Self.formats, id: \.rawValue) { f in
                            Text(f.rawValue).tag(f.rawValue)
                        }
                    }
                    Button {
                        start()
                    } label: {
                        Label("この試合の記録を始める", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                } header: {
                    Text(pending.isEmpty ? "試合を記録する" : "新しい試合を記録する")
                } footer: {
                    Text("スタメンは組まなくても始められます。その場合、選手の出場時間は「不明」になります（得点・交代・警告などは、ふつうに残ります）。あとから、履歴の試合の「…」→「スタメンを開く」で、スタメンを足せます。")
                }
            }
            .navigationTitle("試合を記録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func start() {
        let formation = FormationPresets.presets(for: format).first
            ?? FormationPresets.autoFormation(playerCount: format.defaultPlayerCount)
        var lineup = Lineup(
            opponentName: opponent.trimmingCharacters(in: .whitespaces),
            gameFormat: format,
            formation: formation
        )
        lineup.date = date
        store.saveLineup(lineup, to: teamID)
        onStart(lineup.id)
    }

    private static func relativeDate(_ d: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: d)).day ?? 0
        switch days {
        case 0:  return "今日"
        case -1: return "昨日"
        case 1:  return "明日"
        default:
            let f = DateFormatter()
            f.locale = Locale(identifier: "ja_JP")
            f.dateFormat = "M月d日（E）"
            return f.string(from: d)
        }
    }
}
