import SwiftUI

/// 初回起動時の短い案内（4枚）。設定の「はじめの案内をもう一度見る」からも開ける。
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    var onFinish: () -> Void = {}

    @State private var page = 0

    private struct Page: Identifiable {
        let id: Int
        let icon: String
        let title: String
        let text: String
    }

    private let pages: [Page] = [
        Page(id: 0, icon: "sportscourt.fill",
             title: "スタメンも、試合の記録も。",
             text: "スタメンを組んで、試合を記録して、年間の成績までまとめられます。データはすべて、この端末の中だけに保存されます。"),
        Page(id: 1, icon: "person.3.fill",
             title: "① チームと選手を登録",
             text: "チーム一覧の「＋」でチームを作り、チームを開いて選手を登録します。背番号・写真・ポジションも入れられます。"),
        Page(id: 2, icon: "square.grid.3x3.topleft.filled",
             title: "② スタメンを組む",
             text: "「スタメンを組む」で人数とフォーメーションを選び、ピッチの枠をタップして選手を置きます。保存すると履歴に残り、画像で共有もできます。"),
        Page(id: 3, icon: "square.and.pencil",
             title: "③ 試合を記録する",
             text: "「履歴」から試合を開き、「試合を記録する」へ。得点・交代・警告を、大きなボタンですばやく記録できます。「成績」では、得点やアシストの通算が見られます。"),
    ]

    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.12, blue: 0.22).ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button("スキップ") { finish() }
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.6))
                        .padding(20)
                        .opacity(page == pages.count - 1 ? 0 : 1)
                }

                TabView(selection: $page) {
                    ForEach(pages) { p in
                        VStack(spacing: 24) {
                            Spacer()
                            Image(systemName: p.icon)
                                .font(.system(size: 76))
                                .foregroundColor(Color(red: 0.38, green: 0.65, blue: 1.0))
                                .padding(.bottom, 8)
                            Text(p.title)
                                .font(.title2.bold())
                                .foregroundColor(.white)
                                .multilineTextAlignment(.center)
                            Text(p.text)
                                .font(.body)
                                .foregroundColor(.white.opacity(0.75))
                                .multilineTextAlignment(.center)
                                .lineSpacing(6)
                                .padding(.horizontal, 36)
                            Spacer()
                            Spacer()
                        }
                        .tag(p.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .never))

                Button {
                    if page < pages.count - 1 {
                        withAnimation { page += 1 }
                    } else {
                        finish()
                    }
                } label: {
                    Text(page < pages.count - 1 ? "次へ" : "はじめる")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 32)
            }
        }
    }

    private func finish() {
        onFinish()
        dismiss()
    }
}
