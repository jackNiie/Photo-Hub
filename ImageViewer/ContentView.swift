import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - 主题
// 亮 / 暗 / 透明 全部交给系统：
// 文字与描边用 .primary（亮色主题自动反成黑色），底板用动态 NSColor，
// 玻璃面统一走 Liquid Glass（macOS 26）／毛玻璃材质（更老系统）。

extension Color {
    static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    /// 舞台顶/底
    static var stageTop: Color {
        .dynamic(dark: NSColor(red: 0.085, green: 0.09, blue: 0.11, alpha: 1),
                 light: NSColor(white: 0.995, alpha: 1))
    }

    static var stageBottom: Color {
        .dynamic(dark: NSColor(red: 0.03, green: 0.032, blue: 0.042, alpha: 1),
                 light: NSColor(white: 0.945, alpha: 1))
    }

    /// 舞台中心的一团光晕
    static var stageGlow: Color {
        .dynamic(dark: NSColor(white: 1, alpha: 0.07),
                 light: NSColor(white: 0, alpha: 0.03))
    }

    /// 压在照片上的雾：暗色用黑雾，亮色用白雾
    static func scrim(_ alpha: Double) -> Color {
        .dynamic(dark: NSColor(white: 0, alpha: alpha),
                 light: NSColor(white: 1, alpha: min(0.96, alpha * 0.94)))
    }

    /// 沉浸查看的画布底色，跟随系统窗口底色（NSColor 本身就是动态色）
    static var canvas: Color { Color(nsColor: .windowBackgroundColor) }
}

// MARK: - 液态玻璃
// 整套界面的“玻璃面”都走这里：macOS 26 用系统 Liquid Glass（自带折射、边缘高光、动态模糊），
// 更老的系统退回毛玻璃材质，部署目标仍然是 macOS 13。

struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color?
    var interactive = false
    /// 压在照片上时用 clear（更透），常规界面用 regular
    var clear = false

    @available(macOS 26.0, *)
    private var glass: Glass {
        var g: Glass = clear ? .clear : .regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), ProcessInfo.processInfo.environment["IV_GLASS"] != "material" {
            content.glassEffect(glass, in: shape)
        } else {
            // 老系统 / 调试：退回系统毛玻璃
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        }
    }
}

extension View {
    func glassSurface<S: InsettableShape>(_ shape: S,
                                         tint: Color? = nil,
                                         interactive: Bool = false,
                                         clear: Bool = false) -> some View {
        modifier(GlassSurface(shape: shape, tint: tint, interactive: interactive, clear: clear))
    }
}


// MARK: - 界面开关

final class ViewOptions: ObservableObject {
    @Published var showInfo = false
    /// 窗口是否置顶（浮在其它窗口之上）
    @Published var pinned = UserDefaults.standard.bool(forKey: "PinWindow")
    /// 图库里当前滚到哪一天（顶部信息栏显示用）
    @Published var sectionTitle = ""
    @Published var sectionCount = 0
}

// MARK: - 主界面

struct ContentView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var canvas: CanvasController
    @EnvironmentObject private var options: ViewOptions

    @State private var image: NSImage?
    @State private var info: ImageInfo?
    @State private var isLoading = false
    @State private var isDropTarget = false
    @State private var loadToken = UUID()
    @State private var slideshowTimer: Timer?
    @State private var wheel = WheelSwitcher()
    @State private var scrollMonitor: Any?
    @State private var keyMonitor: Any?

    var body: some View {
        ZStack {
            backdrop

            stage
                .padding(.top, store.displayMode == .grid ? 0 : 74)
                .padding(.bottom, store.displayMode == .grid ? 0 : 30)

            if store.hasImages {
                topChrome
                bottomChrome
            }

            if !store.hasImages && !isLoading {
                welcome
            }

            if isLoading && !store.isImmersive {
                loadingBadge
            }

            if options.showInfo {
                infoOverlay
            }

            if store.isImmersive {
                ImmersiveView(image: image, info: info)
            }

            if isDropTarget {
                dropHint
            }
        }
        .frame(minWidth: 820, minHeight: 560)
        .navigationTitle(store.currentItem?.name ?? "Photo Hub")
        .overlay(alignment: .top) {
            if let message = store.alertMessage {
                errorBanner(message)
            }
        }
        .onChange(of: store.currentItem?.id) { _ in
            loadCurrentImage()
        }
        .onChange(of: store.isSlideshow) { playing in
            if playing { startSlideshow() } else { stopSlideshow() }
        }
        .onDisappear {
            stopSlideshow()
            removeMonitors()
        }
        .onAppear {
            installMonitors()
            bootstrap()
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTarget) { providers in
            handleDrop(providers)
        }
    }

    // MARK: 背景

    private var backdrop: some View {
        ZStack {
            LinearGradient(
                colors: [Color.stageTop, Color.stageBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.stageGlow, .clear],
                center: .center,
                startRadius: 0,
                endRadius: 560
            )
        }
        .ignoresSafeArea()
    }

    // MARK: 主体

    @ViewBuilder
    private var stage: some View {
        switch store.displayMode {
        case .floating:
            FloatingStage(image: image)
        case .grid:
            PhotoGrid()
        }
    }

    // MARK: 顶部悬浮栏

    private var topChrome: some View {
        VStack {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.currentItem?.name ?? "未选择")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.95))
                        .lineLimit(1)

                    HStack(spacing: 7) {
                        // 双击图片进来的：标一下，别让人以为是图库里的图
                        if store.isTemporary {
                            Text("临时查看")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.accentColor.opacity(0.95))
                            dot
                        }
                        // 图库模式：这里显示当前滚到的日期分组
                        if store.displayMode == .grid, !options.sectionTitle.isEmpty {
                            Text(options.sectionTitle)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary.opacity(0.9))
                            if options.sectionCount > 0 {
                                Text("\(options.sectionCount) 张")
                                    .foregroundStyle(.primary.opacity(0.5))
                            }
                            dot
                        }
                        if let index = store.selection {
                            Text("\(index + 1) / \(store.items.count)")
                                .monospacedDigit()
                        }
                        if let info {
                            dot
                            Text(info.dimensionText).monospacedDigit()
                            Text(info.sizeText)
                            Text(info.format)
                        }
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(.primary.opacity(0.55))
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    chromeButton("chevron.left", help: "上一张（←）", disabled: store.items.count < 2) {
                        store.goPrevious()
                    }
                    chromeButton("chevron.right", help: "下一张（→）", disabled: store.items.count < 2) {
                        store.goNext()
                    }

                    divider

                    modeSwitch
                    chromeButton("play.rectangle", help: "幻灯片（⌘↩）",
                                 active: store.isSlideshow,
                                 disabled: store.items.count < 2) {
                        store.isSlideshow.toggle()
                    }
                    chromeButton("info.circle", help: "图片信息（⌘I）", active: options.showInfo) {
                        options.showInfo.toggle()
                    }
                    chromeButton(options.pinned ? "pin.fill" : "pin",
                                 help: options.pinned ? "取消置顶" : "窗口置顶",
                                 active: options.pinned) {
                        options.pinned.toggle()
                        applyWindowPin(options.pinned)
                    }

                    divider

                    chromeButton("folder", help: "打开图片（⌘O）") {
                        store.openFiles()
                    }
                    chromeButton("folder.badge.plus", help: "添加文件夹到图库（⌥⌘O）") {
                        store.addFolder()
                    }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            // 液态玻璃：照片从底下穿过时被折射、糊住，边缘自带高光
            .glassSurface(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
            .padding(.horizontal, 16)
            .padding(.top, 12)

            Spacer()
        }
    }

    private var bottomChrome: some View {
        VStack {
            Spacer()
            // 相册是竖着滚的，底部这条横向进度条容易被当成滚动条，只在舞台模式保留
            if store.displayMode == .floating {
                BottomScrubber()
            }
        }
    }

    private var dot: some View {
        Circle()
            .fill(Color.primary.opacity(0.25))
            .frame(width: 2.5, height: 2.5)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 16)
            .padding(.horizontal, 3)
    }

    // 两种显示模式的分段开关：悬浮 / 相册
    private var modeSwitch: some View {
        HStack(spacing: 2) {
            ForEach(DisplayMode.allCases) { mode in
                Button {
                    withAnimation(.easeInOut(duration: 0.24)) {
                        store.displayMode = mode
                    }
                } label: {
                    Image(systemName: mode.icon)
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 26, height: 21)
                        .foregroundStyle(store.displayMode == mode ? Color.primary : Color.primary.opacity(0.42))
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(store.displayMode == mode ? 0.17 : 0))
                        )
                }
                .buttonStyle(.plain)
                .help("\(mode.title)显示（⌘\(mode == .floating ? "1" : "2")）")
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }

    // MARK: 空状态

    private var welcome: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.stack")
                .font(.system(size: 48, weight: .ultraLight))
                .foregroundStyle(.primary.opacity(0.35))

            VStack(spacing: 5) {
                Text("把图片或文件夹拖到这里")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.85))
                Text("支持 JPG、PNG、HEIC、WebP、GIF、TIFF、BMP 等格式")
                    .font(.system(size: 11))
                    .foregroundStyle(.primary.opacity(0.4))
            }

            HStack(spacing: 10) {
                Button("打开图片…") { store.openFiles() }
                    .buttonStyle(SoftButtonStyle(prominent: true))
                Button("打开文件夹…") { store.openFolder() }
                    .buttonStyle(SoftButtonStyle(prominent: false))
            }
            .padding(.top, 2)
        }
    }

    private var loadingBadge: some View {
        ProgressView()
            .controlSize(.small)
            .padding(11)
            .glassSurface(Circle())
    }

    private var dropHint: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.accentColor.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(22)
            .allowsHitTesting(false)
    }

    // MARK: 信息浮层

    private var infoOverlay: some View {
        VStack {
            HStack {
                Spacer()
                InfoPanel(info: info, fallbackName: store.currentItem?.name)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Spacer()
        }
        .padding(.top, 74)
        .padding(.trailing, 16)
        .animation(.easeInOut(duration: 0.22), value: options.showInfo)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                store.alertMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.primary.opacity(0.6))
            }
            .buttonStyle(.plain)
        }
        .padding(11)
        .frame(maxWidth: 360, alignment: .leading)
        .glassSurface(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        .padding(.top, 12)
    }

    // MARK: 事件

    private func installMonitors() {
        removeMonitors()

        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { event in
            // 悬浮模式：滚轮 / 双指横滑 = 换图；沉浸与相册模式则照常交给下面的视图
            if wheel.handle(event, store: store) { return nil }
            // 沉浸模式：双指横滑 = 上/下一张（图片没放大时接管，放大后留给平移）
            if wheel.handleImmersive(event, store: store, canSwipe: canvas.isFit) { return nil }
            return event
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            // 纯方向键（不带 ⌘/⌥/⌃）在这里接管：
            // 菜单里的「← / →」这类无修饰键快捷键 AppKit 不会派发，只能自己收。
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let plain = flags.isSubset(of: [.function, .numericPad, .capsLock])

            switch event.keyCode {
            case 53: // Esc
                if store.isImmersive {
                    // 临时查看只有聚焦这一层，Esc 直接关窗口收工
                    if store.isTemporary {
                        NSApp.keyWindow?.close()
                    } else {
                        store.isImmersive = false
                    }
                    return nil
                }
            case 49: // 空格
                if store.hasImages, !store.isTemporary {
                    store.isImmersive.toggle()
                    return nil
                }
            case 123 where plain: // ←
                guard store.hasImages, store.items.count > 1 else { return nil }
                store.goPrevious()
                return nil
            case 124 where plain: // →
                guard store.hasImages, store.items.count > 1 else { return nil }
                store.goNext()
                return nil
            case 115 where plain: // Home
                guard store.hasImages else { return nil }
                store.selection = 0
                return nil
            case 119 where plain: // End
                guard store.hasImages else { return nil }
                store.selection = store.items.count - 1
                return nil
            default:
                break
            }
            return event
        }
    }

    private func removeMonitors() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        scrollMonitor = nil
        keyMonitor = nil
    }

    // MARK: 启动

    private func bootstrap() {
        let env = ProcessInfo.processInfo.environment
        // 调试用：指定目录时启动即导入，便于自动化复现
        let autoload = env["IV_AUTOLOAD"] ?? UserDefaults.standard.string(forKey: "IVAutoload")
        if let autoload, !autoload.isEmpty {
            // 用 : 分隔可以一次喂多个文件夹，便于验证多来源
            let urls = autoload.split(separator: ":").map { URL(fileURLWithPath: String($0)) }
            if let first = urls.first {
                store.load(urls: [first])
                if urls.count > 1 { store.add(urls: Array(urls.dropFirst())) }
            }
        } else {
            // 正常启动：把上次记住的文件夹装回来。
            // 但如果 Finder 已经把图片送进来了（临时查看），就别去扫图库了
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                guard !AppDelegate.openedFilesAtLaunch, !store.isTemporary else { return }
                store.restoreSavedFolders()
            }
        }
        // 上次退出时是置顶状态就恢复；窗口这时可能还没建好，等一拍
        if options.pinned {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                applyWindowPin(true)
            }
        }
        if env["IV_STRESS"] != nil || UserDefaults.standard.bool(forKey: "IVStress") {
            startStressLoop()
        }
    }

    private func startStressLoop() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            for _ in 0..<5 {
                for index in store.items.indices {
                    store.selection = index
                    try? await Task.sleep(nanoseconds: 45_000_000)
                }
            }
            NSLog("IV_STRESS: finished without crash, items=%d", store.items.count)
        }
    }

    // MARK: 加载

    private func loadCurrentImage() {
        guard let item = store.currentItem else {
            image = nil
            info = nil
            isLoading = false
            stopSlideshow()
            store.isSlideshow = false
            return
        }

        let token = UUID()
        loadToken = token
        isLoading = true

        let url = item.url
        Task { @MainActor in
            // 主图也在保护层里打开：AppKit 解码异常同样会让进程直接 abort
            var error: NSString?
            let loaded = IVCreateNSImage(url, &error)
            let loadedInfo = await ImageInfoLoader.load(url: url)

            guard token == loadToken else { return }

            image = loaded
            info = loadedInfo
            isLoading = false

            if loaded == nil {
                let reason = error.map { "（\($0)）" } ?? ""
                store.alertMessage = "无法打开「\(url.lastPathComponent)」\(reason)，文件可能已损坏或格式不受支持。"
            }
        }
    }

    // MARK: 拖放

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let collector = DropCollector()
        let group = DispatchGroup()

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var resolved: URL?
                if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolved = url
                } else if let nsURL = item as? NSURL {
                    resolved = nsURL as URL
                }
                if let resolved { collector.add(resolved) }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            let urls = collector.snapshot()
            guard !urls.isEmpty else { return }
            if store.hasImages {
                store.append(urls: urls)
            } else {
                store.load(urls: urls)
            }
        }
        return true
    }

    // MARK: 幻灯片

    private func startSlideshow() {
        stopSlideshow()
        guard store.items.count > 1 else {
            store.isSlideshow = false
            return
        }
        slideshowTimer = Timer.scheduledTimer(withTimeInterval: store.slideshowInterval, repeats: true) { _ in
            Task { @MainActor in
                store.goNext()
            }
        }
    }

    private func stopSlideshow() {
        slideshowTimer?.invalidate()
        slideshowTimer = nil
    }
}

// MARK: - 悬浮舞台
// 选中那张居中放大，其余照片压暗后按远近往两侧排开；点任意一张就切过去。

struct FloatingStage: View {
    @EnvironmentObject private var store: LibraryStore

    let image: NSImage?

    private struct SideEntry: Identifiable {
        let slot: Int
        let index: Int
        let item: ImageItem
        var id: Int { slot }
    }

    var body: some View {
        GeometryReader { geo in
            let cardW = min(geo.size.width * 0.46, 880)
            let cardH = min(geo.size.height * 0.82, 640)

            ZStack {
                ForEach(sideEntries) { entry in
                    sideCard(entry: entry, cardW: cardW, cardH: cardH)
                }
                centerCard(cardW: cardW, cardH: cardH)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(response: 0.42, dampingFraction: 0.85), value: store.selection)
        }
    }

    // 两侧最多各三张，绕回来取，图少时自动去重
    private var sideEntries: [SideEntry] {
        guard let sel = store.selection, store.items.count > 1 else { return [] }
        let count = store.items.count
        var used: Set<Int> = [sel]
        var result: [SideEntry] = []

        for slot in [-1, 1, -2, 2, -3, 3] {
            let raw = sel + slot
            let index = ((raw % count) + count) % count
            guard !used.contains(index) else { continue }
            used.insert(index)
            result.append(SideEntry(slot: slot, index: index, item: store.items[index]))
        }
        return result
    }

    private func sideCard(entry: SideEntry, cardW: CGFloat, cardH: CGFloat) -> some View {
        let rank = min(abs(entry.slot), 3)
        let sign: CGFloat = entry.slot < 0 ? -1 : 1
        let scales: [CGFloat] = [0.50, 0.38, 0.28]
        let widths = scales.map { cardW * 0.9 * $0 }
        let slotH = cardH * 0.9 * scales[rank - 1]
        let scale = scales[rank - 1]

        // 从中心卡边缘开始一张接一张往外排，超出窗口的部分自然被裁掉
        var offsetX = cardW * 0.5 + 12
        if rank > 1 {
            for i in 0..<(rank - 1) { offsetX += widths[i] + 12 }
        }
        offsetX += widths[rank - 1] / 2

        let opacity: [Double] = [0.82, 0.56, 0.34]

        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                store.selection = entry.index
            }
        } label: {
            SidePhoto(url: entry.item.url, slotW: widths[rank - 1], slotH: slotH)
                .frame(width: widths[rank - 1], height: slotH)
        }
        .buttonStyle(.plain)
        .offset(x: sign * offsetX, y: CGFloat(rank - 1) * 10)
        .opacity(opacity[rank - 1])
        .zIndex(Double(10 - rank))
        .help(entry.item.name)
    }

    private func centerCard(cardW: CGFloat, cardH: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return Group {
            if let image, image.size.width > 0, image.size.height > 0 {
                // 按实际显示尺寸贴合，边框和阴影才不会框住一圈空白
                let fit = min(cardW / image.size.width, cardH / image.size.height)
                let width = max(image.size.width * fit, 40)
                let height = max(image.size.height * fit, 40)

                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: width, height: height)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
                    .shadow(color: .black.opacity(0.68), radius: 42, y: 18)
            } else {
                shape
                    .fill(Color.primary.opacity(0.04))
                    .frame(width: cardW, height: cardH)
                    .overlay(ProgressView().controlSize(.small))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeOut(duration: 0.22)) { store.isImmersive = true }
        }
        .zIndex(20)
        .help("点击放大查看")
    }
}

// 两侧排队的照片：等缩略图解出来后按真实比例摆放，不裁切
struct SidePhoto: View {
    let url: URL
    let slotW: CGFloat
    let slotH: CGFloat

    @State private var aspect: CGFloat = 1.35

    var body: some View {
        let width = min(slotW, slotH * aspect)
        let height = max(width / aspect, 20)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        AsyncThumb(url: url, maxPixel: 900) { size in
            guard size.height > 0 else { return }
            let next = size.width / size.height
            if abs(next - aspect) > 0.01 {
                withAnimation(.easeOut(duration: 0.18)) { aspect = next }
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.fill(Color.scrim(0.4)))
        .overlay(shape.strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
        .saturation(0.5)
        .shadow(color: .black.opacity(0.5), radius: 14, y: 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 相册网格

struct PhotoGrid: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var options: ViewOptions

    private let columns = [GridItem(.adaptive(minimum: 132, maximum: 210), spacing: 14)]

    struct Entry: Identifiable {
        let index: Int
        let item: ImageItem
        var id: UUID { item.id }
    }

    struct DaySection: Identifiable {
        // 同一天可能出现不止一节（列表不按时间排时），id 必须带上起始序号
        let id: String
        let title: String
        let entries: [Entry]
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // 这段留白是滚动内容的一部分：照片可以滚到信息栏底下穿过去
                    Color.clear.frame(height: 74)

                    libraryHeader

                    ForEach(sections) { section in
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(section.entries) { entry in
                                GridCell(item: entry.item,
                                         index: entry.index,
                                         isSelected: entry.index == store.selection)
                                    .id(entry.index)
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.top, 24)
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: SectionOffsetKey.self,
                                    value: [section.id: geo.frame(in: .named("gridScroll")).minY]
                                )
                            }
                        )
                    }

                    Color.clear.frame(height: 46)
                }
            }
            .coordinateSpace(name: "gridScroll")
            .onPreferenceChange(SectionOffsetKey.self) { offsets in
                updateVisibleSection(offsets)
            }
            // 方向键换图时把选中格滚进视野
            .onChange(of: store.selection) { index in
                guard let index else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }

    // 图库抬头：一共多少张、跨度多少天，下面是来源文件夹
    private var libraryHeader: some View {
        VStack(alignment: .leading, spacing: store.sources.count > 1 ? 8 : 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("图库")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.95))

                Text(librarySummary)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.primary.opacity(0.42))

                Spacer()

                if store.sources.count > 1 {
                    Button {
                        store.addFolder()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .bold))
                            Text("文件夹")
                                .font(.system(size: 10.5))
                        }
                        .foregroundStyle(.primary.opacity(0.7))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .glassSurface(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("再添加一个文件夹（⌥⌘O）")
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)

            if store.sources.count > 1 {
                sourceChips
            }
        }
        .padding(.bottom, 4)
    }

    // 来源筛选：全部 / 每个文件夹
    private var sourceChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                sourceChip(title: "全部", count: store.count(in: nil), active: store.sourceFilter == nil) {
                    store.showAllSources()
                }
                ForEach(store.sources, id: \.self) { folder in
                    sourceChip(title: folder.lastPathComponent,
                               count: store.count(in: folder),
                               active: store.sourceFilter == folder) {
                        store.sourceFilter = folder
                    }
                    .contextMenu {
                        Button("只看这个文件夹") { store.sourceFilter = folder }
                        Button("从图库移除这个文件夹", role: .destructive) {
                            store.removeSource(folder)
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
        }
    }

    private func sourceChip(title: String, count: Int, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Text("\(count)")
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .opacity(0.55)
            }
            .foregroundStyle(active ? Color.primary : Color.primary.opacity(0.6))
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .glassSurface(Capsule(), tint: active ? Color.accentColor.opacity(0.3) : nil)
        }
        .buttonStyle(.plain)
        .help(title == "全部" ? "显示所有来源" : "只看这个文件夹")
    }

    private var librarySummary: String {
        let count = store.items.count
        guard count > 0 else { return "" }
        var text = "共 \(count) 张"
        if let first = store.items.map({ Calendar.current.startOfDay(for: $0.date) }).min(),
           let last = store.items.map({ Calendar.current.startOfDay(for: $0.date) }).max() {
            let days = Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0
            if days > 0 { text += " · 跨 \(days + 1) 天" }
        }
        return text
    }

    // 滚动时算出「信息栏下面压着的是哪一节」，把日期送到顶部信息栏
    private func updateVisibleSection(_ offsets: [String: CGFloat]) {
        guard !offsets.isEmpty else { return }
        let line: CGFloat = 74 + 20   // 信息栏下沿再往下一点
        let current = offsets.filter { $0.value <= line }.max { $0.value < $1.value }
        let chosen = current ?? offsets.min { $0.value < $1.value }
        guard let id = chosen?.key,
              let section = sections.first(where: { $0.id == id }) else { return }

        if options.sectionTitle != section.title || options.sectionCount != section.entries.count {
            options.sectionTitle = section.title
            options.sectionCount = section.entries.count
        }
    }

    // 按「同一天」切节，顺序跟列表一致，方向键换图的顺序也就不会错位
    private var sections: [DaySection] {
        var result: [DaySection] = []
        var bucket: [Entry] = []
        var currentDay: Date?

        func flush() {
            guard let day = currentDay, !bucket.isEmpty else { return }
            let key = "\(day.timeIntervalSince1970)-\(bucket.first?.index ?? 0)"
            result.append(DaySection(id: key, title: Self.dayTitle(day), entries: bucket))
            bucket = []
        }

        for (index, item) in store.items.enumerated() {
            let day = Calendar.current.startOfDay(for: item.date)
            if day != currentDay {
                flush()
                currentDay = day
            }
            bucket.append(Entry(index: index, item: item))
        }
        flush()
        return result
    }

    static func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "今天" }
        if cal.isDateInYesterday(day) { return "昨天" }

        let comps = cal.dateComponents([.year, .month, .day, .weekday], from: day)
        let weekday = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][(comps.weekday ?? 1) - 1]
        let thisYear = cal.component(.year, from: Date())

        if comps.year == thisYear {
            return "\(comps.month ?? 1)月\(comps.day ?? 1)日 \(weekday)"
        }
        return "\(comps.year ?? 0)年\(comps.month ?? 1)月\(comps.day ?? 1)日"
    }
}

struct GridCell: View {
    @EnvironmentObject private var store: LibraryStore

    let item: ImageItem
    let index: Int
    let isSelected: Bool

    @State private var hovering = false

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AsyncThumb(url: item.url, maxPixel: 560)
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.primary.opacity(hovering ? 0.35 : 0.06),
                        lineWidth: isSelected ? 2.5 : 1
                    )
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelected {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(6)
                        .background(.black.opacity(0.45), in: Circle())
                        .padding(6)
                }
            }
            .shadow(color: .black.opacity(hovering ? 0.45 : 0.2), radius: hovering ? 16 : 8, y: hovering ? 8 : 4)
            .scaleEffect(hovering ? 1.025 : 1)
            .animation(.easeOut(duration: 0.16), value: hovering)
            .onHover { hovering = $0 }
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            // 单击只回舞台；要放大，再点中间那张
            .onTapGesture {
                store.selection = index
                withAnimation(.easeOut(duration: 0.22)) { store.displayMode = .floating }
            }
            .help(item.name + "\n" + item.folder.lastPathComponent)
    }
}

// MARK: - 沉浸查看
// 满窗口的深色画布：滚轮/捏合缩放，拖动平移，左右切换上下一张。

struct ImmersiveView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var canvas: CanvasController
    @EnvironmentObject private var options: ViewOptions

    let image: NSImage?
    let info: ImageInfo?

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()

            ImageCanvas(image: image, itemID: store.currentItem?.id, controller: canvas)
                .ignoresSafeArea()

            if store.items.count > 1 {
                HStack {
                    navButton("chevron.left") { store.goPrevious() }
                    Spacer()
                    navButton("chevron.right") { store.goNext() }
                }
                .padding(.horizontal, 20)
            }

            VStack(spacing: 0) {
                header
                Spacer()
                footer
            }
        }
        .transition(.opacity)
        .zIndex(50)
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.currentItem?.name ?? "")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.95))
                    .lineLimit(1)
                HStack(spacing: 7) {
                    if let index = store.selection {
                        Text("\(index + 1) / \(store.items.count)").monospacedDigit()
                    }
                    if let info {
                        Text(info.dimensionText).monospacedDigit()
                        Text(info.sizeText)
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.primary.opacity(0.58))
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                chromeButton("minus.magnifyingglass", help: "缩小（⌘-）") { canvas.zoomOut() }
                chromeButton("plus.magnifyingglass", help: "放大（⌘=）") { canvas.zoomIn() }
                chromeButton("arrow.up.left.and.arrow.down.right", help: "适应窗口（⌘9）") { canvas.fitToWindow() }
                chromeButton("1.magnifyingglass", help: "实际大小（⌘0）") { canvas.actualSize() }
                chromeButton("rotate.left", help: "向左旋转（⇧⌘R）") { canvas.rotate(clockwise: false) }
                chromeButton(options.pinned ? "pin.fill" : "pin",
                             help: options.pinned ? "取消置顶" : "窗口置顶",
                             active: options.pinned) {
                    options.pinned.toggle()
                    applyWindowPin(options.pinned)
                }
                chromeButton("xmark", help: store.isTemporary ? "关闭（Esc）" : "退出放大（Esc）") {
                    withAnimation(.easeOut(duration: 0.2)) {
                        // 临时查看没有舞台层可退，直接收窗口
                        if store.isTemporary {
                            NSApp.keyWindow?.close()
                        } else {
                            store.isImmersive = false
                        }
                    }
                }
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        // 跟相册那条信息栏同一块玻璃，只是浮在照片上
        .glassSurface(RoundedRectangle(cornerRadius: 15, style: .continuous), clear: true)
        .shadow(color: .black.opacity(0.2), radius: 20, y: 9)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("← → 切换 · 滚轮/捏合缩放 · 拖动平移 · Esc 退出")
                .font(.system(size: 10.5))
                .foregroundStyle(.primary.opacity(0.72))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassSurface(Capsule(), clear: true)

            Spacer(minLength: 8)

            Text("\(canvas.zoomPercent)%")
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.85))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassSurface(Capsule(), clear: true)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }

    private func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.95))
                .frame(width: 44, height: 44)
                .glassSurface(Circle(), interactive: true, clear: true)
                .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 通用小件

/// 窗口置顶：对所有普通窗口生效（跳过面板），并把当前选择记进偏好，
/// 下次打开还是同样的状态
func applyWindowPin(_ on: Bool) {
    UserDefaults.standard.set(on, forKey: "PinWindow")
    for window in NSApp.windows where !(window is NSPanel) && window.contentView != nil {
        window.level = on ? .floating : .normal
    }
}

func chromeButton(_ symbol: String,
                  help: String,
                  active: Bool = false,
                  disabled: Bool = false,
                  action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .frame(width: 27, height: 27)
            .foregroundStyle(disabled ? Color.primary.opacity(0.25) : Color.primary.opacity(active ? 1 : 0.82))
            .background(Circle().fill(Color.primary.opacity(active ? 0.16 : 0)))
            .contentShape(Circle())
    }
    .buttonStyle(ChromeButtonStyle())
    .disabled(disabled)
    .help(help)
}

struct ChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.2 : 0))
            )
            .contentShape(Circle())
    }
}

struct SoftButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.primary.opacity(configuration.isPressed ? 0.72 : 0.95))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassSurface(Capsule(),
                          tint: prominent ? Color.accentColor.opacity(0.28) : nil,
                          interactive: true)
            .opacity(configuration.isPressed ? 0.86 : 1)
    }
}

// MARK: - 滚动位置跟踪

// 每一节把自己在滚动坐标系里的顶边报上来，信息栏据此知道该显示哪一天
struct SectionOffsetKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

// MARK: - 系统材质背景
// 跟 Finder 工具栏同款的毛玻璃：滚动内容从底下穿过时被糊住，
// 亮/暗主题自动跟随，系统开「降低透明度」时自动变实色。

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .headerView
    var blending: NSVisualEffectView.BlendingMode = .withinWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}

// MARK: - 滚轮 / 双指滑动切图

final class WheelSwitcher {
    private var accum: CGFloat = 0
    private var lastFire = Date.distantPast

    /// 返回 true 表示这次滚轮已经被拿去切图，别再往下传
    func handle(_ event: NSEvent, store: LibraryStore) -> Bool {
        guard store.displayMode == .floating,
              !store.isImmersive,
              store.items.count > 1 else { return false }

        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        guard dx != 0 || dy != 0 else { return false }

        if event.phase == .began { accum = 0 }

        // 横向双指滑动读 dx，普通滚轮读 dy；统一成「正数 = 下一张」
        accum += abs(dx) >= abs(dy) ? dx : -dy

        let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 110 : 4
        guard abs(accum) >= threshold else { return true }
        guard Date().timeIntervalSince(lastFire) > 0.14 else { return true }

        lastFire = Date()
        if accum > 0 { store.goNext() } else { store.goPrevious() }
        accum = 0
        return true
    }

    /// 沉浸查看里双指左右滑用来切图。
    /// 只吃「以横向为主」的触控板手势，竖向照旧留给画布平移；图片放大后不再接管，免得抢掉平移。
    func handleImmersive(_ event: NSEvent, store: LibraryStore, canSwipe: Bool) -> Bool {
        guard store.isImmersive, canSwipe, store.items.count > 1,
              event.hasPreciseScrollingDeltas,
              event.momentumPhase.isEmpty else { return false }

        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        guard abs(dx) > abs(dy) * 1.3, dx != 0 else { return false }

        if event.phase == .began { accum = 0 }
        accum += dx

        let threshold: CGFloat = 120
        guard abs(accum) >= threshold else { return true }
        guard Date().timeIntervalSince(lastFire) > 0.18 else { return true }

        lastFire = Date()
        // 方向跟舞台模式的双指横滑保持一致
        if accum > 0 { store.goNext() } else { store.goPrevious() }
        accum = 0
        return true
    }
}

// MARK: - 拖放收集器

private final class DropCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    func add(_ url: URL) {
        lock.lock()
        urls.append(url)
        lock.unlock()
    }

    func snapshot() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}
