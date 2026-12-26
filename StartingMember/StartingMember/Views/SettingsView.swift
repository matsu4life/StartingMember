import SwiftUI
import PhotosUI

/// アプリ全体の設定。チーム一覧の左上の歯車から開く。
struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var bgPhotoItem: PhotosPickerItem?
    @State private var showBgPicker = false
    @State private var showBgAdjust = false
    @State private var showOnboarding = false
    @State private var showExportAll = false

    private static func fileDate() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f.string(from: Date())
    }

    private var hasBG: Bool { store.backgroundImageData != nil }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "-"
        let b = info?["CFBundleVersion"] as? String ?? "-"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("使い方") {
                    NavigationLink {
                        HelpView()
                    } label: {
                        Label("使い方ガイド", systemImage: "questionmark.circle")
                    }
                    Button {
                        showOnboarding = true
                    } label: {
                        Label("はじめの案内をもう一度見る", systemImage: "play.rectangle")
                    }
                    .foregroundColor(.primary)
                }

                Section("背景") {
                    Button {
                        showBgPicker = true
                    } label: {
                        Label(hasBG ? "背景写真を変更" : "背景写真を設定", systemImage: "photo")
                    }
                    .foregroundColor(.primary)

                    if hasBG {
                        Button {
                            showBgAdjust = true
                        } label: {
                            Label("背景を調整", systemImage: "slider.horizontal.3")
                        }
                        .foregroundColor(.primary)

                        Button(role: .destructive) {
                            store.clearBackground()
                        } label: {
                            Label("背景をデフォルトに戻す", systemImage: "xmark.circle")
                        }
                    }
                }

                Section {
                    Button {
                        showExportAll = true
                    } label: {
                        Label("データを書き出す（JSON）", systemImage: "square.and.arrow.up")
                    }
                    .foregroundColor(.primary)
                } header: {
                    Text("データ")
                } footer: {
                    Text("全チーム・全試合の記録を、ファイルにして保存したり、AIに渡したりできます。写真そのものは含まれません（枚数だけ入ります）。")
                }

                Section {
                    HStack {
                        Text("バージョン")
                        Spacer()
                        Text(versionText).foregroundColor(.secondary)
                    }
                } header: {
                    Text("このアプリについて")
                } footer: {
                    Text("チーム・選手・試合の記録・写真は、この端末の中だけに保存されます。外部には送信されません。")
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                }
            }
            .photosPicker(isPresented: $showBgPicker, selection: $bgPhotoItem, matching: .images)
            .onChange(of: bgPhotoItem) { _, item in
                Task {
                    guard let item,
                          let data = try? await item.loadTransferable(type: Data.self),
                          let img = UIImage(data: data) else { return }
                    bgPhotoItem = nil
                    store.setBackground(img)
                }
            }
            .sheet(isPresented: $showBgAdjust) {
                BackgroundSettingsSheet()
                    .environmentObject(store)
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingView()
            }
            .sheet(isPresented: $showExportAll) {
                ExportSheet(
                    title: "データを書き出す",
                    kind: .json,
                    fileBaseName: "StartingMember-\(Self.fileDate())"
                ) { mode in
                    exportJSON(teams: store.teams, mode: mode, appVersion: versionText)
                }
            }
        }
    }
}
