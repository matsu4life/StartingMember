import SwiftUI
import PhotosUI

/// 試合1つ分のアーカイブ表示。ここから記録の追加・修正、コメントや写真の追加ができる。
struct MatchDetailView: View {
    @EnvironmentObject var store: AppStore

    let teamID: UUID
    let lineupID: UUID

    @State private var showInfoEditor = false
    @State private var showExport = false
    @State private var showCommentEditor = false
    @State private var showEditor = false
    @State private var editingEvent: MatchEvent?
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var viewerIndex: PhotoIndex?

    struct PhotoIndex: Identifiable { let id: Int }

    private var team: Team? { store.teams.first { $0.id == teamID } }
    private var lineup: Lineup? { store.lineup(id: lineupID, in: teamID) }

    var body: some View {
        Group {
            if let team, let lineup {
                content(team: team, lineup: lineup)
            } else {
                ContentUnavailableView("試合が見つかりません", systemImage: "questionmark.folder")
            }
        }
        .navigationTitle(lineup.map { $0.opponentName.isEmpty ? "試合" : "vs \($0.opponentName)" } ?? "試合")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { showInfoEditor = true } label: {
                        Label("試合情報を編集", systemImage: "slider.horizontal.3")
                    }
                    Button { showEditor = true } label: {
                        Label("スタメンを開く", systemImage: "sportscourt")
                    }
                    Button { showExport = true } label: {
                        Label("AIに渡す（書き出し）", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .navigationDestination(isPresented: $showEditor) {
            if let team, let l = lineup {
                LineupEditorView(team: team, formation: l.formation,
                                 customPlayerCount: l.customPlayerCount, recalledLineup: l)
            }
        }
        .sheet(isPresented: $showInfoEditor) {
            if let lineup {
                MatchInfoEditSheet(teamID: teamID, lineup: lineup)
            }
        }
        .sheet(isPresented: $showExport) {
            if let team, let lineup {
                ExportSheet(
                    title: "試合を書き出す",
                    kind: .markdown,
                    fileBaseName: "試合記録"
                ) { mode in
                    matchMarkdown(team: team, lineup: lineup, mode: mode)
                }
            }
        }
        .sheet(isPresented: $showCommentEditor) {
            CommentEditSheet(initial: lineup?.record?.comment ?? "") { text in
                store.updateRecord(lineupID: lineupID, in: teamID) { $0.comment = text }
            }
        }
        .sheet(item: $editingEvent) { ev in
            if let team {
                EventEditSheet(
                    team: team, event: ev,
                    onSave: { updated in
                        store.updateRecord(lineupID: lineupID, in: teamID) { r in
                            if let i = r.events.firstIndex(where: { $0.id == updated.id }) { r.events[i] = updated }
                        }
                    },
                    onDelete: {
                        store.updateRecord(lineupID: lineupID, in: teamID) { r in
                            r.events.removeAll { $0.id == ev.id }
                        }
                    }
                )
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraView { image in addPhotos([image]) }
                .ignoresSafeArea()
        }
        .fullScreenCover(item: $viewerIndex) { idx in
            MatchPhotoViewer(teamID: teamID, lineupID: lineupID, start: idx.id)
                .environmentObject(store)
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var images: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) { images.append(img) }
                }
                photoItems = []
                addPhotos(images)
            }
        }
    }

    private func addPhotos(_ images: [UIImage]) {
        let names = images.compactMap { store.addMatchPhoto($0) }
        guard !names.isEmpty else { return }
        store.updateRecord(lineupID: lineupID, in: teamID) { $0.photoFiles.append(contentsOf: names) }
    }

    // MARK: - 本体

    @ViewBuilder
    private func content(team: Team, lineup: Lineup) -> some View {
        let record = lineup.record
        List {
            Section {
                header(team: team, lineup: lineup)
                NavigationLink {
                    MatchLiveInputView(teamID: teamID, lineupID: lineupID)
                } label: {
                    Label(record == nil ? "試合を記録する" : "記録を追加・修正する", systemImage: "square.and.pencil")
                        .font(.headline)
                }
            }

            if let record {
                Section("経過") {
                    if record.events.isEmpty {
                        Text("イベントの記録はありません").foregroundColor(.secondary)
                    } else {
                        ForEach(record.sortedEvents) { e in
                            Button { editingEvent = e } label: { EventRow(team: team, event: e) }
                                .buttonStyle(.plain)
                        }
                    }
                }

                if record.hasAnyStat {
                    Section("スタッツ") {
                        ForEach(StatType.allCases.filter {
                            record.stat($0, mine: true) > 0 || record.stat($0, mine: false) > 0
                        }, id: \.self) { t in
                            StatCompareRow(label: t.label,
                                           mine: record.stat(t, mine: true),
                                           theirs: record.stat(t, mine: false))
                        }
                    }
                }

                Section("出場メンバー") {
                    participants(team: team, lineup: lineup)
                }
            }

            Section("コメント") {
                let comment = record?.comment ?? ""
                Button { showCommentEditor = true } label: {
                    Text(comment.isEmpty ? "タップして試合の感想や振り返りを書く" : comment)
                        .foregroundColor(comment.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }

            Section("写真") {
                photoGrid(photos: record?.photoFiles ?? [])
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: ヘッダー

    private func header(team: Team, lineup: Lineup) -> some View {
        let r = lineup.record
        let played = r?.isPlayed == true
        let meta = [
            r?.kind.label,
            (r?.venue.isEmpty == false) ? r?.venue : nil,
            (r?.weather.isEmpty == false) ? r?.weather : nil,
            r.map { "\($0.periodMinutes)分×\($0.periodCount)本" },
            "\(lineup.formation.name)  \(lineup.gameFormat.rawValue)",
        ].compactMap { $0 }.joined(separator: " ・ ")

        return VStack(spacing: 8) {
            if let name = r?.competition, !name.isEmpty {
                Text(name).font(.subheadline.bold())
            }
            Text(Self.dateString(lineup.date)).font(.footnote).foregroundColor(.secondary)
            HStack {
                Text(team.name).font(.subheadline).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Text(played ? "\(r!.scoreFor) - \(r!.scoreAgainst)" : "- - -")
                    .font(.system(size: 40, weight: .bold))
                    .monospacedDigit()
                Text(lineup.opponentName.isEmpty ? "相手" : lineup.opponentName)
                    .font(.subheadline).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            if played, let r {
                let (text, color): (String, Color) = r.result > 0 ? ("勝ち", .green)
                    : (r.result < 0 ? ("負け", .red) : ("引き分け", .gray))
                Text(text)
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 12).padding(.vertical, 3)
                    .background(color)
                    .clipShape(Capsule())
            }
            Text(meta).font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    static func dateString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日（E）"
        return f.string(from: date)
    }

    // MARK: 出場メンバー

    @ViewBuilder
    private func participants(team: Team, lineup: Lineup) -> some View {
        let matchMinutes = lineup.record?.matchMinutes ?? lineup.gameFormat.defaultMatchMinutes
        let lines = playerLines(of: lineup).values.sorted { a, b in
            if a.started != b.started { return a.started }
            let na = team.players.first { $0.id == a.playerID }?.number ?? 999
            let nb = team.players.first { $0.id == b.playerID }?.number ?? 999
            return na < nb
        }
        if lines.isEmpty {
            Text("スタメンが未設定です").foregroundColor(.secondary)
        } else {
            ForEach(lines, id: \.playerID) { l in
                HStack(spacing: 6) {
                    Text(l.started ? "先発" : "途中")
                        .font(.caption2)
                        .foregroundColor(l.started ? .secondary : .cyan)
                        .frame(width: 34, alignment: .leading)
                    Text(playerLabel(team, l.playerID)).font(.subheadline)
                    Spacer()
                    if l.goals > 0 {
                        Image(systemName: "soccerball").font(.caption)
                        if l.goals > 1 { Text("×\(l.goals)").font(.caption2) }
                    }
                    if l.assists > 0 {
                        Image(systemName: "figure.soccer").font(.caption).foregroundColor(.green)
                        if l.assists > 1 { Text("×\(l.assists)").font(.caption2).foregroundColor(.green) }
                    }
                    if l.yellows > 0 { CardIcon(color: Color(red: 0.98, green: 0.8, blue: 0.08), size: 14) }
                    if l.reds > 0 { CardIcon(color: Color(red: 0.86, green: 0.15, blue: 0.15), size: 14) }
                    Text(timing(l, matchMinutes: matchMinutes))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .frame(minWidth: 70, alignment: .trailing)
                }
            }
        }
    }

    private func timing(_ l: PlayerMatchLine, matchMinutes: Int) -> String {
        if !l.timeKnown { return "時間不明" }
        var parts: [String] = []
        if !l.started, let i = l.minuteIn { parts.append("\(i)' IN") }
        if let o = l.minuteOut { parts.append("\(o)' OUT") }
        return parts.isEmpty ? "\(l.minutesPlayed(matchMinutes: matchMinutes))分" : parts.joined(separator: " ")
    }

    // MARK: 写真

    private func photoGrid(photos: [String]) -> some View {
        let cols = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
        return VStack(spacing: 10) {
            if !photos.isEmpty {
                LazyVGrid(columns: cols, spacing: 6) {
                    ForEach(Array(photos.enumerated()), id: \.element) { idx, name in
                        MatchPhotoThumb(url: store.matchPhotoURL(name))
                            .overlay(alignment: .bottomLeading) {
                                if name == lineup?.record?.thumbnailPhoto {
                                    Label("サムネ", systemImage: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 6).padding(.vertical, 3)
                                        .background(Color.accentColor, in: Capsule())
                                        .padding(5)
                                }
                            }
                            .onTapGesture { viewerIndex = PhotoIndex(id: idx) }
                    }
                }
            }
            HStack(spacing: 12) {
                PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                    Label("写真を選ぶ", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: {
                        Label("撮影", systemImage: "camera").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - スタッツ比較

private struct StatCompareRow: View {
    let label: String
    let mine: Int
    let theirs: Int

    var body: some View {
        let total = max(1, mine + theirs)
        VStack(spacing: 4) {
            HStack {
                Text("\(mine)").font(.headline)
                Spacer()
                Text(label).font(.caption).foregroundColor(.secondary)
                Spacer()
                Text("\(theirs)").font(.headline)
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Rectangle().fill(Color.accentColor)
                        .frame(width: max(0, geo.size.width * CGFloat(mine) / CGFloat(total) - 1))
                    Rectangle().fill(Color(.systemGray3))
                }
                .clipShape(Capsule())
            }
            .frame(height: 6)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 写真

struct MatchPhotoThumb: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Color(.systemGray5)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .task(id: url) {
                let u = url
                image = await Task.detached {
                    UIImage(contentsOfFile: u.path)?.preparingThumbnail(of: CGSize(width: 300, height: 300))
                }.value
            }
    }
}

struct MatchPhotoViewer: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let teamID: UUID
    let lineupID: UUID
    @State var start: Int
    @State private var confirmDelete = false
    @State private var editImage: UIImage?
    @State private var markupImage: UIImage?

    private var record: MatchRecord? { store.lineup(id: lineupID, in: teamID)?.record }
    private var names: [String] { record?.photoFiles ?? [] }
    private var currentName: String? { names.indices.contains(start) ? names[start] : nil }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $start) {
                ForEach(Array(names.enumerated()), id: \.element) { idx, name in
                    if let img = UIImage(contentsOfFile: store.matchPhotoURL(name).path) {
                        ZoomableImage(image: img).tag(idx)
                    } else {
                        Image(systemName: "photo").foregroundColor(.gray).tag(idx)
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(16)
            }
        }
        .overlay(alignment: .bottom) {
            if let name = currentName {
                let isThumb = record?.thumbnailPhoto == name
                VStack(spacing: 10) {
                    if names.count > 1 {
                        Text("\(start + 1) / \(names.count)")
                            .font(.footnote)
                            .foregroundColor(.white.opacity(0.7))
                    }
                    // 1段目：一覧のサムネイル
                    if isThumb {
                        // すでにサムネイル：押せないボタンではなく、読みやすい表示にする
                        Label("サムネ設定中", systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.white.opacity(0.16), in: Capsule())
                    } else {
                        Button {
                            store.updateRecord(lineupID: lineupID, in: teamID) { $0.coverPhoto = name }
                        } label: {
                            Label("サムネにする", systemImage: "photo.badge.checkmark")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    // 2段目：編集・書き込み・削除
                    HStack(spacing: 10) {
                        Button {
                            editImage = UIImage(contentsOfFile: store.matchPhotoURL(name).path)
                        } label: {
                            Label("編集", systemImage: "crop.rotate").lineLimit(1).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)

                        Button {
                            markupImage = UIImage(contentsOfFile: store.matchPhotoURL(name).path)
                        } label: {
                            Label("書き込み", systemImage: "pencil.tip").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)

                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("削除", systemImage: "trash").lineLimit(1).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.65))
            }
        }
        .confirmationDialog("この写真を削除しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("削除", role: .destructive) { deleteCurrent() }
        }
        .fullScreenCover(isPresented: Binding(get: { markupImage != nil }, set: { if !$0 { markupImage = nil } })) {
            if let img = markupImage, let name = currentName {
                MatchPhotoMarkupSheet(image: img) { marked in
                    store.replaceMatchPhoto(old: name, with: marked, lineupID: lineupID, in: teamID)
                }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { editImage != nil }, set: { if !$0 { editImage = nil } })) {
            if let img = editImage, let name = currentName {
                MatchPhotoEditSheet(image: img) { edited in
                    store.replaceMatchPhoto(old: name, with: edited, lineupID: lineupID, in: teamID)
                }
            }
        }
    }

    private func deleteCurrent() {
        guard let name = currentName else { return }
        let wasLast = names.count <= 1
        store.deleteMatchPhoto(name)
        store.updateRecord(lineupID: lineupID, in: teamID) {
            $0.photoFiles.removeAll { $0 == name }
            if $0.coverPhoto == name { $0.coverPhoto = nil }
        }
        if wasLast {
            dismiss()
        } else {
            start = min(start, names.count - 1)
        }
    }
}

// MARK: - コメント編集

struct CommentEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var text: String
    let onSave: (String) -> Void

    init(initial: String, onSave: @escaping (String) -> Void) {
        _text = State(initialValue: initial)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .padding(12)
                .navigationTitle("コメント")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            onSave(text.trimmingCharacters(in: .whitespacesAndNewlines))
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 試合情報の編集

struct MatchInfoEditSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let teamID: UUID
    let lineup: Lineup

    @State private var kind: MatchKind
    @State private var competition: String
    @State private var venue: String
    @State private var weather: String
    @State private var periodMinutes: Int
    @State private var periods: Int
    @State private var manualScore: Bool
    @State private var scoreFor: Int
    @State private var scoreAgainst: Int

    private static let weathers = ["晴れ", "曇り", "雨", "雪", "強風"]
    private static let lengthPresets: [(label: String, minutes: Int, periods: Int)] = [
        ("45分×2", 45, 2), ("40分×2", 40, 2), ("35分×2", 35, 2), ("30分×2", 30, 2),
        ("25分×2", 25, 2), ("20分×2", 20, 2), ("15分×2", 15, 2),
        ("20分×1", 20, 1), ("30分×1", 30, 1), ("15分×3", 15, 3), ("10分×4", 10, 4),
    ]

    init(teamID: UUID, lineup: Lineup) {
        self.teamID = teamID
        self.lineup = lineup
        let r = lineup.record
        _kind = State(initialValue: r?.kind ?? .league)
        _competition = State(initialValue: r?.competition ?? "")
        _venue = State(initialValue: r?.venue ?? "")
        _weather = State(initialValue: r?.weather ?? "")
        let fallback = MatchRecord(matchMinutes: lineup.gameFormat.defaultMatchMinutes)
        _periodMinutes = State(initialValue: (r ?? fallback).periodMinutes)
        _periods = State(initialValue: (r ?? fallback).periodCount)
        _manualScore = State(initialValue: r?.scoreForOverride != nil || r?.scoreAgainstOverride != nil)
        _scoreFor = State(initialValue: r?.scoreFor ?? 0)
        _scoreAgainst = State(initialValue: r?.scoreAgainst ?? 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("区分", selection: $kind) {
                        ForEach(MatchKind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("大会・試合名（任意）例：紅白戦", text: $competition)
                } header: {
                    Text("区分")
                } footer: {
                    Text("区分はシーズン成績の絞り込みに、大会・試合名は表示に使います。")
                }
                Section("会場・天候") {
                    TextField("会場", text: $venue)
                    TextField("天候", text: $weather)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(Self.weathers, id: \.self) { w in
                                Button(w) { weather = w }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(Self.lengthPresets, id: \.label) { preset in
                                Button(preset.label) {
                                    periodMinutes = preset.minutes
                                    periods = preset.periods
                                }
                                .buttonStyle(.bordered)
                                .tint(periodMinutes == preset.minutes && periods == preset.periods ? .accentColor : .gray)
                            }
                        }
                    }
                    Stepper(value: $periodMinutes, in: 1...60) { Text("1本の長さ  \(periodMinutes)分") }
                    Stepper(value: $periods, in: 1...4) { Text("本数  \(periods)本") }
                } header: {
                    Text("試合時間")
                } footer: {
                    Text("合計 \(periodMinutes * periods)分。時計の切り替えボタンと、出場時間の計算に使います。20分1本や15分×3本などの変則的な試合も設定できます。")
                }
                Section {
                    Toggle("スコアを直接入力する", isOn: $manualScore)
                    if manualScore {
                        Stepper("自チーム  \(scoreFor)", value: $scoreFor, in: 0...99)
                        Stepper("相手  \(scoreAgainst)", value: $scoreAgainst, in: 0...99)
                    }
                } footer: {
                    Text("得点を1つずつ記録していない過去の試合向けです")
                }
            }
            .navigationTitle("試合情報")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.updateRecord(lineupID: lineup.id, in: teamID,
                                           defaultMatchMinutes: periodMinutes * periods) { r in
                            r.kind = kind
                            r.competition = competition.trimmingCharacters(in: .whitespaces)
                            r.venue = venue.trimmingCharacters(in: .whitespaces)
                            r.weather = weather.trimmingCharacters(in: .whitespaces)
                            r.setLength(periodMinutes: periodMinutes, periods: periods)
                            r.scoreForOverride = manualScore ? scoreFor : nil
                            r.scoreAgainstOverride = manualScore ? scoreAgainst : nil
                        }
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}
