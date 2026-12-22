# Photo Hub（macOS / SwiftUI）

一个原生 macOS 看图软件，SwiftUI + AppKit 混合实现，无任何第三方依赖。

## 运行

1. 需要 macOS 13 或更高版本、Xcode 15 或更高版本。
2. 双击 `ImageViewer.xcodeproj`，等 Xcode 载入完成。
3. 顶部选好 `My Mac` 后按 `⌘R` 运行；或 `⌘B` 只编译。
4. 想直接命令行构建：

```bash
xcodebuild -project ImageViewer.xcodeproj -scheme ImageViewer -configuration Debug build
```

首次打开如果提示签名问题，在 Target → Signing & Capabilities 里把 Team 选成你自己的 Apple ID（本项目用本地临时签名，不选也能直接运行）。

## 界面

三种看法，同一份列表：

- **悬浮显示（默认，⌘1）**：选中的那张居中悬浮、带阴影，其余照片压暗后按远近往左右两侧排队；点两侧任意一张就切过去。
- **相册显示（⌘2）**：图库式的方形网格，按日期分节（今天 / 昨天 / 12月15日 周二 …），抬头也就是那条玻璃栏，滚到哪天显示哪天；点任意一格先回到悬浮显示、把它摆到中间，再点中间那张才放大。
- **放大查看（⌥⌘↩ / 空格 / 点中间那张）**：满窗口画布，左右两侧是上一张 / 下一张圆钮，顶部是一条悬浮玻璃栏（文件名、序号、尺寸、体积 + 缩放/适应/旋转/关闭），底部是提示与缩放比例的玻璃胶囊；双指横滑或 ←/→ 切图，滚轮/捏合缩放，拖动平移，Esc 退出。

左右两侧没有固定侧栏了：顶部是一条悬浮胶囊栏（信息 + 操作按钮），底部是一根细长滚动条，可以点也可以拖。

## 功能

- 打开单个/多个图片，或整个文件夹（自动列出目录内支持的格式）
- **多个文件夹叠成一个图库**：⌥⌘O 或顶部「添加文件夹」把别的文件夹追加进来，重复的图自动去重；
  图库抬头会给出来源标签（全部 / 每个文件夹），点一下只看那一个，右键可以把它从图库移除
- 直接把图片或文件夹拖进窗口
- **图库会记住文件夹**：加进图库的文件夹存在偏好里，下次打开自动装回来；目录被删或改名会自动从记忆里清掉
- **窗口置顶**：顶部操作栏的图钉按钮（⌘T）让窗口浮在其它窗口之上，状态跨启动保留
- **双击图片 = 临时查看**：在 Finder 里双击（或用「打开方式」）直接用聚焦模式打开这一张，不并入图库、也不去扫图库，秒开；Esc 或右上角 × 收工
- 快速切图：键盘 ← / →、鼠标滚轮、触控板双指横滑，三种都能切
- 缩放：鼠标滚轮缩放（以指针位置为中心）、触控板双指捏合缩放、触控板双指平移
- 拖动平移，双击在「适应窗口 / 实际大小」之间切换
- 左右旋转 90°
- 幻灯片自动播放（默认 3 秒一张）
- 信息浮卡：像素尺寸、文件大小、色彩模式、位深、分辨率、修改时间
- 按修改日期（默认，新的在前）/ 名称 / 文件大小排序，相册模式下方向键换图会自动滚到选中格
- 图库分组：同一张卡片流按文件日期切成「一天一节」，节头显示日期与张数，滚动时吸附在顶部

支持格式：JPG / JPEG / PNG / GIF（首帧）/ HEIC / HEIF / WebP / TIFF / BMP / ICO / ICNS / JP2 / PSD / AVIF。

## 快捷键与手势

| 操作 | 快捷键 / 手势 |
| --- | --- |
| 打开图片 / 文件夹 | ⌘O / ⇧⌘O（面板里可多选文件夹） |
| 添加文件夹到图库 | ⌥⌘O |
| 上一张 / 下一张 | ← / →，或在画面里滚轮 / 双指横滑 |
| 跳到第一张 / 最后一张 | Home / End |
| 悬浮显示 / 相册显示 | ⌘1 / ⌘2 |
| 放大查看（进出） | ⌥⌘↩、空格，或点中间那张；Esc 退出 |
| 放大 / 缩小 | ⌘= / ⌘-，或滚轮 / 双指捏合（放大查看时） |
| 实际大小 / 适应窗口 | ⌘0 / ⌘9 |
| 向右 / 向左旋转 | ⌘R / ⇧⌘R |
| 幻灯片播放 / 停止 | ⌘↩ |
| 图片信息 | ⌘I |

## 代码结构

```
ImageViewer/
├── ImageViewer.xcodeproj
└── ImageViewer/
    ├── ImageViewerApp.swift      App 入口、菜单与快捷键
    ├── ContentView.swift         主界面：悬浮舞台、相册网格、沉浸查看、顶部悬浮栏、拖放
    ├── LibraryStore.swift        图片列表、排序、显示模式、打开面板、缩略图缓存、EXIF 信息
    ├── ImageCanvas.swift         可缩放/平移/旋转的画布（NSView 自绘）
    ├── Filmstrip.swift           缩略图（AsyncThumb）与底部滚动细条
    ├── InfoPanel.swift           信息浮卡
    ├── IVImageIO.h / .m          解码保护的 ObjC 层（捕获 ImageIO / AppKit 抛出的异常）
    ├── ImageViewer-Bridging-Header.h  把上面这层暴露给 Swift
    └── Assets.xcassets           应用图标与主题色
```

## 实现要点

- **画布**：自定义 `NSView` 自绘，`isFlipped = true`，用「缩放比例 + 图片中心偏移」两个状态描述视图。
  缩放时以鼠标位置为锚点做等比换算，保证指针下的像素不动；平移后按「图片大于窗口」与否分别做居中或边界约束，避免把图拖出屏幕。
- **区分设备**：`event.hasPreciseScrollingDeltas` 为真说明是触控板，用双指平移；否则是鼠标滚轮，用来缩放。
- **旋转**：在离屏 `NSBitmapImageRep` 里交给 `NSImage` 自己重绘，EXIF 方向和色彩空间由系统处理（直接转 `CGImage` 会把方向丢掉，横竖屏照片会歪）。
- **性能**：缩略图用 ImageIO 在一条串行队列上生成，缓存成 `CGImage` 直接交给 SwiftUI 绘制——整个过程不创建 AppKit 对象，多选几十上百张也不会在后台线程上碰 AppKit。
- **内存**：打开图片时不做 `CGImage` 强转，只保留 `NSImage` 的惰性解码，避免多张超大图一次性占满内存。
- **崩溃防护（重点）**：Objective-C 异常一旦在后台线程逃出去，运行时会直接 `terminate` 进程
  （调试器里表现为 `Thread N: abort with payload`，或者 `EXC_BAD_ACCESS` + `_Unwind_RaiseException`），
  而 Swift 无法 `catch` ObjC 异常。所以所有 ImageIO / AppKit 的解码调用都收敛到 `IVImageIO.m` 里，
  用 `@try/@catch` 兜住：坏文件只会得到 `nil` 加一句错误原因，右上方弹提示条，不会带崩整个 App。
- **方向键**：SwiftUI 菜单里给 `← / →` 配无修饰键的快捷键，AppKit 并不会派发（菜单上能看到、按下去没反应），
  所以方向键是在 `NSEvent` 的本地事件监视器里接管的，菜单项里的那两条只当快捷键提示。
- **多选打开**：面板选完文件后不在模态会话里立刻塞数据，而是等下一个 runloop 再开始读取；
  面板的 `allowedContentTypes` 也从无序的 Set 改成固定排序，保证每次启动行为一致。

## 这台机器上调试崩溃的坑（重要）

如果以后在 Xcode 里按 ⌘R 运行、多选一批图片打开后进程直接消失，控制台末尾出现：

```
Compiler failed to build request
Metal failed to build render pipeline  spec=PRGhAXb_BclrXhfu
Xe compiler unsupported serialized request
```

这不是图片解码的问题，也不是 App 代码抛异常，而是**本机 Intel Xe 显卡在「Metal API Validation」开启时编译
CoreAnimation 的渲染管线失败**，随后 CA 直接 `abort()` 掉整个进程（调试器里显示成 `abort_with_payload`
或 `EXC_BAD_ACCESS`，线程号随机，所以看起来像多线程 bug）。

验证方式：同一台机器、同样的 40 张图，开着校验的实例几秒内必崩，关掉校验的实例一切正常；
日志里 `(Metal) Metal API Validation Enabled` 出现与否，就是开关的判据：

```bash
log show --last 5m --predicate 'process == "ImageViewer"' --style compact \
  | grep -iE "Validation Enabled|Compiler failed|render pipeline"
```

工程里的修法有三层：

1. `ImageViewer/IVImageIO.m` 顶部的 `IVDisableMetalDebugLayer()` 构造器在 `main` 之前把
   `MTL_DEBUG_LAYER` 置 0，所以不管从 Xcode 还是双击启动，都不会进调试层。
2. 方案的 `enableGPUValidationMode` 也已设为 `0`（Edit Scheme → Run → Diagnostics 里能对应看到）。
3. 真要复现这个崩溃时，启动前加 `IV_ALLOW_METAL_VALIDATION=1` 放行即可。

## 排查用的隐藏开关

只在开发时用，正常使用不需要：

| 环境变量 | 作用 |
| --- | --- |
| `IV_AUTOLOAD=/某个目录` | 启动后自动导入该目录，方便压测多选场景 |
| `IV_STRESS=1` | 自动快速轮播所有图片 5 轮，模拟"打开一批后连续翻看" |
| `IV_CRASH_LOG=/某个路径` | 未捕获异常时把名字、原因、调用栈写到指定文件 |

Xcode 里在 Scheme → Run → Arguments → Environment Variables 里加即可。

## 已知限制

- 动图 GIF 只显示第一帧。
- 不支持 RAW 与 PDF 内页浏览。
- 只读取当前文件夹第一层，不递归子目录。
## 这台机器上的构建坑（actool / xcodebuild 崩溃）

如果 Xcode 报 `Failed to decode version info for '.../usr/bin/actool'`，或命令行 `xcodebuild`
直接 `Bus error: 10`，那不是工程的问题：这些工具一启动就崩在系统框架的代码页上
（崩溃日志里是 `EXC_BAD_ACCESS / SIGBUS / KERN_MEMORY_ERROR`），属于系统层面读不回代码页。

为了让工程在这种状态下也能编译，图标已经不再走 Assets.xcassets（资产目录必须由 actool 编译）：

- `ImageViewer/AppIcon.icns` 直接作为资源拷贝进 app；
- `INFOPLIST_KEY_CFBundleIconFile = AppIcon` 写进 Info.plist；
- Assets.xcassets 保留在工程里但**不再参与构建**，所以构建过程完全不调用 actool。

如果之后 actool 恢复正常、想改回资产目录，把 `Assets.xcassets` 加回 Resources 构建阶段，
再把 `INFOPLIST_KEY_CFBundleIconFile` 换回 `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` 即可。

## 外观（亮 / 暗 / 透明跟随系统）

界面不再写死深色，`.preferredColorScheme(.dark)` 已经去掉，全部交给系统：

- 文字、描边、图标用 `.primary` 派生，亮色主题自动反成黑色；
- 舞台底色、光晕、照片上的雾用动态 `NSColor`（`Color.stageTop / stageBottom / stageGlow / scrim(_:)`），
  系统切外观时立刻跟着换，不用重启；
- 顶栏、信息卡、日期节头用 `Material`（`.ultraThinMaterial`），系统打开「辅助功能 → 显示 → 降低透明度」
  时会自动退化成实色；
- 沉浸查看的画布用 `.windowBackgroundColor`，两侧排队照片的「压暗」在亮色下换成白色雾，
  效果从「变暗」变成「淡出」，逻辑一致。

想强制某个外观调试，可以在 Scheme 里加环境变量 `AppleInterfaceStyle=Dark`。

## 信息栏（日期入栏 + 毛玻璃）

相册模式下，滚到哪一天就把那一天写进顶部那条信息栏——「日期 · N 张」跟文件名、尺寸、体积排在同一行，
不再有吸顶的日期条：

- 每一节把自己在滚动坐标系里的顶边通过 `SectionOffsetKey` 上报，`PhotoGrid.updateVisibleSection`
  取「顶边 ≤ 信息栏下沿（内容顶部留白 74 + 20）里最靠下的那一节」，写进 `ViewOptions.sectionTitle / sectionCount`；
- 网格内容顶部留 74pt 空白（`Color.clear.frame(height: 74)`），照片因此在信息栏底下也能画出来；
- 信息栏底色是 `Material` 毛玻璃（`barMaterial`），滚动时照片从底下穿过被糊住，亮/暗自动跟随，
  系统开「降低透明度」时自动退化成实色。用 `NSVisualEffectView(.headerView)` 反而几乎不透，
  实测不如 `.thinMaterial` 透亮，故弃用（`VisualEffectBackground` 保留但不再使用）。

## Liquid Glass（macOS 26）

整套界面里所有“玻璃面”都走同一个入口：`View.glassSurface(_:tint:interactive:clear:)`。

- 在 macOS 26 上直接用系统的 Liquid Glass（`View.glassEffect`）——模糊更重、有边缘折射高光和柔和投影，
  亮/暗跟随系统，系统开「降低透明度」时自动退化成实色；
- 压在照片上的（沉浸查看顶栏、底部提示与缩放胶囊、左右圆形切图按钮）用 `.clear` 玻璃，更透；
- 相册/悬浮的顶栏、来源筛选 chips、图片信息面板、错误提示条用 `.regular` 玻璃；
- 部署目标仍是 macOS 13：更老的系统自动退回 `.ultraThinMaterial`，不会编译失败。

想临时对比老观感，加环境变量 `IV_GLASS=material` 启动即可退回毛玻璃。

### 沉浸查看（点开大图）的信息栏

不再是贴边文字 + 顶部/底部压暗渐变，改成和图库同款的悬浮胶囊：

- 顶栏：文件名 + 「N / 总数 · 尺寸 · 体积」在左，缩放/适应/实际大小/旋转/关闭在右，一整块玻璃浮在照片上；
- 底部：左边「← → 切换 · 滚轮/捏合缩放 · 拖动平移 · Esc 退出」，右边缩放百分比，各自一枚玻璃胶囊；
- 左右切换按钮是 44pt 的玻璃圆钮，压在照片上也看得清。

## 三种看图的层次（相册 → 舞台 → 聚焦）

- **相册**：缩略图按日期分节，竖着滚。点任意一张 → 回到**舞台**模式，把这张摆到中间；
- **舞台**：选中那张居中、其余压暗排在左右。点中间那张 → 进**聚焦**（满窗口）；
- **聚焦**：Esc 或右上 ✕ 退回舞台。

相册里不再有底部那条横向进度条——相册是竖着滚的，底下横着一条容易被当成滚动条（看着像「拖动会横向翻页」），
现在只在舞台模式显示它；相册滚动用系统自带的竖向滚动条。

## 双指横滑切图

- 舞台模式：双指左右滑 / 鼠标滚轮 = 上下一张；
- 聚焦模式：双指左右滑也切上下一张（新加）。只接管「以横向为主」的触控板手势，
  竖向手势仍交给画布平移；图片放大（非适应窗口）后不再接管，免得抢掉平移；惯性滑动不重复触发。
  实测用离屏 harness 跑 `WheelSwitcher`：dx>0 前进一张、dx<0 后退一张、竖向 0 次触发。

## 打包成 App

工程里带了一个 `打包成 App.command`，Finder 里双击就会：

1. 用 `xcodebuild -configuration Release` 出通用二进制（Intel + Apple Silicon）；
2. 组装成 `dist/Photo Hub.app`，ad-hoc 签名（本机、自己几台 Mac 都够用）；
3. 顺手做一个 `dist/Photo Hub.dmg`，打开后把 app 拖进「应用程序」即可。

命令行等价写法：

```bash
xcodebuild -project ImageViewer.xcodeproj -scheme ImageViewer \
           -configuration Release -derivedDataPath build/DerivedData build
```

几个和打包相关的设置（已在工程里配好）：

- `Info.plist` 改成工程内真实文件（`ImageViewer/Info.plist`），`GENERATE_INFOPLIST_FILE = NO`——
  因为 `INFOPLIST_KEY_CFBundleIconFile` 不在 Xcode 的注入白名单里，靠它写不进 `CFBundleIconFile`，
  Dock 里就会没有图标；现在图标走 plist 里的 `CFBundleIconFile = AppIcon` + `Resources/AppIcon.icns`；
- Bundle ID：`com.sonyma.photohub`；
- 版本号：`MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`（版本号看着改）；
- 最低系统：`MACOSX_DEPLOYMENT_TARGET = 13.0`。

### 想发给别人（不弹「无法验证开发者」）

ad-hoc 签名只在本机能直接开，别人第一次打开会提示未验证，需要在「系统设置 → 隐私与安全性」里点「仍要打开」。
要彻底干净，需要 Apple Developer 账号（付费）走 Developer ID：

1. Xcode → Product → Archive，Organizer 里 Distribute App → Developer ID → Export，导出 `.app`；
2. 公证：`xcrun notarytool submit PhotoHub.zip --keychain-profile <配置名> --wait`，
   成功后 `xcrun stapler staple "Photo Hub.app"`；
3. 再用 `hdiutil create -volname "Photo Hub" -srcfolder "Photo Hub.app" -ov -format UDZO "Photo Hub.dmg"` 出安装包。

（付费账号下，`打包成 App.command` 里把 `codesign --sign -` 换成你的 Developer ID 身份，
再加 `--options runtime --timestamp` 就是可分发的签名。）
