import Foundation
import SwiftUI
import Combine

// アプリ全体のデータを管理するクラス
// 端末内（UserDefaults）にのみ保存。外部送信なし。
@MainActor
class AppStore: ObservableObject {

    @Published var teams: [Team] = []
    @Published var selectedTeamID: UUID?
    @Published var backgroundImageData: Data? = nil
    @Published var backgroundOpacity: Double = 1.0   // 画像自体の透明度 (0=透明 / 1=不透明)
    @Published var backgroundScale: Double  = 1.0   // 画像の拡大率

    var selectedTeam: Team? {
        teams.first { $0.id == selectedTeamID }
    }

    // 端末内のファイルに保存（写真を含むため UserDefaults は使わない）
    private var saveURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("teams.json")
    }

    private var bgURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("background.jpg")
    }

    init() {
        load()
        loadBackground()
        if teams.isEmpty {
            // 初回起動時にサンプルチームを作成
            let sample = Team(name: "マイチーム")
            teams.append(sample)
            selectedTeamID = sample.id
            save()
        } else {
            selectedTeamID = teams.first?.id
        }
    }

    // MARK: - 背景写真

    func setBackground(_ image: UIImage) {
        let data = image.jpegData(compressionQuality: 0.85)
        backgroundImageData = data
        try? data?.write(to: bgURL, options: .atomic)
    }

    func clearBackground() {
        backgroundImageData = nil
        try? FileManager.default.removeItem(at: bgURL)
    }

    func saveBackgroundSettings() {
        UserDefaults.standard.set(backgroundOpacity, forKey: "bgOpacity")
        UserDefaults.standard.set(backgroundScale,   forKey: "bgScale")
    }

    private func loadBackground() {
        backgroundImageData = try? Data(contentsOf: bgURL)
        backgroundOpacity = UserDefaults.standard.object(forKey: "bgOpacity") as? Double ?? 1.0
        backgroundScale   = UserDefaults.standard.object(forKey: "bgScale")   as? Double ?? 1.0
    }

    // MARK: - チーム操作

    func addTeam(name: String) {
        let team = Team(name: name)
        teams.append(team)
        selectedTeamID = team.id
        save()
    }

    func deleteTeam(id: UUID) {
        teams.removeAll { $0.id == id }
        selectedTeamID = teams.first?.id
        save()
    }

    func updateTeam(_ team: Team) {
        if let index = teams.firstIndex(where: { $0.id == team.id }) {
            teams[index] = team
            save()
        }
    }

    // MARK: - 選手操作

    func addPlayer(_ player: Player, to teamID: UUID) {
        guard let index = teams.firstIndex(where: { $0.id == teamID }) else { return }
        teams[index].players.append(player)
        save()
    }

    func updatePlayer(_ player: Player, in teamID: UUID) {
        guard let tIndex = teams.firstIndex(where: { $0.id == teamID }),
              let pIndex = teams[tIndex].players.firstIndex(where: { $0.id == player.id }) else { return }
        teams[tIndex].players[pIndex] = player
        save()
    }

    func deletePlayer(id: UUID, from teamID: UUID) {
        guard let tIndex = teams.firstIndex(where: { $0.id == teamID }) else { return }
        teams[tIndex].players.removeAll { $0.id == id }
        save()
    }

    // MARK: - スタッフ操作

    func addStaff(_ staff: StaffMember, to teamID: UUID) {
        guard let index = teams.firstIndex(where: { $0.id == teamID }) else { return }
        teams[index].staff.append(staff)
        save()
    }

    func updateStaff(_ staff: StaffMember, in teamID: UUID) {
        guard let tIndex = teams.firstIndex(where: { $0.id == teamID }),
              let sIndex = teams[tIndex].staff.firstIndex(where: { $0.id == staff.id }) else { return }
        teams[tIndex].staff[sIndex] = staff
        save()
    }

    func deleteStaff(id: UUID, from teamID: UUID) {
        guard let tIndex = teams.firstIndex(where: { $0.id == teamID }) else { return }
        teams[tIndex].staff.removeAll { $0.id == id }
        save()
    }

    // MARK: - スタメン履歴

    func saveLineup(_ lineup: Lineup, to teamID: UUID) {
        guard let index = teams.firstIndex(where: { $0.id == teamID }) else { return }
        var lineup = lineup
        if let lIndex = teams[index].lineupHistory.firstIndex(where: { $0.id == lineup.id }) {
            // スタメン編集画面は試合記録を扱わないので、既存の記録を引き継ぐ
            if lineup.record == nil { lineup.record = teams[index].lineupHistory[lIndex].record }
            teams[index].lineupHistory[lIndex] = lineup
        } else {
            teams[index].lineupHistory.insert(lineup, at: 0)
        }
        save()
    }

    func deleteLineup(id: UUID, from teamID: UUID) {
        guard let index = teams.firstIndex(where: { $0.id == teamID }) else { return }
        for l in teams[index].lineupHistory where l.id == id {
            l.record?.photoFiles.forEach { deleteMatchPhoto($0) }
        }
        teams[index].lineupHistory.removeAll { $0.id == id }
        save()
    }

    // MARK: - 試合記録

    func lineup(id: UUID, in teamID: UUID) -> Lineup? {
        teams.first { $0.id == teamID }?.lineupHistory.first { $0.id == id }
    }

    /// 記録を更新して保存する（変更のたびに呼んでよい）
    func updateRecord(lineupID: UUID, in teamID: UUID,
                      defaultMatchMinutes: Int? = nil,
                      _ change: (inout MatchRecord) -> Void) {
        guard let t = teams.firstIndex(where: { $0.id == teamID }),
              let l = teams[t].lineupHistory.firstIndex(where: { $0.id == lineupID }) else { return }
        let lineup = teams[t].lineupHistory[l]
        var record = lineup.record
            ?? MatchRecord(matchMinutes: defaultMatchMinutes ?? lineup.gameFormat.defaultMatchMinutes)
        change(&record)
        teams[t].lineupHistory[l].record = record
        save()
    }

    // 試合写真は teams.json を膨らませないよう別ファイルで保存する
    private var matchPhotoDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("match_photos", isDirectory: true)
    }

    func matchPhotoURL(_ name: String) -> URL {
        matchPhotoDir.appendingPathComponent(name)
    }

    /// 写真を縮小して保存し、ファイル名を返す
    func addMatchPhoto(_ image: UIImage) -> String? {
        try? FileManager.default.createDirectory(at: matchPhotoDir, withIntermediateDirectories: true)
        let maxSide: CGFloat = 1600
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = scale < 1
            ? UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            : image
        guard let data = resized.jpegData(compressionQuality: 0.8) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try data.write(to: matchPhotoURL(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    /// 編集した写真を新しいファイルとして保存し、元の写真と置き換える。
    /// （同じファイル名で上書きすると、一覧のサムネイルが古いまま残るため、名前を変える）
    func replaceMatchPhoto(old: String, with image: UIImage, lineupID: UUID, in teamID: UUID) {
        guard let new = addMatchPhoto(image) else { return }
        updateRecord(lineupID: lineupID, in: teamID) { r in
            if let i = r.photoFiles.firstIndex(of: old) { r.photoFiles[i] = new }
            if r.coverPhoto == old { r.coverPhoto = new }
        }
        deleteMatchPhoto(old)
    }

    func deleteMatchPhoto(_ name: String) {
        try? FileManager.default.removeItem(at: matchPhotoURL(name))
    }

    // MARK: - 永続化（端末ローカルのみ）

    private func save() {
        guard let data = try? JSONEncoder().encode(teams) else { return }
        try? data.write(to: saveURL, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: saveURL),
              let decoded = try? JSONDecoder().decode([Team].self, from: data) else { return }
        teams = decoded
    }
}
