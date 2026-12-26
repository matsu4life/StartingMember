import SwiftUI

/// 試合を見ながら記録するための入力画面。
/// 大きなボタン＋数タップで入力でき、変更はそのつど自動保存される。
struct MatchLiveInputView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let teamID: UUID
    let lineupID: UUID

    @State private var tab = 0

    // 試合時計。使わなくても記録は付けられる（その場合は直前のイベントの分を引き継ぐ）
    @State private var clockStart: Date? = nil      // nil = 停止中
    @State private var accumulated: TimeInterval = 0
    @State private var clockUsed = false
    @State private var period = 0                   // 何本目か（0始まり）
    @State private var showLengthEditor = false
    @State private var showClockSet = false
    @State private var clockMinutesText = ""

    @State private var flow: EventFlowKind?
    @State private var flowMinute = 0          // ボタンを押した瞬間の分（選手選びに時間がかかってもずれない）
    @State private var editing: MatchEvent?
    @State private var toast: ToastState?

    struct ToastState: Equatable {
        let eventID: UUID
        let text: String
    }

    private var team: Team? { store.teams.first { $0.id == teamID } }
    private var lineup: Lineup? { store.lineup(id: lineupID, in: teamID) }
    private var record: MatchRecord? { lineup?.record }

    private func elapsed(at now: Date) -> TimeInterval {
        accumulated + (clockStart.map { now.timeIntervalSince($0) } ?? 0)
    }

    /// 新しいイベントに入れる「分」。時計を使っていれば時計から、使っていなければ直前のイベントの分。
    private func currentMinute() -> Int {
        if clockUsed { return Int(elapsed(at: Date())) / 60 + 1 }
        return record?.events.last?.minute ?? 0
    }

    var body: some View {
        Group {
            if let team, let lineup {
                VStack(spacing: 0) {
                    scoreHeader(team: team, lineup: lineup)
                    Picker("", selection: $tab) {
                        Text("記録").tag(0)
                        Text("スタッツ").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    if tab == 0 {
                        recordTab(team: team, lineup: lineup)
                    } else {
                        statsTab(lineup: lineup)
                    }
                }
                .overlay(alignment: .bottom) { toastView }
                .sheet(item: $flow) { kind in
                    EventFlowSheet(kind: kind, team: team, lineup: lineup, minute: flowMinute) { event in
                        add(event, team: team)
                    }
                }
                .sheet(item: $editing) { ev in
                    EventEditSheet(
                        team: team,
                        event: ev,
                        onSave: { updated in
                            store.updateRecord(lineupID: lineupID, in: teamID) { r in
                                if let i = r.events.firstIndex(where: { $0.id == updated.id }) {
                                    r.events[i] = updated
                                }
                            }
                        },
                        onDelete: {
                            store.updateRecord(lineupID: lineupID, in: teamID) { r in
                                r.events.removeAll { $0.id == ev.id }
                            }
                        }
                    )
                }
            } else {
                ContentUnavailableView("試合が見つかりません", systemImage: "questionmark.folder")
            }
        }
        .navigationTitle(lineup.map { $0.opponentName.isEmpty ? "試合を記録" : "vs \($0.opponentName)" } ?? "試合を記録")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完了") { dismiss() }
            }
        }
        // 試合中は画面を消さない
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(isPresented: $showLengthEditor) {
            if let lineup { MatchInfoEditSheet(teamID: teamID, lineup: lineup) }
        }
        .alert("時計を合わせる", isPresented: $showClockSet) {
            TextField("分", text: $clockMinutesText).keyboardType(.numberPad)
            Button("OK") {
                if let m = Int(clockMinutesText.trimmingCharacters(in: .whitespaces)) {
                    clockUsed = true
                    accumulated = TimeInterval(max(0, m) * 60)
                    if clockStart != nil { clockStart = Date() }
                }
            }
            Button("キャンセル", role: .cancel) {}
        }
    }

    // MARK: - スコア

    private func scoreHeader(team: Team, lineup: Lineup) -> some View {
        let r = lineup.record
        return HStack {
            Text(team.name)
                .font(.subheadline)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text("\(r?.scoreFor ?? 0) - \(r?.scoreAgainst ?? 0)")
                .font(.system(size: 38, weight: .bold))
                .monospacedDigit()
                .padding(.horizontal, 12)
            Text(lineup.opponentName.isEmpty ? "相手" : lineup.opponentName)
                .font(.subheadline)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
    }

    // MARK: - 記録タブ

    private func recordTab(team: Team, lineup: Lineup) -> some View {
        let events = Array((lineup.record?.sortedEvents ?? []).reversed())
        return ScrollView {
            VStack(spacing: 12) {
                clockCard(record: lineup.record, format: lineup.gameFormat)

                HStack(spacing: 10) {
                    ActionButton(title: "得点", systemImage: "soccerball", color: .green, height: 84, fontSize: 22) {
                        startFlow(.goal)
                    }
                    ActionButton(title: "失点", systemImage: "soccerball", color: Color(.systemGray), height: 84, fontSize: 18) {
                        add(MatchEvent(type: .opponentGoal, minute: currentMinute()), team: team)
                    }
                    .frame(width: 124)
                }

                HStack(spacing: 10) {
                    ActionButton(title: "警告", card: Color(red: 0.98, green: 0.8, blue: 0.08)) { startFlow(.yellow) }
                    ActionButton(title: "退場", card: Color(red: 0.86, green: 0.15, blue: 0.15)) { startFlow(.red) }
                    ActionButton(title: "交代", systemImage: "arrow.left.arrow.right", color: Color(.systemGray2)) { startFlow(.sub) }
                }

                HStack {
                    Spacer()
                    Button("オウンゴール（自チーム）") { startFlow(.ownGoal) }
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("経過").font(.footnote).foregroundColor(.secondary)
                    if events.isEmpty {
                        Text("まだ記録がありません\n上のボタンから付けていきましょう")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                    } else {
                        ForEach(events) { e in
                            Button { editing = e } label: { EventRow(team: team, event: e) }
                                .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            }
            .padding(16)
            .padding(.bottom, 60)   // トースト分
        }
    }

    private func clockCard(record: MatchRecord?, format: GameFormat) -> some View {
        let count = record?.periodCount ?? 2
        let perMinutes = record?.periodMinutes ?? (format.defaultMatchMinutes / 2)
        let draft = record ?? MatchRecord(matchMinutes: format.defaultMatchMinutes)
        let p = min(period, count - 1)
        let nextName = p + 1 < count ? draft.periodName(p + 1) : nil

        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                        let sec = Int(elapsed(at: ctx.date))
                        Text(String(format: "%02d:%02d", sec / 60, sec % 60))
                            .font(.system(size: 34, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(clockStart == nil ? .secondary : .primary)
                    }
                    .onTapGesture {
                        clockMinutesText = "\(Int(elapsed(at: Date())) / 60)"
                        showClockSet = true
                    }
                    // 試合時間の設定（タップで変更）
                    Button { showLengthEditor = true } label: {
                        Text("\(draft.periodName(p)) ・ \(perMinutes)分×\(count)本")
                            .font(.caption)
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button {
                    toggleClock()
                } label: {
                    Label(clockStart != nil ? "停止" : (clockUsed ? "再開" : "開始"),
                          systemImage: clockStart != nil ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                if let nextName {
                    Button(nextName) { startPeriod(p + 1, minutes: perMinutes) }
                        .buttonStyle(.bordered)
                }
            }
            if !clockUsed {
                Text("時計を使うと「何分」が自動で入ります。使わなくても記録できます。")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func toggleClock() {
        clockUsed = true
        if let start = clockStart {
            accumulated += Date().timeIntervalSince(start)
            clockStart = nil
        } else {
            clockStart = Date()
        }
    }

    /// 次の本（後半・2本目…）の開始位置へ時計を進めて動かす
    private func startPeriod(_ index: Int, minutes: Int) {
        clockUsed = true
        period = index
        accumulated = TimeInterval(index * minutes * 60)
        clockStart = Date()
    }

    // MARK: - スタッツタブ

    private func statsTab(lineup: Lineup) -> some View {
        let r = lineup.record
        return ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Text(team?.name ?? "").frame(maxWidth: .infinity)
                    Spacer().frame(width: 84)
                    Text(lineup.opponentName.isEmpty ? "相手" : lineup.opponentName).frame(maxWidth: .infinity)
                }
                .font(.footnote)
                .foregroundColor(.secondary)

                ForEach(StatType.allCases, id: \.self) { t in
                    HStack {
                        counter(r?.stat(t, mine: true) ?? 0) { delta in change(t, mine: true, delta: delta) }
                        Text(t.label)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(width: 84)
                        counter(r?.stat(t, mine: false) ?? 0) { delta in change(t, mine: false, delta: delta) }
                    }
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(16)
        }
    }

    private func counter(_ value: Int, _ change: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            Button { change(-1) } label: {
                Image(systemName: "minus.circle").font(.system(size: 26))
            }
            .disabled(value == 0)
            .foregroundColor(.secondary)
            Text("\(value)")
                .font(.system(size: 22, weight: .bold))
                .monospacedDigit()
                .frame(minWidth: 30)
            Button { change(1) } label: {
                Image(systemName: "plus.circle.fill").font(.system(size: 30))
                    .foregroundColor(.accentColor)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    /// 押した瞬間の表示値ではなく「現在値」に対して増減する（連打で取りこぼさない）
    private func change(_ t: StatType, mine: Bool, delta: Int) {
        store.updateRecord(lineupID: lineupID, in: teamID) { r in
            r.setStat(t, mine: mine, value: r.stat(t, mine: mine) + delta)
        }
    }

    // MARK: - イベント追加・取り消し

    private func startFlow(_ kind: EventFlowKind) {
        flowMinute = currentMinute()
        flow = kind
    }

    private func add(_ event: MatchEvent, team: Team) {
        store.updateRecord(lineupID: lineupID, in: teamID) { $0.events.append(event) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        let state = ToastState(
            eventID: event.id,
            text: "\(minuteLabel(event.minute))  \(event.type.label)を記録しました"
        )
        toast = state
        Task {
            try? await Task.sleep(for: .seconds(4))
            if toast == state { toast = nil }
        }
    }

    private func undo(_ state: ToastState) {
        store.updateRecord(lineupID: lineupID, in: teamID) { r in
            r.events.removeAll { $0.id == state.eventID }
        }
        toast = nil
    }

    @ViewBuilder
    private var toastView: some View {
        if let t = toast {
            HStack {
                Text(t.text).font(.subheadline).foregroundColor(.white)
                Spacer()
                Button("取り消す") { undo(t) }
                    .font(.subheadline.bold())
                    .foregroundColor(.yellow)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.darkGray).opacity(0.96))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - 大きな操作ボタン

private struct ActionButton: View {
    let title: String
    var systemImage: String? = nil
    var card: Color? = nil
    var color: Color = Color(.systemGray)
    var height: CGFloat = 68
    var fontSize: CGFloat = 16
    let action: () -> Void

    init(title: String, systemImage: String, color: Color,
         height: CGFloat = 68, fontSize: CGFloat = 16, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.color = color
        self.height = height
        self.fontSize = fontSize
        self.action = action
    }

    /// カード（警告・退場）用
    init(title: String, card: Color, action: @escaping () -> Void) {
        self.title = title
        self.card = card
        self.color = Color(.systemGray2)
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                if let card {
                    CardIcon(color: card, size: 22)
                } else if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 26))
                }
                Text(title).font(.system(size: fontSize, weight: .bold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
