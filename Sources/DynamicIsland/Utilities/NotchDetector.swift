import AppKit

struct NotchArea {
    let frame: CGRect
    let anchor: CGPoint
    let screenWidth: CGFloat
    let screenFrame: CGRect
    let topInset: CGFloat

    var isNotched: Bool { topInset > 0 }
}

/// 收起态紧凑内容带的几何结果，坐标为 AppKit point（不是物理像素）。
struct CompactBand {
    let frame: CGRect
    /// 顶部两侧过渡圆角。
    let topRadius: CGFloat
    /// 底部两个凸圆角，决定「像不像刘海」。
    let bottomRadius: CGFloat
    /// 刘海本身的 frame，用于区分物理缺口与两侧可见内容区。
    let notchFrame: CGRect
}

enum NotchDetector {
    /// 收起态在物理刘海左右各留出的内容宽度，保证头像、进度环和波形不被摄像头区域遮住。
    static let compactSideExtension: CGFloat = 34
    /// 原生刘海的底部凸圆角约为高度的 0.28。顶部贴着屏幕边缘，不能切出内收圆角。
    static let notchBottomRadiusRatio: CGFloat = 0.28

    /// 由刘海几何推导收起态紧凑内容带。
    /// - 有刘海屏：宽度取「刘海宽度 / 调用方加宽 / 内容宽度」的最大值，纵向等于刘海高度。
    /// - 无刘海屏：播放音乐时渲染 24pt 高的顶部迷你音乐胶囊，保证 iMac / 外接屏也能看到收起态音乐反馈。
    static func compactBand(
        notch: NotchArea,
        baseWidth: CGFloat,
        limitWidth: CGFloat,
        sideExtension: CGFloat = compactSideExtension,
        contentWidth: CGFloat = 0,
        widthOverride: CGFloat? = nil,
        heightOverride: CGFloat? = nil,
        topRadiusOverride: CGFloat? = nil,
        bottomRadiusOverride: CGFloat? = nil,
        verticalOffset: CGFloat = 0
    ) -> CompactBand? {
        let minWidth: CGFloat = 24
        guard limitWidth >= minWidth else { return nil }

        if notch.topInset > 0, notch.frame.width > 0, notch.frame.height > 0 {
            let height = min(max(heightOverride ?? notch.frame.height, 1), notch.screenFrame.height)
            let autoWidth = max(baseWidth, notch.frame.width + sideExtension * 2, contentWidth)
            let width = min(max(widthOverride ?? autoWidth, minWidth), limitWidth)
            let maxX = max(notch.screenFrame.minX, notch.screenFrame.maxX - width)
            let x = min(max(notch.anchor.x - width / 2, notch.screenFrame.minX), maxX)
            return CompactBand(
                frame: CGRect(x: x, y: notch.frame.maxY - height + verticalOffset, width: width, height: height),
                topRadius: min(max(topRadiusOverride ?? 0, 0), min(width / 2, height)),
                bottomRadius: min(max(bottomRadiusOverride ?? height * notchBottomRadiusRatio, 0), min(width / 2, height)),
                notchFrame: notch.frame
            )
        }

        // 无刘海屏：紧凑迷你音乐胶囊（顶部贴边，高 24pt）
        let height = min(max(heightOverride ?? 24, 18), 38)
        let autoWidth = max(168, contentWidth)
        let width = min(max(widthOverride ?? autoWidth, 120), limitWidth)
        let maxX = max(notch.screenFrame.minX, notch.screenFrame.maxX - width)
        let x = min(max(notch.anchor.x - width / 2, notch.screenFrame.minX), maxX)
        let syntheticNotch = CGRect(x: notch.anchor.x - 40, y: notch.screenFrame.maxY - height, width: 80, height: height)
        return CompactBand(
            frame: CGRect(x: x, y: notch.screenFrame.maxY - height + verticalOffset, width: width, height: height),
            topRadius: min(max(topRadiusOverride ?? 0, 0), min(width / 2, height)),
            bottomRadius: min(max(bottomRadiusOverride ?? 10, 0), min(width / 2, height)),
            notchFrame: syntheticNotch
        )
    }

    static func current() -> NotchArea {
        guard let screen = targetScreen() else {
            let fallback = CGRect(x: 0, y: 0, width: 1440, height: 900)
            return NotchArea(
                frame: CGRect(x: fallback.midX - 110, y: fallback.maxY, width: 220, height: 0),
                anchor: CGPoint(x: fallback.midX, y: fallback.maxY),
                screenWidth: fallback.width,
                screenFrame: fallback,
                topInset: 0
            )
        }
        return current(on: screen)
    }

    static func current(on screen: NSScreen) -> NotchArea {
        let frame = screen.frame
        let safeTopInset = max(screen.safeAreaInsets.top, 0)
        let inferred = inferredNotch(on: screen)
        let width = inferred?.width ?? 220
        let topInset = inferred?.height ?? safeTopInset
        let y = frame.maxY - topInset
        let x = inferred?.minX ?? (frame.midX - width / 2)
        return NotchArea(
            frame: CGRect(x: x, y: y, width: width, height: topInset),
            anchor: CGPoint(x: x + width / 2, y: y),
            screenWidth: frame.width,
            screenFrame: frame,
            topInset: topInset
        )
    }

    /// 检测目标屏幕当前是否处于全屏模式（菜单栏自动隐藏，visibleFrame 与 frame 顶边重合）。
    static func isFullScreen(on screen: NSScreen? = nil) -> Bool {
        guard let target = screen ?? targetScreen() else { return false }
        let topGap = abs(target.frame.maxY - target.visibleFrame.maxY)
        let heightGap = abs(target.frame.height - target.visibleFrame.height)
        return topGap < 1.0 && heightGap < 1.0
    }

    /// 按用户设置选择灵动岛的目标屏幕：
    /// - `.auto`：优先内置带刘海的屏幕，无刘海时回退主屏幕
    /// - `.primary`：始终固定系统主屏幕
    /// - `.followCursor`：跟随鼠标当前所在屏幕
    static func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        switch SettingsStore.shared.islandScreenMode {
        case .primary:
            return screens.first
        case .auto:
            if let notched = screens.first(where: { hasNotch(on: $0) }) {
                return notched
            }
            return screens.first
        case .followCursor:
            let loc = NSEvent.mouseLocation
            return screens.first(where: { NSMouseInRect(loc, $0.frame, false) }) ?? screens.first
        }
    }

    static func mainScreen() -> NSScreen? {
        targetScreen()
    }

    static func hasNotch(on screen: NSScreen) -> Bool {
        inferredNotch(on: screen) != nil || screen.safeAreaInsets.top > 0
    }

    private static func inferredNotch(on screen: NSScreen) -> (minX: CGFloat, width: CGFloat, height: CGFloat)? {
        guard let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea,
              left.maxX > screen.frame.minX,
              right.minX < screen.frame.maxX,
              right.minX > left.maxX else { return nil }

        let gapWidth = right.minX - left.maxX
        let gapHeight = min(left.height, right.height)
        guard gapWidth >= 100, gapHeight > 0 else { return nil }
        return (left.maxX, gapWidth, gapHeight)
    }
}
