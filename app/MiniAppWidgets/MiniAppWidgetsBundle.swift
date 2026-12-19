import SwiftUI
import WidgetKit

/// The widgets the person's Mini Apps bring. One kind holds them all: what each placed one shows is
/// in its settings (`MiniAppWidgetChoice`), since an app cannot add kinds while it runs.
@main
struct MiniAppWidgetsBundle: WidgetBundle {
    var body: some Widget {
        MiniAppWidget()
    }
}

struct MiniAppWidget: Widget {
    var body: some WidgetConfiguration {
        // iOS 16 兼容：AppIntentConfiguration（iOS 17+）改为 StaticConfiguration + TimelineProvider，
        // 不能挑选显示哪个 Mini App 小组件，显示索引里的第一个（iOS 17+ 的交互能力降级，见 IOS16_ADAPTATION.md）。
        StaticConfiguration(kind: MiniAppWidgetFiles.kind, provider: MiniAppWidgetProvider()) { entry in
            MiniAppWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("我的小组件")
        .description("你的 Mini App 自带的小组件。")
        .supportedFamilies(Self.families)
    }

    private static var families: [WidgetFamily] {
        // The wide extra-large one is the iPad's only.
        var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        if #available(iOS 27.0, *) { families.append(.systemExtraLargePortrait) }
        return families
    }
}

/// What a placed widget shows.
struct MiniAppWidgetEntry: TimelineEntry {
    enum Content {
        /// None chosen yet; `any`: whether there is one to choose.
        case choose(any: Bool)
        /// The one chosen is gone: its app was deleted, or no longer has it. Never another in its place.
        case gone
        /// Written for a later Fish Pocket.
        case tooNew(MiniAppWidgetInfo)
        /// Placed smaller than any size it was drawn for: the system offers every size to every widget.
        case size(MiniAppWidgetInfo)
        /// Its script is not here yet.
        case waiting(MiniAppWidgetInfo)
        /// `load` failed, and never worked before.
        case empty(MiniAppWidgetInfo)
        /// It has data, and drawing it failed.
        case failed(MiniAppWidgetInfo)
        /// It ran past its time: not run again until its script changes.
        case halted(MiniAppWidgetInfo)
        case picture(MiniAppWidgetPicture)
    }

    let date: Date
    let content: Content
    /// The widget's, for what a picture has to fill.
    var size = CGSize.zero
}

struct MiniAppWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> MiniAppWidgetEntry {
        MiniAppWidgetEntry(date: .now, content: .choose(any: true))
    }

    func getSnapshot(in context: Context, completion: @escaping (MiniAppWidgetEntry) -> Void) {
        Task {
            let index = MiniAppWidgetIndex.read()
            let size = Self.size(context.family)
            let info = index.widgets.first { $0.layout(for: size) != nil }
            guard let info else {
                completion(MiniAppWidgetEntry(date: .now, content: .choose(any: !index.widgets.isEmpty)))
                return
            }
            completion(await entries(info, index, context, atMost: 1).entries.first ?? MiniAppWidgetEntry(date: .now, content: .waiting(info)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MiniAppWidgetEntry>) -> Void) {
        Task {
            let index = MiniAppWidgetIndex.read()
            guard let info = index.widgets.first else {
                completion(Timeline(entries: [MiniAppWidgetEntry(date: .now, content: .choose(any: !index.widgets.isEmpty))], policy: .never))
                return
            }
            completion(await entries(info, index, context, atMost: MiniAppWidgetLimits.moments))
        }
    }

    private func entries(_ info: MiniAppWidgetInfo, _ index: MiniAppWidgetIndex, _ context: Context, atMost: Int) async -> Timeline<MiniAppWidgetEntry> {
        func only(_ content: MiniAppWidgetEntry.Content) -> Timeline<MiniAppWidgetEntry> {
            Timeline(entries: [MiniAppWidgetEntry(date: .now, content: content)], policy: .never)
        }
        guard !info.tooNew else { return only(.tooNew(info)) }
        let size = Self.size(context.family)
        guard let layout = info.layout(for: size) else { return only(.size(info)) }
        var state = MiniAppWidgetState.read(info)
        // Or it would hold up every widget here, each time.
        guard !state.halted else { return only(.halted(info)) }
        guard let code = MiniAppWidgetFiles.code.flatMap({ try? String(contentsOf: $0.appending(path: info.code + ".js"), encoding: .utf8) }) else { return only(.waiting(info)) }
        let drawing = await MiniAppWidgetDrawing.make(info, code: code, boot: index.boot, storage: MiniAppWidgetSharedData(app: info.app, quiet: true), size: layout,
                                                      area: MiniAppWidgetPictureView.area(context.displaySize), atMost: atMost, state: &state,
                                                      pictures: MiniAppWidgetFiles.pictures(info.app), log: MiniAppWidgetLog.writer(info))
        state.save(info)
        // What went wrong is in the log the agent reads.
        MiniAppWidgetFiles.tellApp()
        if drawing.halted { return only(.halted(info)) }
        let next = info.refresh.map { Date.now.addingTimeInterval(Double($0) * 60) } ?? .distantFuture
        guard !drawing.frames.isEmpty else {
            // The network being down, for one: tried again before long.
            return Timeline(entries: [MiniAppWidgetEntry(date: .now, content: state.data == nil ? .empty(info) : .failed(info))],
                            policy: .after(min(next, .now.addingTimeInterval(15 * 60))))
        }
        // Drawn again at the last moment these are for, or before that when it wants fresh data.
        return Timeline(entries: drawing.frames.map { MiniAppWidgetEntry(date: $0.date, content: .picture($0.picture), size: context.displaySize) },
                        policy: .after(min(next, drawing.until ?? .now.addingTimeInterval(3600))))
    }

    static func size(_ family: WidgetFamily) -> String {
        switch family {
        case .systemSmall: "small"
        case .systemMedium: "medium"
        // As tall as large and twice as wide: the same layout, with the room it has.
        case .systemLarge, .systemExtraLarge: "large"
        default: "extraLarge"
        }
    }
}
