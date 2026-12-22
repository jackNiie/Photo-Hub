import SwiftUI
import AppKit

// MARK: - 画布控制（供工具栏与菜单调用）

final class CanvasController: ObservableObject {
    weak var canvas: ImageCanvasView?

    @Published var zoomPercent: Int = 100
    @Published var isFit: Bool = true

    func updateZoom(scale: CGFloat, fitted: Bool) {
        let percent = Int((scale * 100).rounded())
        if zoomPercent != percent { zoomPercent = percent }
        if isFit != fitted { isFit = fitted }
    }

    func fitToWindow() { canvas?.applyFit() }
    func actualSize() { canvas?.resetToActualSize() }
    func zoomIn() { canvas?.stepZoom(1.25) }
    func zoomOut() { canvas?.stepZoom(1 / 1.25) }
    func rotate(clockwise: Bool) { canvas?.rotate(clockwise: clockwise) }
}

// MARK: - SwiftUI 包装

struct ImageCanvas: NSViewRepresentable {
    let image: NSImage?
    let itemID: UUID?
    let controller: CanvasController

    func makeNSView(context: Context) -> ImageCanvasView {
        let view = ImageCanvasView()
        let target = controller
        view.onZoomChanged = { scale, fitted in
            // 缩放状态回写放在下一个 runloop，避免在视图更新过程中修改 @Published
            DispatchQueue.main.async {
                target.updateZoom(scale: scale, fitted: fitted)
            }
        }
        target.canvas = view
        return view
    }

    func updateNSView(_ nsView: ImageCanvasView, context: Context) {
        let itemChanged = context.coordinator.lastItemID != itemID
        let imageChanged = context.coordinator.lastImage !== image
        guard itemChanged || imageChanged else { return }

        context.coordinator.lastItemID = itemID
        context.coordinator.lastImage = image
        nsView.setImage(image)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastItemID: UUID?
        var lastImage: NSImage?
    }
}

// MARK: - 支持缩放/平移的画布视图

final class ImageCanvasView: NSView {
    var onZoomChanged: ((CGFloat, Bool) -> Void)?

    private var baseImage: NSImage?
    private var displayImage: NSImage?

    private var rotationSteps = 0            // 顺时针 90° 的次数，0…3
    private var scale: CGFloat = 1
    private var isFit = true
    private var offset: CGPoint = .zero      // 图片中心在视图内的位置（翻转坐标系）

    private var dragStartPoint: CGPoint?
    private var dragStartOffset: CGPoint = .zero

    private let minScale: CGFloat = 0.02
    private let maxScale: CGFloat = 32

    var backgroundColor: NSColor = .windowBackgroundColor

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: 图片

    func setImage(_ image: NSImage?) {
        baseImage = image
        rotationSteps = 0
        displayImage = image
        applyFit()
    }

    private var imageSize: CGSize { displayImage?.size ?? .zero }

    func rotate(clockwise: Bool) {
        guard let base = baseImage else { return }
        rotationSteps = ((rotationSteps + (clockwise ? 1 : 3)) % 4 + 4) % 4

        if rotationSteps == 0 {
            displayImage = base
        } else if let turned = Self.rotatedImage(base, steps: rotationSteps) {
            displayImage = turned
        }
        applyFit()
    }

    /// 用 AppKit 自身的绘制把图旋转 90°×steps。
    /// 交给 NSImage 画，EXIF 方向、色彩空间都由系统处理，不会像直接转 CGImage 那样把方向丢掉。
    private static func rotatedImage(_ image: NSImage, steps: Int) -> NSImage? {
        guard steps % 4 != 0 else { return image }

        let srcSize = image.size
        guard srcSize.width > 0, srcSize.height > 0 else { return nil }

        // 按原图分辨率出图（像素尺寸按当前显示比例换算，保持宽高比不被拉伸）
        var resolution = max(srcSize.width, srcSize.height)
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            resolution = CGFloat(max(rep.pixelsWide, rep.pixelsHigh))
        }
        let factor = resolution / max(srcSize.width, srcSize.height)
        let srcPixels = CGSize(width: (srcSize.width * factor).rounded(),
                               height: (srcSize.height * factor).rounded())
        let swap = steps % 2 == 1
        let outPixels = CGSize(width: swap ? srcPixels.height : srcPixels.width,
                               height: swap ? srcPixels.width : srcPixels.height)

        guard let cg = CGContext(
            data: nil,
            width: Int(outPixels.width),
            height: Int(outPixels.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // 用 AppKit 的绘制上下文包一层，这样 NSImage 才会按 EXIF 方向正确绘制
        let appKitContext = NSGraphicsContext(cgContext: cg, flipped: false)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = appKitContext

        cg.translateBy(x: outPixels.width / 2, y: outPixels.height / 2)
        cg.rotate(by: -CGFloat(steps) * .pi / 2)
        image.draw(in: NSRect(
            x: -srcPixels.width / 2,
            y: -srcPixels.height / 2,
            width: srcPixels.width,
            height: srcPixels.height
        ))

        NSGraphicsContext.restoreGraphicsState()

        guard let output = cg.makeImage() else { return nil }
        return NSImage(cgImage: output, size: NSSize(width: outPixels.width, height: outPixels.height))
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        backgroundColor.setFill()
        bounds.fill()

        guard let image = displayImage else { return }
        let size = imageSize
        guard size.width > 0, size.height > 0 else { return }

        let drawWidth = size.width * scale
        let drawHeight = size.height * scale
        let rect = NSRect(
            x: offset.x - drawWidth / 2,
            y: offset.y - drawHeight / 2,
            width: drawWidth,
            height: drawHeight
        )

        NSGraphicsContext.current?.cgContext.interpolationQuality = .high
        image.draw(
            in: rect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
    }

    // MARK: 缩放状态

    func applyFit() {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 1, bounds.height > 1 else { return }
        let fit = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        scale = min(max(fit, minScale), 1)
        isFit = true
        offset = CGPoint(x: bounds.midX, y: bounds.midY)
        needsDisplay = true
        notifyZoom(force: true)
    }

    func resetToActualSize() {
        guard imageSize.width > 0 else { return }
        scaleTo(1, anchor: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    func stepZoom(_ factor: CGFloat) {
        guard imageSize.width > 0 else { return }
        scaleTo(scale * factor, anchor: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    private func scaleTo(_ newScale: CGFloat, anchor: CGPoint) {
        let clamped = min(max(newScale, minScale), maxScale)
        guard abs(clamped - scale) > 0.00001 else { return }

        let ratio = clamped / scale
        offset.x = anchor.x + (offset.x - anchor.x) * ratio
        offset.y = anchor.y + (offset.y - anchor.y) * ratio
        scale = clamped
        isFit = false
        clampOffset()
        needsDisplay = true
        notifyZoom()
    }

    private func clampOffset() {
        let size = imageSize
        guard size.width > 0 else { return }
        let width = size.width * scale
        let height = size.height * scale
        let b = bounds

        if width <= b.width {
            offset.x = b.midX
        } else {
            let minX = b.width - width / 2
            let maxX = width / 2
            offset.x = min(max(offset.x, minX), maxX)
        }

        if height <= b.height {
            offset.y = b.midY
        } else {
            let minY = b.height - height / 2
            let maxY = height / 2
            offset.y = min(max(offset.y, minY), maxY)
        }
    }

    private var lastPercent: Int = -1
    private var lastFit: Bool = true

    private func notifyZoom(force: Bool = false) {
        let percent = Int((scale * 100).rounded())
        guard force || percent != lastPercent || isFit != lastFit else { return }
        lastPercent = percent
        lastFit = isFit
        onZoomChanged?(scale, isFit)
    }

    // MARK: 尺寸变化

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard imageSize.width > 0 else { return }
        if isFit {
            applyFit()
        } else {
            clampOffset()
            needsDisplay = true
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard imageSize.width > 0 else { return }
        if isFit { applyFit() }
    }

    // MARK: 交互

    override func scrollWheel(with event: NSEvent) {
        // 鼠标滚轮 → 缩放；触控板双指 → 平移
        if event.hasPreciseScrollingDeltas {
            offset.x += event.scrollingDeltaX
            offset.y += event.scrollingDeltaY
            clampOffset()
            needsDisplay = true
        } else {
            let delta = event.scrollingDeltaY
            guard delta != 0 else { return }
            let factor = CGFloat(pow(1.08, Double(delta)))
            let anchor = convert(event.locationInWindow, from: nil)
            scaleTo(scale * factor, anchor: anchor)
        }
    }

    override func magnify(with event: NSEvent) {
        guard event.magnification != 0 else { return }
        let anchor = convert(event.locationInWindow, from: nil)
        scaleTo(scale * (1 + event.magnification), anchor: anchor)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            if isFit {
                resetToActualSize()
            } else {
                applyFit()
            }
            return
        }
        dragStartPoint = convert(event.locationInWindow, from: nil)
        dragStartOffset = offset
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        offset.x = dragStartOffset.x + (point.x - start.x)
        offset.y = dragStartOffset.y + (point.y - start.y)
        clampOffset()
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        dragStartPoint = nil
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: dragStartPoint == nil ? .openHand : .closedHand)
    }
}