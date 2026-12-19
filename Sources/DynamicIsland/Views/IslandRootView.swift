import SwiftUI

struct IslandRootView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var viewModel: IslandViewModel

    var body: some View {
        ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(settings.bodyComponents, id: \.self) { id in
                    IslandComponentRegistry.content(for: id, slot: .body)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, settings.effectiveContentTopPadding)
            .padding(.horizontal, settings.contentPadding)
            .padding(.bottom, settings.contentPadding)

            IslandTopControls()
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
struct MediaControlButton: View {
    let symbol: String
    let help: String
    var showsProgress = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if showsProgress {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white.opacity(0.8))
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(isHovered ? 1 : 0.75))
                }
            }
            .frame(width: 23, height: 27)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isHovered ? Color.white.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .help(help)
        .accessibilityLabel(help)
        .onHover { isHovered = $0 }
    }
}

/// 展开态顶栏：刘海左右两侧按槽位配置渲染组件，中间留出物理刘海的宽度。
/// 自定义面板的实时预览直接复用本视图，保证预览与真实岛屿一致。
struct IslandTopControls: View {
    @EnvironmentObject var settings: SettingsStore

    private let controlSize: CGFloat = 24
    private let controlSpacing: CGFloat = 4
    /// 摘要两侧各自至少能用的宽度。
    private let minimumSideWidth: CGFloat = 60

    var body: some View {
        GeometryReader { proxy in
            let maxGap = max(24, proxy.size.width - minimumSideWidth * 2)
            let notchGap = min(max(settings.compactWidth, NotchDetector.current().frame.width + 8), maxGap)

            HStack(spacing: controlSpacing) {
                componentRow(settings.topLeftComponents, alignment: .leading, slot: .topLeft)

                Color.clear
                    .frame(width: notchGap, height: controlSize)

                componentRow(settings.topRightComponents, alignment: .trailing, slot: .topRight)
            }
            .padding(.horizontal, 8)
            .frame(width: proxy.size.width, height: controlSize, alignment: .center)
        }
        .frame(height: controlSize)
    }

    private func componentRow(_ ids: [String], alignment: Alignment, slot: IslandSlot) -> some View {
        HStack(spacing: 4) {
            ForEach(ids, id: \.self) { id in
                IslandComponentRegistry.content(for: id, slot: slot)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }
}

/// 刘海左侧：头像 + 歌名 · 艺术家 + 播放暂停，一行截断，不做卡片。
struct MusicMiniSummary: View {
    @EnvironmentObject private var mediaPlayer: MediaPlayerStore
    @EnvironmentObject private var viewModel: IslandViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                Button { MusicWindowController.shared.present() } label: {
                    HStack(spacing: 6) {
                        MiniAvatar(image: mediaPlayer.avatarImage)
                        Text(summaryLine)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(mediaPlayer.track == nil ? AnyShapeStyle(.white.opacity(0.5)) : AnyShapeStyle(.white.opacity(0.88)))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .overlay(alignment: .bottomLeading) {
                                if let progress {
                                    PlaybackProgressLine(progress: progress)
                                        .offset(y: 3)
                                }
                            }
                        if mediaPlayer.track != nil {
                            PlaybackWaveformBadge(
                                state: mediaPlayer.playbackState,
                                isActive: viewModel.isExpanded
                            )
                        }
                        if mediaPlayer.lastError != nil {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 11)).foregroundStyle(.orange)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(mediaPlayer.lastError ?? "查看歌曲与播放控制")
                .accessibilityLabel("查看歌曲与播放控制")

                if mediaPlayer.track != nil {
                    HStack(spacing: 0) {
                        TrackSkipButton(
                            symbol: "backward.end.fill",
                            help: "上一首",
                            enabled: !mediaPlayer.isBusy,
                            action: mediaPlayer.previousTrack
                        )
                        Spacer(minLength: 0)
                        TrackSkipButton(
                            symbol: "forward.end.fill",
                            help: "下一首",
                            enabled: !mediaPlayer.isBusy,
                            action: mediaPlayer.nextTrack
                        )
                    }
                    .opacity(showsTrackSkipControls ? 1 : 0)
                    .allowsHitTesting(showsTrackSkipControls)
                    .accessibilityHidden(!showsTrackSkipControls)
                    .animation(
                        reduceMotion ? nil : .easeOut(duration: 0.14),
                        value: showsTrackSkipControls
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            MediaControlButton(
                symbol: mediaPlayer.playbackControlSymbol,
                help: mediaPlayer.playbackControlTitle,
                showsProgress: mediaPlayer.isBusy,
                action: mediaPlayer.togglePlayPause
            )
            .disabled(mediaPlayer.isBusy)
            .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onChange(of: mediaPlayer.track == nil) { _, hasNoTrack in
            if hasNoTrack { isHovered = false }
        }
        .onChange(of: viewModel.isExpanded) { _, isExpanded in
            if !isExpanded { isHovered = false }
        }
        .help(mediaPlayer.lastError ?? mediaPlayer.track?.title ?? "播放")
    }

    private var showsTrackSkipControls: Bool {
        isHovered && mediaPlayer.track != nil
    }

    private var summaryLine: String {
        guard let track = mediaPlayer.track else { return mediaPlayer.primaryStatusText }
        return "\(track.title) · \(track.artist)"
    }

    private var progress: Double? {
        guard mediaPlayer.track != nil, mediaPlayer.duration > 0 else { return nil }
        let elapsed = mediaPlayer.elapsedTime
            + (mediaPlayer.playbackState == .playing
                ? max(0, Date().timeIntervalSince(mediaPlayer.sampledAt))
                : 0)
        return min(max(elapsed / mediaPlayer.duration, 0), 1)
    }
}

private struct TrackSkipButton: View {
    let symbol: String
    let help: String
    let enabled: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(enabled ? (isHovered ? 1 : 0.86) : 0.34))
                .frame(width: 22, height: 24)
                .background(
                    Color.black.opacity(enabled && isHovered ? 0.92 : 0.74),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(.white.opacity(enabled && isHovered ? 0.18 : 0.1), lineWidth: 0.5)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct MiniAvatar: View {
    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.08))
            }
        }
        .frame(width: 18, height: 18)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .allowsHitTesting(false)
    }
}

private struct PlaybackProgressLine: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.1))
                Capsule()
                    .fill(.white.opacity(0.52))
                    .frame(width: max(1, proxy.size.width * progress))
                    .animation(.linear(duration: 2), value: progress)
            }
        }
        .frame(height: 1.5)
        .accessibilityHidden(true)
    }
}

private struct PlaybackWaveformBadge: View {
    let state: MediaPlaybackState
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if state == .playing && isActive && !reduceMotion {
                TimelineView(.periodic(from: .now, by: 1.0 / 18.0)) { context in
                    bars(at: context.date)
                }
            } else {
                bars(at: nil)
            }
        }
        .frame(width: 10, height: 12)
        .accessibilityHidden(true)
    }

    private func bars(at date: Date?) -> some View {
        HStack(alignment: .center, spacing: 1.5) {
            ForEach(0..<3, id: \.self) { index in
                let pausedHeight: CGFloat = [4, 7, 5][index]
                let phase = date.map {
                    sin($0.timeIntervalSinceReferenceDate * 3 + Double(index) * 1.1)
                } ?? 0
                Capsule()
                    .fill(.white.opacity(state == .playing ? 0.78 : 0.42))
                    .frame(
                        width: 1.8,
                        height: state == .playing ? 4 + CGFloat(abs(phase)) * 8 : pausedHeight
                    )
            }
        }
    }
}

/// 刘海右侧：CPU 与内存百分比，按可用宽度自适应切换完整文案 / 紧凑图标，保证始终单行不折行。
struct MetricsMiniSummary: View {
    @EnvironmentObject private var metrics: SystemMetricsStore
    @State private var isHovered = false

    private var cpuText: String {
        metrics.cpu.map { "\(Int($0.usage * 100))%" } ?? "—"
    }

    private var memoryText: String {
        metrics.memory.map { "\(Int($0.usage * 100))%" } ?? "—"
    }

    var body: some View {
        Button(action: AppInstallation.openActivityMonitor) {
            ViewThatFits(in: .horizontal) {
                // 宽裕宽度：完整中文标签单行展示
                HStack(spacing: 3) {
                    Text("CPU")
                        .foregroundStyle(.white.opacity(0.56))
                    Text(cpuText)
                        .foregroundStyle(.white.opacity(0.9))
                    Circle()
                        .fill(.white.opacity(0.28))
                        .frame(width: 2, height: 2)
                        .padding(.horizontal, 1)
                    Text("内存")
                        .foregroundStyle(.white.opacity(0.56))
                    Text(memoryText)
                        .foregroundStyle(.white.opacity(0.9))
                }
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

                // 标准顶栏宽度：极简 SF Symbol 图标 + 百分比，始终单行清爽不拥挤
                HStack(spacing: 6) {
                    HStack(spacing: 2) {
                        Image(systemName: "cpu")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.54))
                        Text(cpuText)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    HStack(spacing: 2) {
                        Image(systemName: "memorychip")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.54))
                        Text(memoryText)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

                // 超窄兜底：压缩间距与字号，杜绝折行
                HStack(spacing: 4) {
                    HStack(spacing: 1.5) {
                        Image(systemName: "cpu")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.54))
                        Text(cpuText)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    HStack(spacing: 1.5) {
                        Image(systemName: "memorychip")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.54))
                        Text(memoryText)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isHovered ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onHover { isHovered = $0 }
        .help("CPU \(cpuText) · 内存 \(memoryText)（点击打开活动监视器）")
        .accessibilityLabel("系统性能")
        .accessibilityValue("CPU \(metrics.cpu.map { Int($0.usage * 100) } ?? 0)%，内存 \(metrics.memory.map { Int($0.usage * 100) } ?? 0)%")
    }
}

struct SettingsEntryView: View {
    @State private var isHovered = false

    var body: some View {
        Button {
            AppDelegate.shared?.openSettings()
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(isHovered ? 1 : 0.76))
                .frame(width: 22, height: 24)
                .contentShape(Rectangle())
                .background(
                    isHovered ? Color.white.opacity(0.14) : Color.white.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("打开灵动岛设置")
        .accessibilityLabel("设置")
    }
}

/// Vibe Coding 快捷入口：顶栏显示极简文件夹图标，内容区显示完整快捷条。
struct VibeCodingEntryView: View {
    let compact: Bool
    @State private var isHovered = false

    var body: some View {
        Button {
            VibeCodingWindowController.shared.toggle()
        } label: {
            if compact {
                Image(systemName: "folder.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(isHovered ? 1 : 0.8))
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
                    .background(
                        isHovered ? Color.white.opacity(0.14) : Color.white.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("Vibe Coding")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer(minLength: 0)
                    Text("项目展柜")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
                .contentShape(Rectangle())
                .background(
                    isHovered ? Color.white.opacity(0.14) : Color.white.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("打开 Vibe Coding 项目展柜")
        .accessibilityLabel("打开 Vibe Coding 项目展柜")
    }
}
