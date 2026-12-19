# Fish Pocket iOS 16.1 适配说明

> 基线：`imsai-sh/fish-pocket` 主分支提交 `837a826`（2026-12-18，版本 1.2.7 (12)，原部署目标 iOS 17.0）。
> 本适配把 App / LiveActivity / ShareExtension / MiniAppWidgets 的编译与运行目标降到 **iOS 16.1**，
> 产物面向 **TrollStore（巨魔）/ 侧载** 安装。
> **编译验证：未执行**（当前改造环境为 Linux，没有 Xcode 与 iOS SDK；SwiftUI 工程只能在 macOS + Xcode 27 上编译）。
> 文中「已改造」指源码级替换与静态扫描，不代表已通过 `xcodebuild`。

## 1. 关键决策

| 项 | 原值 | 适配后 | 说明 |
|---|---|---|---|
| `IPHONEOS_DEPLOYMENT_TARGET` | 17.0 | **16.1** | ActivityKit（Live Activity）要求 16.1；取 16.1 可覆盖绝大多数 iOS 16 设备。如必须 16.0，还要给全部 ActivityKit 代码再加一层 16.1 可用性守卫。 |
| Bundle ID | `com.wsw.dsh-ios` | **`com.wsw.fishpocket.ios16`** | 与原版共存，TrollStore 安装不会替换 App Store 版。 |
| App Group | `group.com.wsw.dsh-ios` | **`group.com.wsw.fishpocket.ios16`** | 随 Bundle ID 更换，供 Widget / Live Activity / 分享扩展共享数据。 |
| URL Scheme | `fishpocket` + `dsh` | **`fishpocket16`**（`dsh://` 置空） | 避免抢占原版 App 的深链与旧快捷指令。 |
| 显示名 | Fish Pocket | **Fish Pocket 16** | 便于与原版区分。 |
| Watch App (DshWatch) | 内嵌，watchOS 10 | **从工程移除** | watchOS 10 需要 iOS 17 配对；`app/Watch` 源码保留但不参与构建。 |
| 最低工具链 | Xcode 27（README） | 不变 | 项目使用 `@Entry`、`onGeometryChange` 等 Xcode 16+ 宏 / back-deploy API，仍需 Xcode 16 及以上；以 Xcode 27.2 为准。 |

## 2. 改造清单（源码级）

### 2.1 Observation（iOS 17 `@Observable`）→ Combine `ObservableObject`

`@Observable`（Observation 框架）是 iOS 17+ 运行时能力，无法 back-deploy，必须重写观察体系：

| 改动 | 说明 |
|---|---|
| `@Observable` 类声明改为 `ObservableObject`（约 80 个类） | 含本次主分支新增的 `MiniAppVisit`、`MiniAppWidgetSync`、`MiniAppWidgetLive`、`ScrollWatch`、`TimelineViewport` |
| 存储 `var` 补 `@Published`（`@ObservationIgnored` / `lazy` / 计算属性 / `let` 除外） | 约 470 行 |
| 删除 `import Observation` / `@ObservationIgnored` | 约 300 行 |
| `@Environment(Type.self)` → `@EnvironmentObject` | 约 270 行（含新增的 `RoomSearch.swift`） |
| `.environment(obj)` → `.environmentObject(obj)` / `.dshAppEnvironment(obj)` | 13 处 |
| `@State` 持有模型 → `@StateObject`；View 顶层 `let model` → `@ObservedObject` | 约 220 处 |
| `@Bindable` → `@ObservedObject` / `dshBinding` | 10 处 |
| `@State` 持有 **Optional** 模型 → `@OptionalObservedObject` | 13 行 |
| `withObservationTracking` → `Combine` 订阅（`dshWillChange`） | 8 处 |
| 子模型变化转发（AppModel 的 account / fishPocket / cordis / remote / sharedModel 等） | 7 类 |

- `Shared/IOS16Compat.swift` 提供 `OptionalObservedObject` / `ObservedBox`（可空 `@StateObject` 容器）、`dshWillChange`、`dshForwardChildChanges`、`dshOnChange` 等。
- iOS 17 的 `@Observable` 是属性级追踪；改为 `ObservableObject` 后是对象级 `objectWillChange`，刷新频率更高（性能降级、行为一致）。子模型通过转发保证「只观察父模型」的视图也能更新。

### 2.2 SwiftUI iOS 17+ API 替换

| 原 API | 适配方式 |
|---|---|
| `Animation.snappy/smooth/bouncy`（17） | 改为 `.spring(response:dampingFraction:)` / `.easeInOut(duration:)` |
| `withAnimation(.spring(.drawer))` / `Spring` 类型 | 改为 `.spring(response:0.35, dampingFraction:1)` |
| `.toolbarTitleDisplayMode(.inline)` | `.navigationBarTitleDisplayMode(.inline)` |
| `.topBarTrailing` / `.topBarLeading`（17） | `.navigationBarTrailing` / `.navigationBarLeading` |
| `.symbolEffect(...)` / `.contentTransition(.symbolEffect(...))` | 删除（iOS 16 无对应动画） |
| `.hoverEffect(.highlight)` / `contentShape(.hoverEffect, ...)` | 删除 / 改为普通 `contentShape` |
| `.scrollBounceBehavior(...)`（16.4+） | `.dshScrollBounceBehavior(...)`：iOS 16.4+ 走系统，16.0–16.3 无操作 |
| `.contentMargins(.horizontal, 20, for: .scrollContent)` | `.padding(.horizontal, 20)` |
| `.containerBackground(..., for: .widget)`（17） | 小组件内改为 `.background(...)` |
| `.defaultScrollAnchor(...)`（17） | 删除（初始滚动位置回退系统默认） |
| `.containerRelativeFrame(.vertical)`（17） | 在 `#available(iOS 17)` 下保留，iOS 16 用 `UIScreen.main.bounds.height` 近似 |
| `.onChange(of:) { old, new in }`（17 双参） | 去掉旧值参数改为单参；需要旧值的改为 `.dshOnChange(of:)`；`initial: true` 改为 `.dshOnChangeInitial(of:)` |
| `ContentUnavailableView`（17） | 在 `Shared/IOS16Compat.swift` 用同名兼容视图遮蔽 |
| `.scrollClipDisabled()`（17） | `.dshScrollClipDisabled()` |
| `.presentationCornerRadius` / `.presentationBackground` / `.presentationBackgroundInteraction` / `.presentationCompactAdaptation(.popover)`（16.4+） | 改为 `dshPresentation*` 包装：16.4+ 生效，iOS 16.0–16.3 无操作 |
| `.phaseAnimator`（17） | 改为状态 + `onChange` 触发动画 |
| `.navigationDestination(item:)`（17） | `.dshNavigationDestination(item:destination:)` |
| `.searchable(..., isPresented:)`（17） | 去掉 `isPresented`；`FilesView` 保留 iOS 17 分支，iOS 16 用常显搜索栏 |
| `.scrollIndicatorsFlash(onAppear:)`（17） | `.dshScrollIndicatorsFlash(onAppear:)`：iOS 17+ 生效 |
| `.toolbar(removing: .sidebarToggle)`（17） | `SidebarToggle` 加 `#available(iOS 17)`，iOS 16 保留系统按钮 |
| `@Entry` 宏（Xcode 16+） | 保留：展开为 `EnvironmentKey` 兼容代码，不依赖 iOS 18 运行时 |
| `onGeometryChange(for:of:action:)` | 保留（52 处，Apple 已 back-deploy 到 iOS 16） |
| `Tab(value:)` / `.tabViewStyle(.sidebarAdaptable)` / `.toolbar(removing:)` / `.inspector` / `.glassEffect` / `.scrollEdgeEffectStyle` | 原代码已在 `@available(iOS 18/26)` / `#available` 守卫内，保留 |
| `onScrollGeometryChange`（18） | 原代码均在 `if #available(iOS 18)` 内并有 iOS 16 回退分支，保留 |

### 2.3 UIKit / 系统框架 iOS 17+ API

| 原 API | 适配方式 |
|---|---|
| `AVAudioApplication.shared.recordPermission` / `requestRecordPermission()`（17） | `dshRecordPermission()` / `dshRequestRecordPermission()`：iOS 17+ 走原 API，iOS 16 走 `AVAudioSession` |
| `WKWebView.isInspectable`（16.4+） | 3 处加 `if #available(iOS 16.4, *)` |
| `registerForTraitChanges`（17） | `TabBarAppearanceFollower` 加 `if #available(iOS 17)`；iOS 16 跳过 |
| `EKEventStore.requestWriteOnlyAccessToEvents()`（17） | `dshRequestEventWriteAccess()`：iOS 16 用 `requestAccess(to: .event)` |
| `ActivityContent` / `AlertConfiguration` / `Activity.request(attributes:content:)` / `update(_ content)` / `end(_ content)`（16.2+） | 新增 `DshIOS/Core/ActivityCompat.swift`：iOS 16.1 用 `request(attributes:contentState:pushType:)` / `update(using:)` / `end(using:dismissalPolicy:)`；iOS 16.2+ 走原 API |
| `Button(intent:)`（17） | Live Activity 按钮：iOS 17+ 保留 App Intent 按钮；iOS 16 降级为提示文字。Mini App 小组件按钮：iOS 16 只显示内容不可点 |
| `AppIntentConfiguration` / `AppIntentTimelineProvider`（17） | `LiveActivity/MiniAppsWidget.swift` 标 `@available(iOS 17)`，iOS 16 用 `StaticConfiguration` + `TimelineProvider`。**新增的 `MiniAppWidgets` 扩展整体改为 `StaticConfiguration` + `TimelineProvider`**（见 2.4） |
| `WidgetConfigurationIntent`（17） | `Shared/MiniAppCatalog.swift` 与 `MiniAppWidgets/MiniAppWidgetIntents.swift` 的类型标 `@available(iOS 17.0, *)` |
| ControlWidget（18） / AlarmKit（26） | 原代码已有 `@available(iOS 18/26)`，保留 |
| Info.plist 日历/提醒权限键（17 改名） | `project.yml` 与 `app/DshIOS/Info.plist` 同时新增 `NSCalendarsUsageDescription`、`NSRemindersUsageDescription`（保留 FullAccess 键供 17+） |

### 2.4 主分支新增功能（相对参考基线）的额外适配

主分支在基线之后加入了 Mini App 小组件（`MiniAppWidgets` 扩展、`MiniAppWidgetKit`、`MiniAppWidgetInChat` 等）、群聊消息搜索（`RoomSearch`）等；这些新代码按同一原则补做适配：

- `MiniAppVisit` / `MiniAppWidgetSync` / `MiniAppWidgetLive` / `ScrollWatch` / `TimelineViewport`：`@Observable` → `ObservableObject`，读取它们的视图补 `@StateObject` / `@ObservedObject`。
- `RoomSearch`：`@Environment(AppModel.self)` → `@EnvironmentObject`，`searchable(isPresented:)` → 去掉 `isPresented`。
- `MiniAppWidgetInChat`：`.snappy` → `.spring(...)`，`.scrollBounceBehavior` → `.dshScrollBounceBehavior`。
- `MiniAppWidgets` 扩展（`MiniAppWidgetsBundle.swift`）：
  - `AppIntentConfiguration(kind:intent:provider:)` → `StaticConfiguration(kind:provider:)`，`AppIntentTimelineProvider` → `TimelineProvider`（`getSnapshot` / `getTimeline` 回调式）。
  - 去掉 `.contentMarginsDisabled()`（iOS 17+）与 `.promptsForUserConfiguration()`（iOS 18+）。
  - `MiniAppWidgetEntryView` 的 `.containerBackground(for: .widget)` → `.background(...)`。
  - `MiniAppWidgetIntents.swift` 的类型标 `@available(iOS 17.0, *)`（不再被引用）。
- `MiniAppWidgetKit/MiniAppWidgetPicture.swift`：`Button(intent:)` 加 `if #available(iOS 17.0, *)`，iOS 16 回退为 `inner`（不可点）。

## 3. 已知降级（视觉/交互）

1. `@Observable` 属性级刷新 → `ObservableObject` 对象级刷新：高频变化模型（流式输出、输入框）会带动更多视图重算，性能略降。
2. `.symbolEffect` / `.contentTransition(.symbolEffect)` 动画移除。
3. `defaultScrollAnchor` 移除：个别页面初始滚动位置可能与原版不同。
4. `containerRelativeFrame` 用屏幕高度近似：iPad / 分屏底部对齐可能不精确。
5. Live Activity 的 `Button(intent:)` 在 iOS 16 仅显示提示文字（审批/静音/挂断需在 App 内操作）。
6. Live Activity 里的 Mini Apps 小组件、以及新增的 Mini App 小组件扩展在 iOS 16 使用 `StaticConfiguration`：
   - 不能挑选显示哪个小组件（显示索引里的第一个），iOS 17+ 同样受此影响（统一改为静态配置以通过编译）。
   - 小组件内的 `<Button>` 不可点（iOS 16 无 AppIntent 按钮）。
   - 小组件默认内容边距由系统加上，画面比原版略小。
7. `searchable(isPresented:)` 在 iOS 16 无法程序化打开/关闭搜索栏。
8. `.scrollClipDisabled()`、`presentationCornerRadius` 等 16.4+ 修饰符在 iOS 16.0–16.3 无效果。
9. `registerForTraitChanges` 在 iOS 16 不执行：TabBar 外观跟随深色模式切换可能延后。
10. Watch App 不可用（iOS 16 配对的是 watchOS 9）。
11. iPad 侧栏的系统按钮无法用 `.toolbar(removing:)` 移除。

## 4. 构建与 TrollStore 安装

### 4.1 方式 A：GitHub Actions（无需 Mac）

1. 把本分支推送到自己的 GitHub 仓库。
2. Actions → **iOS 16.1 IPA (TrollStore)** → Run workflow（runner：`xcode-27`，与上游 `ios-build.yml` 相同）。
3. 下载 artifact `FishPocket16-ios16.1-unsigned`（含 `FishPocket16-ios16.1-unsigned.ipa`）。
4. 传到 iPhone，用 TrollStore（巨魔）打开安装（TrollStore 会做伪签名）。
5. 构建默认 `FISH_POCKET_API_URL=""`（隐藏 Fish Pocket 账号服务，避免伪签名下 App Attest / Sign in with Apple 校验失败）。

### 4.2 方式 B：macOS 本地构建（可带 ldid 预签）

```bash
# macOS + Xcode 27.2 + node 24 + xcodegen（cmake/uv 供 libgit2 构建）
brew install xcodegen ldid   # ldid 可选
bash scripts/build-ios16-ipa.sh
# 产物：build/FishPocket16-ios16.1-trollstore.ipa
```

脚本流程：预取 nodejs-mobile / Python / FFmpeg / libgit2 → 把预编译二进制的 `LC_BUILD_VERSION minos` 降到 16.1 并 ad-hoc 重签 → `scripts/build-engine.sh` → `xcodegen generate` → `xcodebuild -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO` → 若存在 `ldid`：按 `DshIOS.entitlements`、`DshLiveActivity.entitlements`、`DshShare.entitlements`、`DshMiniAppWidgets.entitlements`（展开 `$(DSH_APP_GROUP)`）伪签主二进制与扩展，并对 `Frameworks/*.framework` 做 ad-hoc 重签 → 打包 `Payload/` 为 IPA。

### 4.3 TrollStore 注意事项

- 独立 Bundle ID / App Group / Scheme 可与 App Store 原版共存。
- 伪签名下依赖 Apple 服务端校验的能力不可用：App Attest、Sign in with Apple、WeatherKit；本地权限（HealthKit / EventKit / App Group 等）可用。
- Release 的 `preBuildScripts` 要求 `FISH_POCKET_CONTENT_PRODUCER` 非空，脚本已传占位值 `FishPocket16`。
- App Group 要生效，entitlements 中的 `$(DSH_APP_GROUP)` 必须展开；`scripts/build-ios16-ipa.sh` 已处理，GitHub Actions 的未签名 IPA 由 TrollStore 安装时签名（若发现小组件 / 分享扩展读不到共享数据，改用本地 `ldid` 构建）。

## 5. 未验证项与首次编译时可能需要的微调

本环境无法运行 `swiftc`/`xcodebuild`，以下为首次在 macOS 编译时需确认的点：

1. **Swift 编译器类型推断/并发告警**：`Shared/IOS16Compat.swift` 中 `@ViewBuilder` 条件分支、`dshOnChange` 泛型闭包推断、`DshNavDestinationItemModifier` 泛型 ViewModifier。
2. **`@StateObject` / `@ObservedObject` 初始化**：自定义 `init` 里给包装属性赋值需写成 `_model = ObservedObject(wrappedValue: model)`（参考基线已处理 3 处）。
3. **`@OptionalObservedObject`**：自定义 `DynamicProperty` 内嵌 `@StateObject`，若特定 Swift 版本表现异常，可在视图里拆成「有/无模型」两个子视图。
4. **ActivityKit 16.1 旧 API**：`Activity.request(attributes:contentState:pushType:)`、`update(using:)`、`end(using:dismissalPolicy:)` 的参数标签以 Xcode 27 SDK 为准。
5. **`onGeometryChange` / `@Entry`**：依赖 Xcode 16+ 的 back-deployment / 宏展开；若编译器仍提示 iOS 17+ 不可用，需为 52 处 `onGeometryChange` 加 `#available(iOS 17)` 回退。
6. **`ContentUnavailableView` 兼容视图**：同名遮蔽 SwiftUI 类型；若 Swift 报歧义，可改名为 `DshContentUnavailableView` 并全局替换 43 处调用。
7. **`WidgetBundle` 的 `if #available`**：`LiveActivity/DshLiveActivity.swift` 的 builder 内有条件分支，参考移植已验证为可用写法；新增的 `MiniAppWidgetsBundle` 只有单一 widget，无条件分支。
8. **`MiniAppWidgets` 扩展**：`TimelineProvider` 回调里的 `Task` 需要 `Sendable` 捕获；若 Swift 并发检查报错，可把 `MiniAppWidgetProvider` 标 `@MainActor` 或在回调内直接调用同步辅助函数。
9. **`MiniAppWidgetLive` / `ScrollWatch` 的 `@StateObject ... = .shared`**：与工程内已有的 `@StateObject private var notice = MiniAppNotice.shared` 写法一致。

## 6. 新增/修改的关键文件

新增：
- `app/Shared/IOS16Compat.swift` — 兼容层（ContentUnavailableView、DshScrollBounceBehavior、OptionalObservedObject/ObservedBox、dshOnChange/dshOnChangeInitial/dshOnChangeValue、dshWillChange/dshForwardChildChanges、dshBinding、iOS 16.4/17 修饰符包装、dshNavigationDestination、dshRecordPermission、dshRequestEventWriteAccess 等）
- `app/DshIOS/Core/ActivityCompat.swift` — ActivityKit iOS 16.1 兼容包装
- `app/DshIOS/Core/BottomDocksEnvironment.swift`、`app/DshIOS/Core/WebStoreCompat.swift`、`app/DshIOS/Views/PathBooleanCompat.swift`
- `app/DshIOS/{en,es,ja,ko,zh-Hans,zh-Hant}.lproj/AppShortcuts.strings` — iOS 16 用的 App Shortcuts 文案（替代 iOS 17 的 String Catalog）
- `scripts/build-ios16-ipa.sh` — macOS 构建 + ldid 伪签 + IPA 打包脚本
- `.github/workflows/ios16-ipa.yml` — GitHub Actions macOS 构建 workflow（手动触发）
- `IOS16_ADAPTATION.md` — 本文档

修改（约 200 个文件）：
- `app/project.yml`（部署目标 16.1、Bundle ID / App Group / Scheme / 显示名、移除 Watch target、Share sources 增加兼容层、排除 AppShortcuts.xcstrings、Info.plist 新增两枚旧权限键）
- `app/DshIOS/Info.plist`（同步 `NSCalendarsUsageDescription`、`NSRemindersUsageDescription`）
- `app/DshIOS/**`、`app/Shared/**`、`app/LiveActivity/**`、`app/ShareExtension/**`、`app/MiniAppWidgets/**`、`app/MiniAppWidgetKit/**` 下大量 Swift 源码
- `scripts/build-libgit2.sh`（iOS 部署目标 16.1）

## 7. 验证状态

| 项目 | 状态 |
|---|---|
| 源码级 API 替换 + 静态扫描（@Observable / @Environment(Type.self) / 双参 onChange / iOS 17 修饰符） | 已完成 |
| Swift 语法解析（tree-sitter-swift，对比主分支无新增语法错误） | 已完成 |
| `xcodegen generate` + `xcodebuild` 编译 | **未执行**（需 macOS + Xcode 27） |
| 真机 / TrollStore 安装运行 | **未执行** |
| 单元测试 | **未执行** |
