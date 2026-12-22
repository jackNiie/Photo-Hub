import SwiftUI

// MARK: - 缩略图
// 统一走 ThumbnailCache（后台串行队列 + 只产出 CGImage），
// 列表里几十上百个格子同时出现也不会把解码压到主线程上。

struct AsyncThumb: View {
    let url: URL
    var maxPixel: CGFloat = 720
    /// 解码完成后回传原始像素尺寸，调用方可以据此按真实比例摆放
    var onLoad: ((CGSize) -> Void)? = nil

    @State private var image: CGImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(Color.primary.opacity(0.04))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .task(id: url) {
            if let hit = ThumbnailCache.shared.cached(for: url) {
                image = hit
                onLoad?(CGSize(width: hit.width, height: hit.height))
                return
            }
            let loaded = await ThumbnailCache.shared.thumbnail(for: url, maxPixel: maxPixel)
            image = loaded
            if let loaded {
                onLoad?(CGSize(width: loaded.width, height: loaded.height))
            }
        }
    }
}

// MARK: - 底部细条
// 只有一根 3pt 的轨道加一个滑块：位置 = 当前是第几张，拖动可快速跳转。
// 鼠标移上去会粗一点，平时尽量不抢画面。

struct BottomScrubber: View {
    @EnvironmentObject private var store: LibraryStore

    @State private var isHovering = false
    @State private var isDragging = false

    private var isActive: Bool { isHovering || isDragging }

    var body: some View {
        GeometryReader { geo in
            let count = store.items.count
            let index = store.selection ?? 0
            let track = max(geo.size.width - 32, 40)
            // 滑块固定成一小段，像滚动条而不是进度条
            let knob = max(26, min(track * 0.3, track * 1.7 / CGFloat(max(count, 1))))
            let progress = count > 1 ? CGFloat(index) / CGFloat(count - 1) : 0
            let x = (track - knob) * progress

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.14))
                Capsule()
                    .fill(Color.primary.opacity(isActive ? 0.95 : 0.78))
                    .frame(width: knob)
                    .offset(x: x)
            }
            .frame(width: track, height: isActive ? 6 : 4)
            .contentShape(Rectangle().inset(by: -9))
            .onHover { isHovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        seek(x: value.location.x, track: track, knob: knob, count: count)
                    }
                    .onEnded { _ in isDragging = false }
            )
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .frame(height: 18)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func seek(x: CGFloat, track: CGFloat, knob: CGFloat, count: Int) {
        guard count > 1 else { return }
        let usable = max(track - knob, 1)
        let ratio = min(max((x - knob / 2) / usable, 0), 1)
        let index = Int((ratio * CGFloat(count - 1)).rounded())
        if store.selection != index {
            store.selection = index
        }
    }
}
