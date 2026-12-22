import SwiftUI
import AppKit

// MARK: - 全局状态
// 菜单（.commands）不属于视图树，在这里直接读 @StateObject 会在启动构建菜单时出问题，
// 因此统一由一个进程内单例持有，视图和菜单拿到的是同一份对象。

final class AppState {
    static let shared = AppState()

    let store = LibraryStore()
    let canvas = CanvasController()
    let options = ViewOptions()

    private init() {
        // 出问题时把异常原因和调用栈打到 Xcode 控制台，方便定位
        NSSetUncaughtExceptionHandler { exception in
            let text = """
            Uncaught exception \(exception.name.rawValue): \(exception.reason ?? "(no reason)")
            \(exception.callStackSymbols.joined(separator: "\n"))
            """

            NSLog("%@", text)
            // 同时落盘一份，避免在 Xcode 之外运行时日志丢失
            let path = ProcessInfo.processInfo.environment["IV_CRASH_LOG"] ?? (NSTemporaryDirectory() + "ImageViewer-crash.log")
            try? text.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}

// MARK: - Finder 双击 / 「打开方式」交给它处理
// 系统只会给实现了 application(_:open:) 的应用投递文件；不实现的话，
// 即使 Info.plist 声明了图片类型，双击也是打开一个空窗口。

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 冷启动时 Finder 就把文件送进来了：用来拦住「顺手把图库也载入」的行为
    static var openedFilesAtLaunch = false

    func application(_ application: NSApplication, open urls: [URL]) {
        Self.openedFilesAtLaunch = true
        // 冷启动时窗口和 Store 都还在初始化，等这一圈主线程跑完再塞进去
        DispatchQueue.main.async {
            // 临时查看：只显示这几张，不并入图库、不加载图库
            AppState.shared.store.openTemporary(urls: urls)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // 临时查看的窗口关掉就等于用完这张图，直接退出，不留在 Dock 里空跑
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppState.shared.store.isTemporary
    }
}

@main
struct ImageViewerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private var state: AppState { AppState.shared }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state.store)
                .environmentObject(state.canvas)
                .environmentObject(state.options)
        }
        .defaultSize(width: 1080, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开图片…") { state.store.openFiles() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("打开文件夹…") { state.store.openFolder() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("添加文件夹到图库…") { state.store.addFolder() }
                    .keyboardShortcut("o", modifiers: [.command, .option])
            }

            CommandMenu("图像") {
                Button("上一张") { state.store.goPrevious() }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(state.store.items.count < 2)
                Button("下一张") { state.store.goNext() }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(state.store.items.count < 2)

                Divider()

                Button("放大") { state.canvas.zoomIn() }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(!state.store.hasImages)
                Button("缩小") { state.canvas.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(!state.store.hasImages)
                Button("适应窗口") { state.canvas.fitToWindow() }
                    .keyboardShortcut("9", modifiers: .command)
                    .disabled(!state.store.hasImages)
                Button("实际大小") { state.canvas.actualSize() }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(!state.store.hasImages)

                Divider()

                Button("向左旋转") { state.canvas.rotate(clockwise: false) }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(!state.store.hasImages)
                Button("向右旋转") { state.canvas.rotate(clockwise: true) }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(!state.store.hasImages)

                Divider()

                Button(state.store.isSlideshow ? "停止幻灯片" : "开始幻灯片") {
                    state.store.isSlideshow.toggle()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(state.store.items.count < 2)
            }

            CommandGroup(after: .sidebar) {
                Divider()

                Button("悬浮显示") { state.store.displayMode = .floating }
                    .keyboardShortcut("1", modifiers: .command)
                    .disabled(state.store.isTemporary)
                Button("相册显示") { state.store.displayMode = .grid }
                    .keyboardShortcut("2", modifiers: .command)
                    .disabled(state.store.isTemporary)

                Button(state.store.isImmersive ? "退出放大" : "放大查看") {
                    state.store.isImmersive.toggle()
                }
                .keyboardShortcut(.return, modifiers: [.command, .option])
                .disabled(!state.store.hasImages || state.store.isTemporary)

                Divider()

                Button(state.options.showInfo ? "隐藏图片信息" : "显示图片信息") {
                    state.options.showInfo.toggle()
                }
                .keyboardShortcut("i", modifiers: .command)

                Button(state.options.pinned ? "取消窗口置顶" : "窗口置顶") {
                    state.options.pinned.toggle()
                    applyWindowPin(state.options.pinned)
                }
                .keyboardShortcut("t", modifiers: .command)
            }
        }
    }
}