import Foundation
import Combine
import QuartzCore

enum IslandMode: String, CaseIterable {
    case systemNotch
}

enum IslandScreenMode: String, CaseIterable, Identifiable {
    case auto
    case primary
    case followCursor

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "自动（优先内置刘海屏）"
        case .primary: "仅主屏幕"
        case .followCursor: "跟随鼠标所在屏"
        }
    }
}

enum VibeGalleryAppearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
}

enum VibeGallerySourceMode: String, CaseIterable, Identifiable {
    case localFolder
    case externalService

    var id: Self { self }

    var title: String {
        switch self {
        case .localFolder: "本地文件夹（推荐）"
        case .externalService: "外部服务（如灵枢）"
        }
    }
}

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()
    private let defaults = UserDefaults.standard
    private static let minColumns = 3
    private static let maxColumns = 12

    // MARK: - 应用网格
    /// 应用图标尺寸（像素）
    @Published var iconSize: CGFloat {
        didSet { defaults.set(iconSize, forKey: Key.iconSize) }
    }
    /// 应用网格列数
    @Published var columns: Int {
        didSet {
            let clamped = Self.clampColumns(columns)
            if clamped != columns {
                columns = clamped
                return
            }
            defaults.set(columns, forKey: Key.columns)
        }
    }
    /// 应用图标间距（像素）
    @Published var iconSpacing: CGFloat {
        didSet { defaults.set(iconSpacing, forKey: Key.iconSpacing) }
    }

    // MARK: - 悬停触发
    /// 鼠标悬停触发区域宽度（像素）
    @Published var hoverZoneWidth: CGFloat {
        didSet { defaults.set(hoverZoneWidth, forKey: Key.hoverZoneWidth) }
    }
    /// 鼠标悬停触发区域高度（像素）
    @Published var hoverZoneHeight: CGFloat {
        didSet { defaults.set(hoverZoneHeight, forKey: Key.hoverZoneHeight) }
    }
    /// 触发区域纵向偏移（像素）— 正值向上移，0=紧贴刘海底部下方
    @Published var hoverZoneYOffset: CGFloat {
        didSet { defaults.set(hoverZoneYOffset, forKey: Key.hoverZoneYOffset) }
    }
    /// 进入触发区域的防抖延迟（秒）
    @Published var hoverEnterDelay: TimeInterval {
        didSet { defaults.set(hoverEnterDelay, forKey: Key.hoverEnterDelay) }
    }
    /// 离开后的隐藏延迟（秒）
    @Published var hideDelay: TimeInterval {
        didSet { defaults.set(hideDelay, forKey: Key.hideDelay) }
    }

    // MARK: - 跨机型与多屏定位
    /// 灵动岛显示在哪个屏幕
    @Published var islandScreenMode: IslandScreenMode {
        didSet { defaults.set(islandScreenMode.rawValue, forKey: Key.islandScreenMode) }
    }
    /// true 时按当前屏幕刘海/顶部自动定位，避免跨机型偏移错位
    @Published var useAutoPositioning: Bool {
        didSet { defaults.set(useAutoPositioning, forKey: Key.useAutoPositioning) }
    }
    /// 无刘海屏收起态是否隐藏顶部微小提示胶囊（播放音乐时仍会显示迷你音乐胶囊）
    @Published var hideCompactAnchorOnNotchless: Bool {
        didSet { defaults.set(hideCompactAnchorOnNotchless, forKey: Key.hideCompactAnchorOnNotchless) }
    }
    /// 全屏看视频或演示时提高触发门槛，防止顶部误触
    @Published var fullScreenGuardEnabled: Bool {
        didSet { defaults.set(fullScreenGuardEnabled, forKey: Key.fullScreenGuardEnabled) }
    }
    /// 是否已播放过首次启动的温和展开提示
    var hasShownWelcomePeek: Bool {
        get { defaults.bool(forKey: Key.hasShownWelcomePeek) }
        set { defaults.set(newValue, forKey: Key.hasShownWelcomePeek) }
    }

    // MARK: - 布局
    /// 整体向上偏移量（像素）— topBar + mainBody 一起往刘海方向移
    @Published var topBarYOffset: CGFloat {
        didSet { defaults.set(topBarYOffset, forKey: Key.topBarYOffset) }
    }
    /// 内容边距（像素）— 图标网格与岛屿左右/底部边缘的间距
    @Published var contentPadding: CGFloat {
        didSet {
            if bottomPadding != contentPadding {
                bottomPadding = contentPadding
            }
            defaults.set(contentPadding, forKey: Key.contentPadding)
        }
    }
    /// 内容上间距（像素）— 图标网格与刘海/岛屿顶部的距离
    @Published var contentTopPadding: CGFloat {
        didSet { defaults.set(contentTopPadding, forKey: Key.contentTopPadding) }
    }
    /// 底部间距（像素）— 图标网格与岛屿底部的间距
    @Published var bottomPadding: CGFloat {
        didSet { defaults.set(bottomPadding, forKey: Key.bottomPadding) }
    }
    /// 收缩态细线宽度（像素）
    @Published var compactWidth: CGFloat {
        didSet { defaults.set(compactWidth, forKey: Key.compactWidth) }
    }
    /// 收缩态细线高度（像素）
    @Published var compactHeight: CGFloat {
        didSet { defaults.set(compactHeight, forKey: Key.compactHeight) }
    }
    /// 顶部融合矩形高度（像素）— 需满足 height/(height+2*blur) > 0.47 才不会被滤镜吃掉
    @Published var topBarHeight: CGFloat {
        didSet {
            // 约束：topBarHeight >= max(27, blur * 1.77)
            let minHeight = max(27.0, ceil(gooeyBlurRadius * 1.77))
            if topBarHeight < minHeight {
                topBarHeight = minHeight
            }
            defaults.set(topBarHeight, forKey: Key.topBarHeight)
        }
    }
    /// gooey 滤镜高斯模糊半径（像素）
    @Published var gooeyBlurRadius: Double {
        didSet {
            // 联动：blur 增大时自动抬高 topBarHeight 以满足融合约束
            let minHeight = max(27.0, ceil(gooeyBlurRadius * 1.77))
            if topBarHeight < minHeight {
                topBarHeight = minHeight  // 触发 topBarHeight.didSet
            }
            defaults.set(gooeyBlurRadius, forKey: Key.gooeyBlurRadius)
        }
    }

    // MARK: - 收起音乐层校准
    /// true 时根据真实刘海自动计算紧凑音乐层尺寸；false 时使用下面的手动参数。
    @Published var compactBandAutoSize: Bool {
        didSet { defaults.set(compactBandAutoSize, forKey: Key.compactBandAutoSize) }
    }
    /// 手动总宽度（pt）。仅在 compactBandAutoSize=false 时生效。
    @Published var compactBandWidth: CGFloat {
        didSet { defaults.set(compactBandWidth, forKey: Key.compactBandWidth) }
    }
    /// 手动总高度（pt）。仅在 compactBandAutoSize=false 时生效。
    @Published var compactBandHeight: CGFloat {
        didSet { defaults.set(compactBandHeight, forKey: Key.compactBandHeight) }
    }
    /// 顶部两侧过渡圆角（pt）；0 表示自动值。
    @Published var compactBandTopRadius: CGFloat {
        didSet { defaults.set(compactBandTopRadius, forKey: Key.compactBandTopRadius) }
    }
    /// 底部两侧圆角（pt）；0 表示自动值。
    @Published var compactBandBottomRadius: CGFloat {
        didSet { defaults.set(compactBandBottomRadius, forKey: Key.compactBandBottomRadius) }
    }
    /// 收起音乐层垂直偏移（pt），正值向上。
    @Published var compactBandYOffset: CGFloat {
        didSet { defaults.set(compactBandYOffset, forKey: Key.compactBandYOffset) }
    }

    // MARK: - 自定义组件布局
    /// 展开态顶栏刘海左侧的组件 id 列表（有序）。
    @Published var topLeftComponents: [String] {
        didSet { defaults.set(topLeftComponents, forKey: Key.topLeftComponents) }
    }
    /// 展开态顶栏刘海右侧的组件 id 列表（有序）。
    @Published var topRightComponents: [String] {
        didSet { defaults.set(topRightComponents, forKey: Key.topRightComponents) }
    }
    /// 展开态内容区的组件 id 列表（有序，从上到下堆叠）。
    @Published var bodyComponents: [String] {
        didSet { defaults.set(bodyComponents, forKey: Key.bodyComponents) }
    }

    /// 新用户的默认槽位：左侧音乐摘要（绑定了播放器才放）、右侧性能摘要、内容区应用网格。
    private var defaultTopLeftComponents: [String] {
        mediaPlayerBundleID == nil ? [] : [IslandComponentRegistry.musicSummaryID]
    }

    private var defaultTopRightComponents: [String] {
        [IslandComponentRegistry.metricsSummaryID, IslandComponentRegistry.vibeCodingID, IslandComponentRegistry.settingsEntryID]
    }

    private var defaultBodyComponents: [String] {
        [IslandComponentRegistry.appGridID]
    }

    func components(in slot: IslandSlot) -> [String] {
        switch slot {
        case .topLeft: return topLeftComponents
        case .topRight: return topRightComponents
        case .body: return bodyComponents
        }
    }

    private func setComponents(_ ids: [String], in slot: IslandSlot) {
        switch slot {
        case .topLeft: topLeftComponents = ids
        case .topRight: topRightComponents = ids
        case .body: bodyComponents = ids
        }
    }

    /// 把组件加入/移动到某个槽位。同一槽位内不允许重复，插入位置越界时贴边。
    func moveComponent(id: String, from source: IslandSlot?, to destination: IslandSlot, at index: Int? = nil) {
        if let source, source != destination {
            setComponents(components(in: source).filter { $0 != id }, in: source)
        }
        let existing = components(in: destination)
        var insertion = min(max(index ?? existing.count, 0), existing.count)
        if source == destination,
           let originalIndex = existing.firstIndex(of: id),
           originalIndex < insertion {
            insertion -= 1
        }
        var list = existing.filter { $0 != id }
        insertion = min(max(insertion, 0), list.count)
        list.insert(id, at: insertion)
        setComponents(list, in: destination)
    }

    func removeComponent(id: String, from slot: IslandSlot) {
        setComponents(components(in: slot).filter { $0 != id }, in: slot)
    }

    func clearSlot(_ slot: IslandSlot) {
        setComponents([], in: slot)
    }

    /// 只恢复组件槽位，不动几何与动画参数。
    func resetComponentLayout() {
        topLeftComponents = defaultTopLeftComponents
        topRightComponents = defaultTopRightComponents
        bodyComponents = defaultBodyComponents
    }

    /// topBarWidth 始终为 expandedWidth 的 1.5 倍（硬约束，不可单独设置）
    var topBarWidth: CGFloat { expandedWidth * 1.5 }

    /// 展开态岛屿宽度 — 根据图标列数、尺寸、间距、内边距自动计算
    var expandedWidth: CGFloat {
        let cols = max(1, columns)
        let gridWidth = CGFloat(cols) * iconSize + CGFloat(cols - 1) * iconSpacing + contentPadding * 2
        return max(gridWidth, mediaPlayerBundleID == nil ? 0 : 430)
    }
    /// 内容实际顶部间距 — 预留顶部快捷按钮区域，避免小尺寸下与应用图标重叠
    var effectiveContentTopPadding: CGFloat {
        max(contentTopPadding, 34)
    }
    /// 展开态岛屿高度 — 根据内容区组件、间距、内边距自动计算
    var expandedHeight: CGFloat {
        bodyComponentsHeight + effectiveContentTopPadding + contentPadding
    }

    /// 内容区各组件高度合计（应用网格按实际行列数动态计算，组件间固定 10pt 间距）。
    var bodyComponentsHeight: CGFloat {
        var total: CGFloat = 0
        for (index, id) in bodyComponents.enumerated() {
            if index > 0 { total += 10 }
            total += IslandComponentRegistry.bodyHeight(for: id, iconGridHeight: iconGridHeight)
        }
        return total
    }

    /// 应用网格本身的高度，不包含上下内边距和音乐卡片。
    var iconGridHeight: CGFloat {
        let cols = max(1, columns)
        let visibleCount = AppStore.shared.visibleApps().count
        let rows = max(1, Int(ceil(Double(visibleCount) / Double(cols))))
        return CGFloat(rows) * iconSize + CGFloat(rows - 1) * iconSpacing
    }

    /// 仅恢复外观与布局参数，不影响快捷应用、开机启动或触发延迟。
    func restoreLayoutDefaults() {
        iconSize = 60
        columns = 6
        iconSpacing = 13
        contentPadding = 16
        contentTopPadding = 36
        bottomPadding = 16
        compactWidth = 140
        compactHeight = 1
        gooeyBlurRadius = 16
        compactBandAutoSize = true
        compactBandWidth = 300
        compactBandHeight = 38
        compactBandTopRadius = 0
        compactBandBottomRadius = 0
        compactBandYOffset = 0
        topBarHeight = 40
        topBarYOffset = 38
        compactCornerRadius = 2
        expandedCornerRadius = 16
        bulgeCornerRadius = 23
        useAutoPositioning = true
    }

    func restoreAnimationDefaults() {
        expandDuration = 0.5
        collapseDuration = 0.7
        revealDelay = 0.31
        contentFadeInDuration = 0.35
        contentFadeOutDuration = 0.08
        expandTimingCurve = "0.65, 0, 0.35, 1"
        collapseTimingCurve = "0.25, 0.1, 0.25, 1"
    }

    // MARK: - 动画
    /// 展开动画总时长（秒）
    @Published var expandDuration: TimeInterval {
        didSet { defaults.set(expandDuration, forKey: Key.expandDuration) }
    }
    /// 收起动画时长（秒）
    @Published var collapseDuration: TimeInterval {
        didSet { defaults.set(collapseDuration, forKey: Key.collapseDuration) }
    }
    /// 内容（应用图标）淡入延迟（秒）
    @Published var revealDelay: TimeInterval {
        didSet { defaults.set(revealDelay, forKey: Key.revealDelay) }
    }
    /// 鼓起阶段时长占展开总时长的比例（0.1–0.5）
    @Published var bulgeDurationRatio: Double {
        didSet { defaults.set(bulgeDurationRatio, forKey: Key.bulgeDurationRatio) }
    }
    /// 鼓起矩形宽度（像素）
    @Published var bulgeWidth: CGFloat {
        didSet { defaults.set(bulgeWidth, forKey: Key.bulgeWidth) }
    }
    /// 鼓起矩形高度（像素）
    @Published var bulgeHeight: CGFloat {
        didSet { defaults.set(bulgeHeight, forKey: Key.bulgeHeight) }
    }
    /// 内容淡入时长（秒）
    @Published var contentFadeInDuration: TimeInterval {
        didSet { defaults.set(contentFadeInDuration, forKey: Key.contentFadeInDuration) }
    }
    /// 内容淡出时长（秒）
    @Published var contentFadeOutDuration: TimeInterval {
        didSet { defaults.set(contentFadeOutDuration, forKey: Key.contentFadeOutDuration) }
    }
    // MARK: - 时间曲线（贝塞尔控制点，格式 "x1, y1, x2, y2"）
    /// 展开动画贝塞尔控制点，如 "0.65, 0, 0.35, 1"
    @Published var expandTimingCurve: String {
        didSet { defaults.set(expandTimingCurve, forKey: Key.expandTimingCurve) }
    }
    /// 收起动画贝塞尔控制点，如 "0.25, 0.1, 0.25, 1"
    @Published var collapseTimingCurve: String {
        didSet { defaults.set(collapseTimingCurve, forKey: Key.collapseTimingCurve) }
    }
    /// 展开动画 CAMediaTimingFunction（从字符串解析 4 个控制点）
    var expandTimingFunction: CAMediaTimingFunction {
        timingFunction(from: expandTimingCurve, fallback: (0.65, 0, 0.35, 1))
    }
    /// 收起动画 CAMediaTimingFunction（从字符串解析 4 个控制点）
    var collapseTimingFunction: CAMediaTimingFunction {
        timingFunction(from: collapseTimingCurve, fallback: (0.25, 0.1, 0.25, 1))
    }
    /// 解析 "x1, y1, x2, y2" 格式字符串为 4 个 Float，失败则用 fallback
    private func timingFunction(from str: String, fallback: (Float, Float, Float, Float)) -> CAMediaTimingFunction {
        let parts = str.split(separator: ",").compactMap { Float($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 4, (0...1).contains(parts[0]), (0...1).contains(parts[2]) {
            return CAMediaTimingFunction(controlPoints: parts[0], parts[1], parts[2], parts[3])
        }
        return CAMediaTimingFunction(controlPoints: fallback.0, fallback.1, fallback.2, fallback.3)
    }

    // MARK: - 圆角
    /// 收缩态圆角半径（像素）
    @Published var compactCornerRadius: CGFloat {
        didSet { defaults.set(compactCornerRadius, forKey: Key.compactCornerRadius) }
    }
    /// 展开态圆角半径（像素）
    @Published var expandedCornerRadius: CGFloat {
        didSet { defaults.set(expandedCornerRadius, forKey: Key.expandedCornerRadius) }
    }
    /// 鼓起态圆角半径（像素）
    @Published var bulgeCornerRadius: CGFloat {
        didSet { defaults.set(bulgeCornerRadius, forKey: Key.bulgeCornerRadius) }
    }

    // MARK: - 模式与 Vibe Coding 展柜
    @Published var mode: IslandMode {
        didSet { defaults.set(mode.rawValue, forKey: Key.mode) }
    }

    @Published var vibeGalleryAppearance: VibeGalleryAppearance {
        didSet { defaults.set(vibeGalleryAppearance.rawValue, forKey: Key.vibeGalleryAppearance) }
    }

    @Published var vibeGallerySourceMode: VibeGallerySourceMode {
        didSet { defaults.set(vibeGallerySourceMode.rawValue, forKey: Key.vibeGallerySourceMode) }
    }

    @Published var vibeGalleryFolderPath: String {
        didSet { defaults.set(vibeGalleryFolderPath, forKey: Key.vibeGalleryFolderPath) }
    }

    @Published var vibeGalleryExternalScriptPath: String {
        didSet { defaults.set(vibeGalleryExternalScriptPath, forKey: Key.vibeGalleryExternalScriptPath) }
    }

    @Published var vibeGalleryExternalPort: Int {
        didSet {
            let clamped = min(max(vibeGalleryExternalPort, 1024), 65535)
            if clamped != vibeGalleryExternalPort {
                vibeGalleryExternalPort = clamped
                return
            }
            defaults.set(vibeGalleryExternalPort, forKey: Key.vibeGalleryExternalPort)
        }
    }

    /// 展开 ~ 后的本地展柜文件夹路径（未设置时默认 ~/VibeCoding）
    var resolvedVibeGalleryFolderURL: URL {
        let trimmed = vibeGalleryFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = trimmed.isEmpty ? "~/VibeCoding" : trimmed
        let expanded = NSString(string: raw).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true)
    }

    var displayVibeGalleryFolderPath: String {
        let trimmed = vibeGalleryFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "~/VibeCoding" : trimmed
    }

    // MARK: - 系统
    /// 绑定的播放器 bundle identifier。nil 表示不显示音乐卡片。
    @Published var mediaPlayerBundleID: String? {
        didSet {
            if let mediaPlayerBundleID {
                defaults.set(mediaPlayerBundleID, forKey: Key.mediaPlayerBundleID)
            } else {
                defaults.set("", forKey: Key.mediaPlayerBundleID)
            }
        }
    }

    @Published var launchAtLoginEnabled: Bool {
        didSet {
            let actualValue = LoginItemManager.setEnabled(launchAtLoginEnabled)
            defaults.set(actualValue, forKey: Key.launchAtLoginEnabled)
            if actualValue != launchAtLoginEnabled {
                launchAtLoginEnabled = actualValue
            }
        }
    }

    /// 是否启用菜单栏图标收纳。关闭后会卸载收纳分隔符，并恢复已收纳图标。
    @Published var menuBarStashEnabled: Bool {
        didSet { defaults.set(menuBarStashEnabled, forKey: Key.menuBarStashEnabled) }
    }

    /// 是否在局域网内提供手机遥控页面。
    @Published var remoteControlEnabled: Bool {
        didSet { defaults.set(remoteControlEnabled, forKey: Key.remoteControlEnabled) }
    }

    // MARK: - AI 通知提醒
    /// 是否启用 AI 等待确认 / 完成灵动岛通知
    @Published var aiNotificationsEnabled: Bool {
        didSet { defaults.set(aiNotificationsEnabled, forKey: Key.aiNotificationsEnabled) }
    }
    /// 收到 AI 通知时是否同步推送到已连接的手机遥控端
    @Published var aiNotificationsSyncToMobile: Bool {
        didSet { defaults.set(aiNotificationsSyncToMobile, forKey: Key.aiNotificationsSyncToMobile) }
    }
    /// 收到 AI 通知时是否播放轻提示音
    @Published var aiNotificationsPlaySound: Bool {
        didSet { defaults.set(aiNotificationsPlaySound, forKey: Key.aiNotificationsPlaySound) }
    }
    /// 当前正在前台查看触发通知的同一对话页面时，自动免打扰不弹窗
    @Published var aiNotificationsSuppressInActivePage: Bool {
        didSet { defaults.set(aiNotificationsSuppressInActivePage, forKey: Key.aiNotificationsSuppressInActivePage) }
    }

    // MARK: - Key 定义
    private enum Key {
        // 应用网格
        static let iconSize = "iconSize"
        static let columns = "columns"
        static let iconSpacing = "iconSpacing"
        // 悬停触发
        static let hoverZoneWidth = "hoverZoneWidth"
        static let hoverZoneHeight = "hoverZoneHeight"
        static let hoverZoneYOffset = "hoverZoneYOffset"
        static let hoverEnterDelay = "hoverEnterDelay"
        static let hideDelay = "hideDelay"
        // 跨机型与多屏定位
        static let islandScreenMode = "islandScreenMode"
        static let useAutoPositioning = "useAutoPositioning"
        static let hideCompactAnchorOnNotchless = "hideCompactAnchorOnNotchless"
        static let fullScreenGuardEnabled = "fullScreenGuardEnabled"
        static let hasShownWelcomePeek = "hasShownWelcomePeek"
        // 布局
        static let topBarYOffset = "topBarYOffset"
        static let contentPadding = "contentPadding"
        static let contentTopPadding = "contentTopPadding"
        static let bottomPadding = "bottomPadding"
        static let compactWidth = "compactWidth"
        static let compactHeight = "compactHeight"
        static let topBarHeight = "topBarHeight"
        static let gooeyBlurRadius = "gooeyBlurRadius"
        static let compactBandAutoSize = "compactBandAutoSize"
        static let compactBandWidth = "compactBandWidth"
        static let compactBandHeight = "compactBandHeight"
        static let compactBandTopRadius = "compactBandTopRadius"
        static let compactBandBottomRadius = "compactBandBottomRadius"
        static let compactBandYOffset = "compactBandYOffset"
        // 动画
        static let expandDuration = "expandDuration"
        static let collapseDuration = "collapseDuration"
        static let revealDelay = "revealDelay"
        static let bulgeDurationRatio = "bulgeDurationRatio"
        static let bulgeWidth = "bulgeWidth"
        static let bulgeHeight = "bulgeHeight"
        static let contentFadeInDuration = "contentFadeInDuration"
        static let contentFadeOutDuration = "contentFadeOutDuration"
        // 时间曲线
        static let expandTimingCurve = "expandTimingCurve"
        static let collapseTimingCurve = "collapseTimingCurve"
        // 圆角
        static let compactCornerRadius = "compactCornerRadius"
        static let expandedCornerRadius = "expandedCornerRadius"
        static let bulgeCornerRadius = "bulgeCornerRadius"
        // 自定义组件布局
        static let topLeftComponents = "topLeftComponents"
        static let topRightComponents = "topRightComponents"
        static let bodyComponents = "bodyComponents"
        static let didAddVibeCodingEntryV1 = "didAddVibeCodingEntryV1"
        static let didAddSettingsEntryV1 = "didAddSettingsEntryV1"
        // 模式与 Vibe Coding
        static let mode = "islandMode"
        static let vibeGalleryAppearance = "vibeGalleryStandaloneThemeMode"
        static let vibeGallerySourceMode = "vibeGallerySourceMode"
        static let vibeGalleryFolderPath = "vibeGalleryFolderPath"
        static let vibeGalleryExternalScriptPath = "vibeGalleryExternalScriptPath"
        static let vibeGalleryExternalPort = "vibeGalleryExternalPort"
        static let didAutoLinkExternalVibeGalleryV1 = "didAutoLinkExternalVibeGalleryV1"
        // 系统
        static let mediaPlayerBundleID = "mediaPlayerBundleID"
        static let launchAtLoginEnabled = "launchAtLoginEnabled"
        static let menuBarStashEnabled = "menuBarStashEnabled"
        static let remoteControlEnabled = "remoteControlEnabled"
        // AI 通知提醒
        static let aiNotificationsEnabled = "aiNotificationsEnabled"
        static let aiNotificationsSyncToMobile = "aiNotificationsSyncToMobile"
        static let aiNotificationsPlaySound = "aiNotificationsPlaySound"
        static let aiNotificationsSuppressInActivePage = "aiNotificationsSuppressInActivePage"
        // 收纳应用（已废弃）
        static let pinnedAppBundleIDs = "pinnedAppBundleIDs"
        // 版本号
        static let settingsVersion = "settingsVersion"
    }

    private static let currentVersion = 11

    private static func clampColumns(_ value: Int) -> Int {
        min(max(value, minColumns), maxColumns)
    }

    private init() {
        let d = UserDefaults.standard
        d.removeObject(forKey: "appFilterMode")

        if d.integer(forKey: Key.settingsVersion) != Self.currentVersion {
            for key in [Key.iconSize, Key.columns, Key.iconSpacing,
                        Key.hoverZoneWidth, Key.hoverZoneHeight, Key.hoverZoneYOffset, Key.hoverEnterDelay, Key.hideDelay,
                        Key.topBarYOffset, Key.contentPadding, Key.contentTopPadding, Key.bottomPadding,
                        Key.compactWidth, Key.compactHeight, Key.topBarHeight, Key.gooeyBlurRadius,
                        Key.expandDuration, Key.collapseDuration, Key.revealDelay,
                        Key.bulgeDurationRatio, Key.bulgeWidth, Key.bulgeHeight,
                        Key.contentFadeInDuration, Key.contentFadeOutDuration,
                        Key.expandTimingCurve, Key.collapseTimingCurve,
                        Key.compactCornerRadius, Key.expandedCornerRadius, Key.bulgeCornerRadius,
                        Key.mode, Key.mediaPlayerBundleID, Key.launchAtLoginEnabled,
                        Key.menuBarStashEnabled, Key.remoteControlEnabled,
                        Key.pinnedAppBundleIDs] {
                d.removeObject(forKey: key)
            }
            d.set(Self.currentVersion, forKey: Key.settingsVersion)
        }

        // 应用网格
        iconSize = d.object(forKey: Key.iconSize) as? CGFloat ?? 60
        columns = Self.clampColumns(d.object(forKey: Key.columns) as? Int ?? 6)
        iconSpacing = d.object(forKey: Key.iconSpacing) as? CGFloat ?? 13
        // 悬停触发
        hoverZoneWidth = d.object(forKey: Key.hoverZoneWidth) as? CGFloat ?? 217
        hoverZoneHeight = d.object(forKey: Key.hoverZoneHeight) as? CGFloat ?? 7
        hoverZoneYOffset = d.object(forKey: Key.hoverZoneYOffset) as? CGFloat ?? 39
        hoverEnterDelay = d.object(forKey: Key.hoverEnterDelay) as? TimeInterval ?? 0
        hideDelay = d.object(forKey: Key.hideDelay) as? TimeInterval ?? 0.12
        // 跨机型与多屏定位
        islandScreenMode = IslandScreenMode(rawValue: d.string(forKey: Key.islandScreenMode) ?? "") ?? .auto
        useAutoPositioning = d.object(forKey: Key.useAutoPositioning) as? Bool ?? true
        hideCompactAnchorOnNotchless = d.object(forKey: Key.hideCompactAnchorOnNotchless) as? Bool ?? false
        fullScreenGuardEnabled = d.object(forKey: Key.fullScreenGuardEnabled) as? Bool ?? true
        // 布局
        topBarYOffset = d.object(forKey: Key.topBarYOffset) as? CGFloat ?? 38
        contentPadding = d.object(forKey: Key.contentPadding) as? CGFloat ?? 16
        contentTopPadding = d.object(forKey: Key.contentTopPadding) as? CGFloat ?? 36
        bottomPadding = d.object(forKey: Key.bottomPadding) as? CGFloat ?? 16
        compactWidth = d.object(forKey: Key.compactWidth) as? CGFloat ?? 140
        compactHeight = d.object(forKey: Key.compactHeight) as? CGFloat ?? 1
        topBarHeight = d.object(forKey: Key.topBarHeight) as? CGFloat ?? 40
        gooeyBlurRadius = d.object(forKey: Key.gooeyBlurRadius) as? Double ?? 16
        compactBandAutoSize = d.object(forKey: Key.compactBandAutoSize) as? Bool ?? true
        compactBandWidth = d.object(forKey: Key.compactBandWidth) as? CGFloat ?? 300
        compactBandHeight = d.object(forKey: Key.compactBandHeight) as? CGFloat ?? 38
        compactBandTopRadius = d.object(forKey: Key.compactBandTopRadius) as? CGFloat ?? 0
        compactBandBottomRadius = d.object(forKey: Key.compactBandBottomRadius) as? CGFloat ?? 0
        compactBandYOffset = d.object(forKey: Key.compactBandYOffset) as? CGFloat ?? 0
        // 动画
        expandDuration = d.object(forKey: Key.expandDuration) as? TimeInterval ?? 0.5
        collapseDuration = d.object(forKey: Key.collapseDuration) as? TimeInterval ?? 0.7
        revealDelay = d.object(forKey: Key.revealDelay) as? TimeInterval ?? 0.31
        bulgeDurationRatio = d.object(forKey: Key.bulgeDurationRatio) as? Double ?? 0.22
        bulgeWidth = d.object(forKey: Key.bulgeWidth) as? CGFloat ?? 76
        bulgeHeight = d.object(forKey: Key.bulgeHeight) as? CGFloat ?? 46
        contentFadeInDuration = d.object(forKey: Key.contentFadeInDuration) as? TimeInterval ?? 0.35
        contentFadeOutDuration = d.object(forKey: Key.contentFadeOutDuration) as? TimeInterval ?? 0.08
        expandTimingCurve = d.string(forKey: Key.expandTimingCurve) ?? "0.65, 0, 0.35, 1"
        collapseTimingCurve = d.string(forKey: Key.collapseTimingCurve) ?? "0.25, 0.1, 0.25, 1"
        // 圆角
        compactCornerRadius = d.object(forKey: Key.compactCornerRadius) as? CGFloat ?? 2
        expandedCornerRadius = d.object(forKey: Key.expandedCornerRadius) as? CGFloat ?? 16
        bulgeCornerRadius = d.object(forKey: Key.bulgeCornerRadius) as? CGFloat ?? 23
        // 模式与 Vibe Coding
        mode = IslandMode(rawValue: d.string(forKey: Key.mode) ?? "") ?? .systemNotch
        vibeGalleryAppearance = d.string(forKey: Key.vibeGalleryAppearance).flatMap(VibeGalleryAppearance.init(rawValue:))
            ?? d.string(forKey: "vibeGalleryStandaloneTheme").flatMap(VibeGalleryAppearance.init(rawValue:))
            ?? .system
        vibeGallerySourceMode = VibeGallerySourceMode(rawValue: d.string(forKey: Key.vibeGallerySourceMode) ?? "") ?? .localFolder
        vibeGalleryFolderPath = d.string(forKey: Key.vibeGalleryFolderPath) ?? "~/VibeCoding"
        vibeGalleryExternalScriptPath = d.string(forKey: Key.vibeGalleryExternalScriptPath) ?? ""
        let savedPort = d.object(forKey: Key.vibeGalleryExternalPort) as? Int ?? 3751
        vibeGalleryExternalPort = min(max(savedPort, 1024), 65535)
        // 系统
        if let savedPlayer = d.string(forKey: Key.mediaPlayerBundleID) {
            mediaPlayerBundleID = savedPlayer.isEmpty ? nil : savedPlayer
        } else {
            mediaPlayerBundleID = MediaPlayerOption.soda.rawValue
        }

        menuBarStashEnabled = d.object(forKey: Key.menuBarStashEnabled) as? Bool ?? true
        remoteControlEnabled = d.object(forKey: Key.remoteControlEnabled) as? Bool ?? false
        aiNotificationsEnabled = d.object(forKey: Key.aiNotificationsEnabled) as? Bool ?? true
        aiNotificationsSyncToMobile = d.object(forKey: Key.aiNotificationsSyncToMobile) as? Bool ?? true
        aiNotificationsPlaySound = d.object(forKey: Key.aiNotificationsPlaySound) as? Bool ?? false
        aiNotificationsSuppressInActivePage = d.object(forKey: Key.aiNotificationsSuppressInActivePage) as? Bool ?? true
        launchAtLoginEnabled = LoginItemManager.isEnabled

        topLeftComponents = []
        topRightComponents = []
        bodyComponents = []
        topLeftComponents = d.stringArray(forKey: Key.topLeftComponents) ?? defaultTopLeftComponents
        topRightComponents = d.stringArray(forKey: Key.topRightComponents) ?? defaultTopRightComponents
        bodyComponents = d.stringArray(forKey: Key.bodyComponents) ?? defaultBodyComponents
        if !d.bool(forKey: Key.didAddVibeCodingEntryV1) {
            let allPlaced = topLeftComponents + topRightComponents + bodyComponents
            if !allPlaced.contains(IslandComponentRegistry.vibeCodingID) {
                topRightComponents.append(IslandComponentRegistry.vibeCodingID)
            }
            d.set(true, forKey: Key.didAddVibeCodingEntryV1)
        }
        if !d.bool(forKey: Key.didAddSettingsEntryV1) {
            let allPlaced = topLeftComponents + topRightComponents + bodyComponents
            if !allPlaced.contains(IslandComponentRegistry.settingsEntryID) {
                topRightComponents.append(IslandComponentRegistry.settingsEntryID)
            }
            d.set(true, forKey: Key.didAddSettingsEntryV1)
        }
        // 若本地同级目录存在灵枢等伴生展柜服务，自动填充路径并一次性衔接历史数据源（不写死任何个人路径，开源环境默认仍走本地文件夹模式）
        if VibeCodingWindowController.resolveExternalScriptPath(from: vibeGalleryExternalScriptPath) == nil,
           let discoveredScript = VibeCodingWindowController.discoverExternalScriptPath() {
            vibeGalleryExternalScriptPath = discoveredScript
        }
        if !d.bool(forKey: Key.didAutoLinkExternalVibeGalleryV1),
           VibeCodingWindowController.resolveExternalScriptPath(from: vibeGalleryExternalScriptPath) != nil {
            vibeGallerySourceMode = .externalService
            d.set(true, forKey: Key.didAutoLinkExternalVibeGalleryV1)
        }
        d.removeObject(forKey: Key.pinnedAppBundleIDs)
    }

    /// 恢复所有参数到默认值（用于设置面板的「恢复默认」按钮）
    func restoreDefaults() {
        iconSize = 60
        columns = 6
        iconSpacing = 13
        hoverZoneWidth = 217
        hoverZoneHeight = 7
        hoverZoneYOffset = 39
        hoverEnterDelay = 0
        hideDelay = 0.12
        islandScreenMode = .auto
        useAutoPositioning = true
        hideCompactAnchorOnNotchless = false
        fullScreenGuardEnabled = true
        topBarYOffset = 38
        contentPadding = 16
        contentTopPadding = 36
        bottomPadding = 16
        compactWidth = 140
        compactHeight = 1
        gooeyBlurRadius = 16
        compactBandAutoSize = true
        compactBandWidth = 300
        compactBandHeight = 38
        compactBandTopRadius = 0
        compactBandBottomRadius = 0
        compactBandYOffset = 0
        topBarHeight = 40
        restoreAnimationDefaults()
        bulgeDurationRatio = 0.22
        bulgeWidth = 76
        bulgeHeight = 46
        compactCornerRadius = 2
        expandedCornerRadius = 16
        bulgeCornerRadius = 23
        mode = .systemNotch
        vibeGalleryAppearance = .system
        vibeGallerySourceMode = .localFolder
        vibeGalleryFolderPath = "~/VibeCoding"
        vibeGalleryExternalScriptPath = ""
        vibeGalleryExternalPort = 3751
        mediaPlayerBundleID = nil
        launchAtLoginEnabled = false
        menuBarStashEnabled = true
        remoteControlEnabled = false
        aiNotificationsEnabled = true
        aiNotificationsSyncToMobile = true
        aiNotificationsPlaySound = false
        aiNotificationsSuppressInActivePage = true
        resetComponentLayout()
    }
}
