import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: - 数据模型

struct ImageItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    /// 文件修改时间（取不到就用创建时间），相册视图按它分节
    let date: Date

    init(url: URL) {
        self.url = url
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modified = attrs?[.modificationDate] as? Date
        let created = attrs?[.creationDate] as? Date
        self.date = modified ?? created ?? Date.distantPast
    }

    var name: String { url.lastPathComponent }
    var ext: String { url.pathExtension.uppercased() }

    /// 所在文件夹，用来做「来源」筛选
    var folder: URL { url.deletingLastPathComponent().standardizedFileURL }
}

enum SortOrder: String, CaseIterable, Identifiable {
    case name = "name"
    case modified = "modified"
    case size = "size"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .name: return "按名称"
        case .modified: return "按修改日期"
        case .size: return "按文件大小"
        }
    }
}

// MARK: - 显示模式

enum DisplayMode: String, CaseIterable, Identifiable {
    case floating
    case grid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .floating: return "悬浮"
        case .grid: return "相册"
        }
    }

    var icon: String {
        switch self {
        case .floating: return "rectangle.on.rectangle"
        case .grid: return "square.grid.2x2"
        }
    }
}

// MARK: - 图片列表

final class LibraryStore: ObservableObject {
    /// 当前视图里的图（受来源筛选影响），选中、翻页、网格都盯着它
    @Published private(set) var items: [ImageItem] = []
    /// 图库里的全部图（多个文件夹叠在一起）
    private(set) var allItems: [ImageItem] = []
    /// 当前图库包含的来源文件夹
    @Published private(set) var sources: [URL] = []
    /// nil = 全部来源
    @Published var sourceFilter: URL? = nil {
        didSet {
            guard oldValue != sourceFilter else { return }
            rebuild(preserve: currentItem?.url)
        }
    }
    @Published var selection: Int? = nil
    @Published var sortOrder: SortOrder = .modified { didSet { resort() } }
    @Published var isSlideshow = false
    @Published var slideshowInterval: TimeInterval = 3
    @Published var alertMessage: String?
    @Published var displayMode: DisplayMode = .floating
    @Published var isImmersive = false

    static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "heic", "heif",
        "tif", "tiff", "bmp", "ico", "icns", "jp2", "psd", "avif"
    ]

    static var openPanelTypes: [UTType] {
        // Set 的遍历顺序每次启动都不一样，这里固定成有序去重结果，行为可复现
        var seen = Set<String>()
        return supportedExtensions
            .compactMap { UTType(filenameExtension: $0) }
            .filter { seen.insert($0.identifier).inserted }
            .sorted { $0.identifier < $1.identifier }
    }

    var currentItem: ImageItem? {
        guard let s = selection, items.indices.contains(s) else { return nil }
        return items[s]
    }

    var hasImages: Bool { !items.isEmpty }

    /// 某个来源文件夹里有多少张（folder 传 nil 表示全部）
    func count(in folder: URL?) -> Int {
        guard let folder else { return allItems.count }
        return allItems.reduce(0) { $0 + ($1.folder == folder ? 1 : 0) }
    }

    // MARK: 打开

    func openFiles() {
        let panel = NSOpenPanel()
        panel.title = "打开图片"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.resolvesAliases = true
        let types = Self.openPanelTypes
        if !types.isEmpty { panel.allowedContentTypes = types }
        if panel.runModal() == .OK {
            // 等面板的模态会话彻底退出后再开始读取，
            // 避免在 AppKit 收尾过程中一次性塞入大量数据
            let urls = panel.urls
            DispatchQueue.main.async { [weak self] in
                self?.load(urls: urls)
            }
        }
    }

    func openFolder() {
        let panel = NSOpenPanel()
        panel.title = "打开文件夹"
        panel.message = "可以按住 ⌘ 或 ⇧ 一次选多个文件夹"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if panel.runModal() == .OK {
            let urls = panel.urls
            DispatchQueue.main.async { [weak self] in
                self?.load(urls: urls)
            }
        }
    }

    /// 往当前图库里再加文件夹（不清空已有的）
    func addFolder() {
        let panel = NSOpenPanel()
        panel.title = "添加文件夹到图库"
        panel.message = "选中的文件夹会追加到现在的图库里"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if panel.runModal() == .OK {
            let urls = panel.urls
            DispatchQueue.main.async { [weak self] in
                self?.add(urls: urls)
            }
        }
    }

    func removeSource(_ folder: URL) {
        allItems.removeAll { $0.folder == folder }
        if sourceFilter == folder { sourceFilter = nil }
        recomputeSources()
        sortAll()
        rebuild(preserve: nil)
    }

    func showAllSources() {
        sourceFilter = nil
    }

    func load(urls: [URL]) {
        let collected = Self.collect(from: urls)

        guard !collected.isEmpty else {
            alertMessage = "没有找到支持的图片文件。\n支持 JPG、PNG、HEIC、WebP、GIF、TIFF、BMP 等格式。"
            return
        }

        allItems = collected.map { ImageItem(url: $0) }
        sortAll()
        recomputeSources()
        sourceFilter = nil
        rebuild(preserve: nil)
    }

    /// 往当前图库里追加（不清空）：可以是图片，也可以是文件夹，文件夹只展开一层
    func add(urls: [URL]) {
        let collected = Self.collect(from: urls)

        guard !collected.isEmpty else {
            alertMessage = "这里没有支持的图片文件。\n支持 JPG、PNG、HEIC、WebP、GIF、TIFF、BMP 等格式。"
            return
        }

        var seen = Set(allItems.map { $0.url.path })
        var added: [ImageItem] = []
        for url in collected where seen.insert(url.path).inserted {
            added.append(ImageItem(url: url))
        }

        guard !added.isEmpty else {
            alertMessage = "这些图片已经在图库里了。"
            return
        }

        allItems.append(contentsOf: added)
        sortAll()
        recomputeSources()

        // 新加的图不在当前筛选里就切回「全部」，否则看起来像没加进来
        if let filter = sourceFilter, added.contains(where: { $0.folder != filter }) {
            sourceFilter = nil
        }
        rebuild(preserve: added.first?.url)
    }

    func append(urls: [URL]) {
        add(urls: urls)
    }

    func clear() {
        allItems = []
        sources = []
        sourceFilter = nil
        items = []
        selection = nil
        isSlideshow = false
        isImmersive = false
    }

    // MARK: 导航

    /// 把选择前后移动 delta，越界时循环——滚轮连滑、按住方向键都不会卡在两端
    func step(_ delta: Int) {
        guard !items.isEmpty else { return }
        guard let s = selection else {
            selection = 0
            return
        }
        selection = ((s + delta) % items.count + items.count) % items.count
    }

    func goNext() { step(1) }

    func goPrevious() { step(-1) }

    func select(_ item: ImageItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            selection = index
        }
    }

    // MARK: 私有

    static func isImageFile(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    private func resort() {
        sortAll()
        rebuild(preserve: currentItem?.url)
    }

    private func sortAll() {
        guard !allItems.isEmpty else { return }

        switch sortOrder {
        case .name:
            allItems.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .modified:
            // 新的在前，图库分节才是连续的
            allItems.sort { $0.date > $1.date }
        case .size:
            allItems.sort { fileSize($0.url) > fileSize($1.url) }
        }
    }

    private func recomputeSources() {
        var seen = Set<String>()
        var list: [URL] = []
        for item in allItems where seen.insert(item.folder.path).inserted {
            list.append(item.folder)
        }
        sources = list
    }

    /// 按当前来源筛选重建 views
    private func rebuild(preserve url: URL?) {
        let keep = url ?? currentItem?.url

        if let filter = sourceFilter {
            items = allItems.filter { $0.folder == filter }
        } else {
            items = allItems
        }

        if let keep, let index = items.firstIndex(where: { $0.url.path == keep.path }) {
            selection = index
        } else if items.isEmpty {
            selection = nil
        } else if selection == nil || (selection ?? 0) >= items.count {
            selection = 0
        }
    }

    /// 把混合的图片 / 文件夹摊平成图片列表（文件夹只展开一层），按路径去重
    static func collect(from urls: [URL]) -> [URL] {
        var collected: [URL] = []

        for url in urls {
            let fileURL = url.standardizedFileURL
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory) else { continue }

            if isDirectory.boolValue {
                let contents = (try? FileManager.default.contentsOfDirectory(
                    at: fileURL,
                    includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                    options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
                )) ?? []
                collected.append(contentsOf: contents.filter { isImageFile($0) })
            } else if isImageFile(fileURL) {
                collected.append(fileURL)
            }
        }

        var seen = Set<String>()
        return collected.filter { seen.insert($0.path).inserted }
    }

    private func fileSize(_ url: URL) -> Int64 {
        let value = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        return Int64(value ?? 0)
    }
}

// MARK: - 缩略图缓存
// 只产出 CGImage（纯 Core Graphics 对象，可在后台线程安全创建与绘制），
// 不在这里碰 NSImage / AppKit；解码放在一条串行队列上，避免多选文件时并发爆开。

final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSURL, CGImage>()
    private let queue = DispatchQueue(label: "com.example.imageviewer.thumbnail", qos: .utility)
    /// 只在 queue 上访问：记录已经报过错的 URL，避免同一个坏文件刷屏
    private var reported: Set<String> = []

    private init() {
        cache.countLimit = 800
    }

    func cached(for url: URL) -> CGImage? {
        cache.object(forKey: url.standardizedFileURL as NSURL)
    }

    func thumbnail(for url: URL, maxPixel: CGFloat) async -> CGImage? {
        let key = url.standardizedFileURL as NSURL
        if let hit = cache.object(forKey: key) { return hit }

        let pixel = UInt(max(48, maxPixel))
        return await withCheckedContinuation { (continuation: CheckedContinuation<CGImage?, Never>) in
            queue.async {
                var error: NSString?
                let image = IVCreateThumbnail(url, pixel, &error)
                if let image {
                    self.cache.setObject(image, forKey: key)
                } else if let error, self.reported.insert(url.path).inserted {
                    // 单个文件解不出来不再让整个 App 挂掉，只记录一次
                    NSLog("缩略图失败 %@: %@", url.lastPathComponent, error)
                }
                continuation.resume(returning: image)
            }
        }
    }
}

// MARK: - 图片信息

struct ImageInfo {
    var url: URL
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var fileSize: Int64 = 0
    var colorModel: String = "—"
    var depth: String = "—"
    var dpi: String = "—"
    var format: String = "—"
    var modified: Date?

    var dimensionText: String {
        pixelWidth > 0 ? "\(pixelWidth) × \(pixelHeight)" : "—"
    }

    var sizeText: String {
        guard fileSize > 0 else { return "—" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: fileSize)
    }

    var modifiedText: String {
        guard let modified else { return "—" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: modified)
    }
}

enum ImageInfoLoader {
    static func load(url: URL) async -> ImageInfo {
        await Task.detached(priority: .utility) { () -> ImageInfo in
            var info = ImageInfo(url: url)

            // 同样走 ObjC 保护层：ImageIO 在后台线程抛异常会直接终止进程
            var error: NSString?
            if let raw = IVCopyImageProperties(url, &error) {
                if let number = raw[kCGImagePropertyPixelWidth as String] as? NSNumber {
                    info.pixelWidth = number.intValue
                }
                if let number = raw[kCGImagePropertyPixelHeight as String] as? NSNumber {
                    info.pixelHeight = number.intValue
                }
                if let model = raw[kCGImagePropertyColorModel as String] as? String {
                    info.colorModel = model
                }
                if let number = raw[kCGImagePropertyDepth as String] as? NSNumber {
                    info.depth = "\(number.intValue) 位"
                }
                if let number = raw[kCGImagePropertyDPIWidth as String] as? NSNumber {
                    info.dpi = "\(number.intValue) dpi"
                }
            } else if let error {
                NSLog("读取属性失败 %@: %@", url.lastPathComponent, error)
            }

            if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
                if let number = attributes[.size] as? NSNumber {
                    info.fileSize = number.int64Value
                }
                info.modified = attributes[.modificationDate] as? Date
            }

            let ext = url.pathExtension.uppercased()
            info.format = ext.isEmpty ? "—" : ext
            return info
        }.value
    }
}