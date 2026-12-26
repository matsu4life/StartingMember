import SwiftUI
import UniformTypeIdentifiers

/// 書き出しの種類
enum ExportKind {
    case markdown   // AIに貼りやすい文章
    case json       // 全データ（ファイルで共有）
}

/// JSONをファイルとして共有するための入れ物
struct ExportFile: Transferable {
    let text: String
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.fileName)
            try Data(file.text.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// 書き出し画面。名前の扱いを選び、内容を確認して、コピーまたは共有する。
struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    let kind: ExportKind
    let fileBaseName: String
    /// 名前の扱いに合わせて、書き出す文字列を作る
    let build: (NameMode) -> String

    // 外部に渡す前の安全側として、初期値は「背番号のみ」。選んだ値は次回も覚えておく。
    @AppStorage("exportNameMode") private var modeRaw = NameMode.numberOnly.rawValue
    @State private var copied = false

    private var mode: NameMode { NameMode(rawValue: modeRaw) ?? .numberOnly }

    private var text: String { build(mode) }

    /// プレビューは長くなりすぎないよう、先頭だけ見せる（書き出しには全文が入る）
    private var preview: String {
        let limit = 3000
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "\n…（以下省略。書き出しには全文が入ります）"
    }

    private var fileName: String { "\(fileBaseName).json" }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("選手名の扱い")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Picker("選手名の扱い", selection: $modeRaw) {
                        ForEach(NameMode.allCases) { m in
                            Text(m.label).tag(m.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(mode.detail)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(16)

                Divider()

                ScrollView {
                    Text(preview)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .textSelection(.enabled)
                }
                .background(Color(.secondarySystemGroupedBackground))

                VStack(spacing: 10) {
                    Text("書き出した内容を外部のAIサービスに貼り付けると、そのサービスに送信されます。コメントなど自由に書いた文章は、選手名を置き換えますが、完全ではありません。送る前に、上の内容を確認してください。")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 10) {
                        if kind == .markdown {
                            Button {
                                UIPasteboard.general.string = text
                                copied = true
                                Task {
                                    try? await Task.sleep(for: .seconds(2))
                                    copied = false
                                }
                            } label: {
                                Label(copied ? "コピーしました" : "コピー",
                                      systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            ShareLink(item: text, subject: Text(title)) {
                                Label("共有", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        } else {
                            ShareLink(item: ExportFile(text: text, fileName: fileName),
                                      preview: SharePreview(fileName)) {
                                Label("ファイルで共有", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                UIPasteboard.general.string = text
                                copied = true
                                Task {
                                    try? await Task.sleep(for: .seconds(2))
                                    copied = false
                                }
                            } label: {
                                Label(copied ? "コピーしました" : "コピー",
                                      systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}
