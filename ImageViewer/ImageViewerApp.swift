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

@main
struct ImageViewerApp: App {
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
                Button("相册显示") { state.store.displayMode = .grid }
                    .keyboardShortcut("2", modifiers: .command)

                Button(state.store.isImmersive ? "退出放大" : "放大查看") {
                    state.store.isImmersive.toggle()
                }
                .keyboardShortcut(.return, modifiers: [.command, .option])
                .disabled(!state.store.hasImages)

                Divider()

                Button(state.options.showInfo ? "隐藏图片信息" : "显示图片信息") {
                    state.options.showInfo.toggle()
                }
                .keyboardShortcut("i", modifiers: .command)
            }
        }
    }
}