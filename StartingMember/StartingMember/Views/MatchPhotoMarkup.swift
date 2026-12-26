import SwiftUI

// MARK: - 書き込みの部品

/// 写真に重ねる1つの書き込み。座標は写真に対する割合（0〜1）なので、
/// 画面でも保存時の高解像度でも、同じ位置に描ける。
struct MarkupItem: Identifiable {
    enum Kind {
        case stroke([CGPoint])         // ペン（なぞった線）
        case arrow(CGPoint, CGPoint)   // 矢印
        case ellipse(CGPoint, CGPoint) // 丸（2点を対角とする楕円）
        case text(CGPoint, String)     // 文字
    }

    let id = UUID()
    var kind: Kind
    var color: Color
    var width: CGFloat                 // 線の太さ（写真の短い辺に対する割合）
}

/// 書き込みを描く。画面（Canvas）と保存時（ImageRenderer）で同じ関数を使う。
func drawMarkup(_ item: MarkupItem, in ctx: inout GraphicsContext, size: CGSize) {
    let side = min(size.width, size.height)
    let lw = max(1, item.width * side)
    let style = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)
    func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }

    switch item.kind {
    case .stroke(let points):
        guard let first = points.first else { return }
        var path = Path()
        path.move(to: pt(first))
        if points.count == 1 {
            path.addLine(to: pt(first))        // 点（丸い線端で小さな丸になる）
        } else {
            for p in points.dropFirst() { path.addLine(to: pt(p)) }
        }
        ctx.stroke(path, with: .color(item.color), style: style)

    case .arrow(let a, let b):
        let p0 = pt(a), p1 = pt(b)
        var path = Path()
        path.move(to: p0)
        path.addLine(to: p1)
        let angle = atan2(p1.y - p0.y, p1.x - p0.x)
        let head = max(lw * 4, side * 0.04)
        for delta in [CGFloat.pi / 7, -CGFloat.pi / 7] {
            path.move(to: p1)
            path.addLine(to: CGPoint(x: p1.x - head * cos(angle + delta),
                                     y: p1.y - head * sin(angle + delta)))
        }
        ctx.stroke(path, with: .color(item.color), style: style)

    case .ellipse(let a, let b):
        let p0 = pt(a), p1 = pt(b)
        let rect = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y),
                          width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
        ctx.stroke(Path(ellipseIn: rect), with: .color(item.color), style: style)

    case .text(let p, let string):
        let fontSize = side * 0.055
        let at = pt(p)
        // 写真の色に埋もれないよう、黒い縁取りを付ける
        let outline = ctx.resolve(Text(string).font(.system(size: fontSize, weight: .bold)).foregroundColor(.black.opacity(0.75)))
        for (dx, dy) in [(-1.5, 0), (1.5, 0), (0, -1.5), (0, 1.5)] as [(CGFloat, CGFloat)] {
            ctx.draw(outline, at: CGPoint(x: at.x + dx * fontSize / 20, y: at.y + dy * fontSize / 20), anchor: .center)
        }
        let main = ctx.resolve(Text(string).font(.system(size: fontSize, weight: .bold)).foregroundColor(item.color))
        ctx.draw(main, at: at, anchor: .center)
    }
}

/// 書き込みだけを描く透明なレイヤー
struct MarkupLayer: View {
    let items: [MarkupItem]
    let size: CGSize

    var body: some View {
        Canvas { ctx, sz in
            for item in items { drawMarkup(item, in: &ctx, size: sz) }
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - 書き込み画面

struct MatchPhotoMarkupSheet: View {
    @Environment(\.dismiss) private var dismiss

    enum Tool: String, CaseIterable {
        case pen = "ペン", arrow = "矢印", ellipse = "丸", text = "文字"
        var icon: String {
            switch self {
            case .pen:     return "pencil.tip"
            case .arrow:   return "arrow.up.right"
            case .ellipse: return "circle"
            case .text:    return "textformat"
            }
        }
    }

    let onSave: (UIImage) -> Void

    @State private var image: UIImage
    @State private var items: [MarkupItem] = []
    @State private var current: MarkupItem?
    @State private var tool: Tool = .pen
    @State private var color: Color = .red
    @State private var width: CGFloat = 0.010

    @State private var container: CGSize = .zero
    @State private var frame: CGRect = .zero
    @State private var showTextInput = false
    @State private var textInput = ""
    @State private var textPoint: CGPoint = .zero

    private static let palette: [Color] = [.red, .yellow, .white, .blue, .black]
    private static let widths: [(label: String, value: CGFloat)] = [("細", 0.005), ("中", 0.010), ("太", 0.018)]

    init(image: UIImage, onSave: @escaping (UIImage) -> Void) {
        _image = State(initialValue: image.normalized())
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    ZStack {
                        Color.black
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)
                        if frame != .zero {
                            MarkupLayer(items: items + (current.map { [$0] } ?? []), size: frame.size)
                                .position(x: frame.midX, y: frame.midY)
                                .allowsHitTesting(false)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(drawGesture)
                    .onAppear { relayout(geo.size) }
                    .onChange(of: geo.size) { _, s in relayout(s) }
                }
                panel
            }
            .background(Color.black.ignoresSafeArea())
            // 文字入力でキーボードが出ても、写真の領域を動かさない（書き込み位置がずれないように）
            .ignoresSafeArea(.keyboard)
            .navigationTitle("写真に書き込む")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(rendered())
                        dismiss()
                    }
                }
            }
            .alert("文字を入れる", isPresented: $showTextInput) {
                TextField("例：ここを突く", text: $textInput)
                Button("追加") { addText() }
                Button("キャンセル", role: .cancel) {}
            }
        }
    }

    // MARK: 操作パネル

    private var panel: some View {
        VStack(spacing: 12) {
            // 道具
            HStack(spacing: 8) {
                ForEach(Tool.allCases, id: \.self) { t in
                    Button { tool = t } label: {
                        VStack(spacing: 2) {
                            Image(systemName: t.icon).font(.system(size: 18))
                            Text(t.rawValue).font(.caption2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(tool == t ? Color.accentColor : Color.white.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                }
            }

            // 色と太さ
            HStack(spacing: 14) {
                ForEach(Array(Self.palette.enumerated()), id: \.offset) { _, c in
                    Button { color = c } label: {
                        Circle()
                            .fill(c)
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1))
                            .overlay(Circle().stroke(Color.accentColor, lineWidth: color == c ? 3 : 0).padding(-4))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                ForEach(Self.widths, id: \.label) { w in
                    Button(w.label) { width = w.value }
                        .font(.footnote)
                        .buttonStyle(.bordered)
                        .tint(width == w.value ? .accentColor : .gray)
                }
            }

            // 取り消し
            HStack(spacing: 10) {
                Button {
                    if !items.isEmpty { items.removeLast() }
                } label: {
                    Label("1つ戻す", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                }
                .disabled(items.isEmpty)
                Button(role: .destructive) { items.removeAll() } label: {
                    Label("全部消す", systemImage: "trash").frame(maxWidth: .infinity)
                }
                .disabled(items.isEmpty)
            }
            .buttonStyle(.bordered)
        }
        .padding(16)
        .background(Color(white: 0.1))
    }

    // MARK: 描く

    private func normalized(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max((p.x - frame.minX) / frame.width, 0), 1),
                y: min(max((p.y - frame.minY) / frame.height, 0), 1))
    }

    private var drawGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard frame != .zero else { return }
                let p = normalized(v.location)
                let s = normalized(v.startLocation)
                switch tool {
                case .pen:
                    if case .stroke(var pts)? = current?.kind {
                        pts.append(p)
                        current?.kind = .stroke(pts)
                    } else {
                        current = MarkupItem(kind: .stroke([s, p]), color: color, width: width)
                    }
                case .arrow:
                    current = MarkupItem(kind: .arrow(s, p), color: color, width: width)
                case .ellipse:
                    current = MarkupItem(kind: .ellipse(s, p), color: color, width: width)
                case .text:
                    break
                }
            }
            .onEnded { v in
                guard frame != .zero else { return }
                defer { current = nil }
                if tool == .text {
                    textPoint = normalized(v.location)
                    textInput = ""
                    showTextInput = true
                    return
                }
                guard let item = current else { return }
                // ほとんど動いていない矢印・丸は、誤タップとして捨てる
                if case .arrow(let a, let b) = item.kind, hypot(a.x - b.x, a.y - b.y) < 0.01 { return }
                if case .ellipse(let a, let b) = item.kind, hypot(a.x - b.x, a.y - b.y) < 0.01 { return }
                items.append(item)
            }
    }

    private func addText() {
        let t = textInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        items.append(MarkupItem(kind: .text(textPoint, t), color: color, width: width))
    }

    // MARK: 計算

    private func relayout(_ size: CGSize) {
        guard size.width > 0, size.height > 0, image.size.width > 0 else { return }
        container = size
        let s = min(size.width / image.size.width, size.height / image.size.height)
        let w = image.size.width * s, h = image.size.height * s
        frame = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// 元の解像度の写真に、書き込みを重ねた画像を作る
    @MainActor
    private func rendered() -> UIImage {
        guard !items.isEmpty else { return image }
        let size = image.size   // normalized() 済みなので 1pt = 1px
        let content = ZStack {
            Image(uiImage: image).resizable().frame(width: size.width, height: size.height)
            MarkupLayer(items: items, size: size)
        }
        .frame(width: size.width, height: size.height)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        return renderer.uiImage ?? image
    }
}
