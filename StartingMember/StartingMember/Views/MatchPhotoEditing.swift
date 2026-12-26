import SwiftUI

// MARK: - 画像ユーティリティ

extension UIImage {
    /// 向き情報をなくし、ピクセル等倍（scale=1）の「上が上」の画像にそろえる
    func normalized() -> UIImage {
        let px = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: px, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: px))
        }
    }

    /// 90度回転（normalized() 済みの画像用）
    func rotated90(clockwise: Bool) -> UIImage {
        let newSize = CGSize(width: size.height, height: size.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { ctx in
            let c = ctx.cgContext
            c.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            c.rotate(by: clockwise ? .pi / 2 : -.pi / 2)
            draw(in: CGRect(x: -size.width / 2, y: -size.height / 2,
                            width: size.width, height: size.height))
        }
    }
}

// MARK: - 拡大縮小できる画像

/// ピンチで拡大縮小、ダブルタップで拡大/元に戻す、拡大中はドラッグで移動。
/// 拡大していないときは、ページ送りのスワイプを邪魔しない。
struct ZoomableImage: View {
    let image: UIImage

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private let maxScale: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(scale)
                .offset(offset)
                .gesture(
                    DragGesture()
                        .onChanged { v in
                            offset = clamp(CGSize(width: lastOffset.width + v.translation.width,
                                                  height: lastOffset.height + v.translation.height),
                                           in: geo.size)
                        }
                        .onEnded { _ in lastOffset = offset },
                    // 拡大していないときはドラッグを受け取らず、ページ送りに任せる
                    including: scale > 1 ? .all : .subviews
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { v in
                            scale = min(max(lastScale * v.magnification, 1), maxScale)
                            offset = clamp(offset, in: geo.size)
                        }
                        .onEnded { _ in
                            lastScale = scale
                            if scale <= 1.01 { reset(animated: true) } else { lastOffset = offset }
                        }
                )
                .onTapGesture(count: 2) {
                    if scale > 1 {
                        reset(animated: true)
                    } else {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scale = 2.5
                            lastScale = 2.5
                        }
                    }
                }
        }
    }

    /// 画像が画面の外へ行きすぎないよう、移動量を制限する
    private func clamp(_ o: CGSize, in size: CGSize) -> CGSize {
        let maxX = size.width * (scale - 1) / 2
        let maxY = size.height * (scale - 1) / 2
        return CGSize(width: min(max(o.width, -maxX), maxX),
                      height: min(max(o.height, -maxY), maxY))
    }

    private func reset(animated: Bool) {
        let apply = {
            scale = 1; lastScale = 1
            offset = .zero; lastOffset = .zero
        }
        if animated { withAnimation(.easeInOut(duration: 0.2), apply) } else { apply() }
    }
}

// MARK: - 回転・切り抜き

struct MatchPhotoEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onSave: (UIImage) -> Void

    @State private var image: UIImage
    @State private var container: CGSize = .zero
    @State private var imageFrame: CGRect = .zero    // 表示中の画像の範囲（ビュー座標）
    @State private var crop: CGRect = .zero          // 切り抜き枠（ビュー座標）
    @State private var dragStart: CGRect?

    private let minSide: CGFloat = 60
    private let handle: CGFloat = 30

    init(image: UIImage, onSave: @escaping (UIImage) -> Void) {
        _image = State(initialValue: image.normalized())
        self.onSave = onSave
    }

    private enum Corner { case tl, tr, bl, br }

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
                        if imageFrame != .zero {
                            cropOverlay
                        }
                    }
                    .onAppear { relayout(geo.size) }
                    .onChange(of: geo.size) { _, s in relayout(s) }
                    .onChange(of: image) { _, _ in relayout(geo.size) }
                }

                controls
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("写真を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(rendered())
                        dismiss()
                    }
                }
            }
        }
    }

    // MARK: 操作パネル

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button { image = image.rotated90(clockwise: false) } label: {
                    Label("左に回転", systemImage: "rotate.left").frame(maxWidth: .infinity)
                }
                Button { image = image.rotated90(clockwise: true) } label: {
                    Label("右に回転", systemImage: "rotate.right").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)

            HStack(spacing: 8) {
                Text("切り抜き").font(.footnote).foregroundColor(.white.opacity(0.7))
                ForEach([("自由", nil), ("1:1", 1.0), ("4:3", 4.0 / 3.0), ("16:9", 16.0 / 9.0)],
                        id: \.0) { item in
                    Button(item.0) { setAspect(item.1) }
                        .buttonStyle(.bordered)
                        .font(.footnote)
                }
                Spacer()
            }
            Text("枠の四隅をドラッグして範囲を決めます")
                .font(.caption2)
                .foregroundColor(.white.opacity(0.5))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(Color(white: 0.1))
    }

    // MARK: 切り抜き枠

    private var cropOverlay: some View {
        ZStack {
            // 枠の外を暗くする
            Path { p in
                p.addRect(CGRect(origin: .zero, size: container))
                p.addRect(crop)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            Rectangle()
                .stroke(Color.white, lineWidth: 1.5)
                .frame(width: crop.width, height: crop.height)
                .position(x: crop.midX, y: crop.midY)
                .allowsHitTesting(false)

            // 中をドラッグして枠ごと動かす
            Color.clear
                .contentShape(Rectangle())
                .frame(width: max(0, crop.width - handle), height: max(0, crop.height - handle))
                .position(x: crop.midX, y: crop.midY)
                .gesture(moveGesture)

            cornerHandle(.tl, at: CGPoint(x: crop.minX, y: crop.minY))
            cornerHandle(.tr, at: CGPoint(x: crop.maxX, y: crop.minY))
            cornerHandle(.bl, at: CGPoint(x: crop.minX, y: crop.maxY))
            cornerHandle(.br, at: CGPoint(x: crop.maxX, y: crop.maxY))
        }
        .frame(width: container.width, height: container.height)
    }

    private func cornerHandle(_ c: Corner, at p: CGPoint) -> some View {
        Circle()
            .fill(Color.white)
            .frame(width: 20, height: 20)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 3))
            .frame(width: handle * 1.6, height: handle * 1.6)   // タッチしやすい大きさ
            .contentShape(Rectangle())
            .position(p)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if dragStart == nil { dragStart = crop }
                        if let start = dragStart { crop = resized(start, corner: c, by: v.translation) }
                    }
                    .onEnded { _ in dragStart = nil }
            )
    }

    private var moveGesture: some Gesture {
        DragGesture()
            .onChanged { v in
                if dragStart == nil { dragStart = crop }
                guard let s = dragStart else { return }
                var r = s.offsetBy(dx: v.translation.width, dy: v.translation.height)
                r.origin.x = min(max(r.origin.x, imageFrame.minX), imageFrame.maxX - r.width)
                r.origin.y = min(max(r.origin.y, imageFrame.minY), imageFrame.maxY - r.height)
                crop = r
            }
            .onEnded { _ in dragStart = nil }
    }

    private func resized(_ r: CGRect, corner: Corner, by t: CGSize) -> CGRect {
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        switch corner {
        case .tl: minX += t.width; minY += t.height
        case .tr: maxX += t.width; minY += t.height
        case .bl: minX += t.width; maxY += t.height
        case .br: maxX += t.width; maxY += t.height
        }
        minX = max(imageFrame.minX, min(minX, maxX - minSide))
        maxX = min(imageFrame.maxX, max(maxX, minX + minSide))
        minY = max(imageFrame.minY, min(minY, maxY - minSide))
        maxY = min(imageFrame.maxY, max(maxY, minY + minSide))
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: 計算

    /// 画面サイズ・画像が変わったとき、画像の表示範囲を求めて枠を全体に戻す
    private func relayout(_ size: CGSize) {
        guard size.width > 0, size.height > 0, image.size.width > 0 else { return }
        container = size
        let s = min(size.width / image.size.width, size.height / image.size.height)
        let w = image.size.width * s, h = image.size.height * s
        imageFrame = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
        crop = imageFrame
    }

    private func setAspect(_ ratio: Double?) {
        guard let ratio else { crop = imageFrame; return }
        let r = CGFloat(ratio)
        var w = imageFrame.width
        var h = w / r
        if h > imageFrame.height { h = imageFrame.height; w = h * r }
        crop = CGRect(x: imageFrame.midX - w / 2, y: imageFrame.midY - h / 2, width: w, height: h)
    }

    /// 回転・切り抜きを反映した画像を作る
    private func rendered() -> UIImage {
        let isFull = abs(crop.width - imageFrame.width) < 1 && abs(crop.height - imageFrame.height) < 1
        guard !isFull, let cg = image.cgImage else { return image }
        let k = image.size.width / imageFrame.width    // ビュー座標 → 画像のピクセル
        let rect = CGRect(
            x: (crop.minX - imageFrame.minX) * k,
            y: (crop.minY - imageFrame.minY) * k,
            width: crop.width * k,
            height: crop.height * k
        ).integral
        guard let part = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: part, scale: 1, orientation: .up)
    }
}
