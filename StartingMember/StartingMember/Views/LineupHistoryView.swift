import SwiftUI

struct LineupHistoryView: View {
    @EnvironmentObject var store: AppStore
    let team: Team

    @State private var detailLineupID: UUID?

    private var history: [Lineup] {
        team.lineupHistory.sorted { $0.date > $1.date }
    }

    var body: some View {
        Group {
            if history.isEmpty {
                ContentUnavailableView(
                    "履歴がありません",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("スタメンを保存すると、試合の履歴として残ります")
                )
            } else {
                List {
                    ForEach(history) { lineup in
                        Button {
                            detailLineupID = lineup.id
                        } label: {
                            LineupHistoryRow(lineup: lineup)
                        }
                        .foregroundColor(.primary)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.deleteLineup(id: lineup.id, from: team.id)
                            } label: {
                                Label("削除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("試合履歴")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $detailLineupID) { id in
            MatchDetailView(teamID: team.id, lineupID: id)
        }
    }
}

struct LineupHistoryRow: View {
    @EnvironmentObject var store: AppStore
    let lineup: Lineup

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            // 試合の写真があれば、そのうち1枚をサムネイルとして出す
            if let name = lineup.record?.thumbnailPhoto {
                MatchPhotoThumb(url: store.matchPhotoURL(name))
                    .frame(width: 64, height: 64)
            }
            content
        }
        .padding(.vertical, 4)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(formattedDate(lineup.date))
                    .font(.subheadline.bold())
                Spacer()
                Text(lineup.gameFormat.rawValue + "  " + lineup.formation.name)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color(.systemGray5))
                    .clipShape(Capsule())
            }
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    if let c = lineup.record?.competition, !c.isEmpty {
                        Text(c)
                            .font(.caption.bold())
                            .foregroundColor(.accentColor)
                    }
                    if !lineup.opponentName.isEmpty {
                        Text("vs \(lineup.opponentName)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Text("配置済み \(lineup.assignments.count)人")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if let r = lineup.record, r.isPlayed {
                    Text("\(r.scoreFor) - \(r.scoreAgainst)")
                        .font(.subheadline.bold())
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(r.result > 0 ? Color.green : (r.result < 0 ? Color.red : Color.gray))
                        .clipShape(Capsule())
                }
            }
        }
    }

    private func formattedDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日（E）"
        return f.string(from: date)
    }
}
