import SwiftUI

struct PlayerListView: View {
    @EnvironmentObject var store: AppStore
    let teamID: UUID

    @State private var editingPlayer: Player?
    @State private var editingStaff: StaffMember?
    @State private var showingNew = false
    @State private var showingNewStaff = false
    @State private var showingLineup = false
    @State private var showingHistory = false
    @State private var showingStats = false
    @State private var showRecordEntry = false
    @State private var recordingTarget: UUID?

    private var team: Team? {
        store.teams.first { $0.id == teamID }
    }

    var body: some View {
        ZStack {
            // 背景写真（TeamListView と共有）
            if let data = store.backgroundImageData, let img = UIImage(data: data) {
                BackgroundImageView(image: img,
                                    scale: store.backgroundScale,
                                    opacity: store.backgroundOpacity)
            }

            List {
                if let team, !team.players.isEmpty {
                    Section("登録選手 \(team.players.count)人") {
                        ForEach(team.players.sorted { $0.number < $1.number }) { player in
                            Button {
                                editingPlayer = player
                            } label: {
                                PlayerRow(player: player)
                            }
                            .foregroundColor(.primary)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.deletePlayer(id: player.id, from: teamID)
                                } label: {
                                    Label("削除", systemImage: "trash")
                                }
                            }
                        }
                    }
                } else {
                    ContentUnavailableView(
                        "選手がいません",
                        systemImage: "person.3",
                        description: Text("右上の＋から選手を登録しましょう")
                    )
                }

                if let team {
                    Section("スタッフ") {
                        if team.staff.isEmpty {
                            Text("スタッフ未登録")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .padding(.vertical, 2)
                        } else {
                            ForEach(team.staff) { member in
                                Button {
                                    editingStaff = member
                                } label: {
                                    StaffRow(member: member)
                                }
                                .foregroundColor(.primary)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        store.deleteStaff(id: member.id, from: teamID)
                                    } label: {
                                        Label("削除", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        Button {
                            showingNewStaff = true
                        } label: {
                            Label("スタッフを追加", systemImage: "plus")
                                .font(.subheadline)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(store.backgroundImageData != nil ? .hidden : .visible)
        }
        .navigationTitle(team?.name ?? "選手")
        // 画面下のボタン列。標準のツールバーだと文字が消えたり裏が透けたりするため自前で置く。
        // リストはこの列の上で止まるので、ボタンの裏に選手アイコンが回り込まない。
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                // 上段：見返すための入口
                HStack(spacing: 10) {
                    Button { showingHistory = true } label: {
                        BottomBarLabel(systemImage: "clock.arrow.circlepath", title: "履歴")
                    }
                    Button { showingStats = true } label: {
                        BottomBarLabel(systemImage: "chart.bar.xaxis", title: "成績")
                    }
                    Spacer(minLength: 0)
                }
                // 下段：いちばんよく使う操作（親指が届く位置）
                HStack(spacing: 10) {
                    Button { showRecordEntry = true } label: {
                        BottomActionLabel(systemImage: "square.and.pencil", title: "試合を記録", color: Color(red: 0.13, green: 0.65, blue: 0.33))
                    }
                    Button { showingLineup = true } label: {
                        BottomActionLabel(systemImage: "sportscourt.fill", title: "スタメンを組む", color: .accentColor)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 6)
            // ボタンの裏をリストが通って見えないよう、列そのものを不透明にする。
            // 背景写真を設定している場合だけは、写真を残すため薄い素材にする。
            .background {
                Group {
                    if store.backgroundImageData == nil {
                        Color(.systemGroupedBackground)
                    } else {
                        Rectangle().fill(.regularMaterial)
                    }
                }
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        showingNew = true
                    } label: {
                        Label("選手を追加", systemImage: "person.badge.plus")
                    }
                    Button {
                        showingNewStaff = true
                    } label: {
                        Label("スタッフを追加", systemImage: "person.bust")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingNew) {
            PlayerEditView(
                teamID: teamID,
                player: Player(name: "", number: nextNumber()),
                isNew: true
            )
        }
        .sheet(item: $editingPlayer) { player in
            PlayerEditView(teamID: teamID, player: player, isNew: false)
        }
        .sheet(isPresented: $showingNewStaff) {
            StaffEditView(teamID: teamID, staff: StaffMember(name: ""), isNew: true)
                .environmentObject(store)
        }
        .sheet(item: $editingStaff) { member in
            StaffEditView(teamID: teamID, staff: member, isNew: false)
                .environmentObject(store)
        }
        .sheet(isPresented: $showingLineup) {
            LineupSetupView(teamID: teamID, onStartRecording: { id in
                showingLineup = false
                startRecording(id)
            })
                .environmentObject(store)
        }
        .sheet(isPresented: $showingHistory) {
            HistorySheetWrapper(teamID: teamID)
                .environmentObject(store)
        }
        .sheet(isPresented: $showRecordEntry) {
            RecordEntrySheet(teamID: teamID) { id in
                showRecordEntry = false
                startRecording(id)
            }
            .environmentObject(store)
        }
        .navigationDestination(item: $recordingTarget) { id in
            MatchLiveInputView(teamID: teamID, lineupID: id)
        }
        .sheet(isPresented: $showingStats) {
            SeasonStatsSheet(teamID: teamID)
                .environmentObject(store)
        }
    }

    /// シートが閉じ終わってから、記録画面へ進む（閉じる途中で遷移すると失敗することがあるため）
    private func startRecording(_ id: UUID) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            recordingTarget = id
        }
    }

    private func nextNumber() -> Int {
        let used = Set(team?.players.map { $0.number } ?? [])
        for n in 1...99 where !used.contains(n) { return n }
        return 0
    }
}

struct HistorySheetWrapper: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    let teamID: UUID

    var body: some View {
        NavigationStack {
            if let team = store.teams.first(where: { $0.id == teamID }) {
                LineupHistoryView(team: team)
                    .environmentObject(store)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                        }
                    }
            }
        }
    }
}

struct StaffRow: View {
    let member: StaffMember

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color(.systemGray5))
                    .frame(width: 44, height: 44)
                if let data = member.photoData, let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable().scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(Circle())
                } else {
                    Image(systemName: member.role.icon)
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(member.name).font(.body)
                Text(member.role.rawValue)
                    .font(.caption).foregroundColor(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }
}

struct PlayerRow: View {
    let player: Player

    var body: some View {
        HStack(spacing: 12) {
            PlayerAvatar(player: player, size: 44, showCaptainBadge: true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(player.name).font(.body)
                    if player.isCaptain {
                        Text("C").font(.caption2).bold()
                            .foregroundColor(Color(red: 0.6, green: 0.45, blue: 0))
                    }
                    if player.isViceCaptain {
                        Text("副").font(.caption2).foregroundColor(.secondary)
                    }
                }
                let positions = player.preferredPositions.map { $0.displayName } + player.customPositions
                if !positions.isEmpty {
                    Text(positions.joined(separator: " "))
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            Spacer()

            Text("#\(player.number)")
                .font(.headline).foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}


/// 下のバー用の不透明なカプセル（裏が透けない）
struct BottomBarLabel: View {
    let systemImage: String
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
            Text(title).font(.subheadline).lineLimit(1)
        }
        .fixedSize()
        .foregroundColor(.primary)
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(Color(.systemBackground), in: Capsule())
        .overlay(Capsule().stroke(Color(.separator), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }
}


/// 下段の大きな操作ボタン
struct BottomActionLabel: View {
    let systemImage: String
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .fixedSize()
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .background(color, in: Capsule())
        .foregroundColor(.white)
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }
}
