import SwiftUI
import AppKit
import ApplicationServices
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var appStore: AppStore
    @State private var selectedPane: SettingsPane = .island
    @State private var draggedApp: AppItem?
    @State private var confirmsReset = false
    @State private var confirmsForgetDevices = false
    @State private var showsAdvancedTuning = false
    @State private var showsPromptPreview = false
    @State private var showsCertGuide = false
    @State private var didCopyPrompt = false
    @State private var didCopyAINotifyHook = false
    @State private var vibeStatusTick = 0
    @ObservedObject private var accessibility = AccessibilityPermission.shared
    @ObservedObject private var mediaPlayer = MediaPlayerStore.shared
    @ObservedObject private var menuBarEntry = MenuBarEntry.shared
    @ObservedObject private var remote = MobileRemoteManager.shared
    @ObservedObject private var remoteScreen = MobileRemoteScreenCapture.shared
    @ObservedObject private var aiNotifier = AINotificationManager.shared

    init(initialPane: SettingsPane = .island, accessibility: AccessibilityPermission = .shared) {
        _selectedPane = State(initialValue: initialPane)
        _accessibility = ObservedObject(wrappedValue: accessibility)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 184)
            Divider()
            ScrollView {
                paneContent
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.top, 48)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 760, minHeight: 560)
        .ignoresSafeArea(.container, edges: .top)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibility.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .selectSettingsPane)) { notification in
            if let pane = notification.object as? SettingsPane {
                selectedPane = pane
            }
        }
        .onAppear {
            accessibility.refresh()
            remote.refreshTrustedDeviceCount()
            aiNotifier.refreshAllHookStatuses()
            vibeStatusTick += 1
        }
        .onChange(of: settings.remoteControlEnabled) { _, enabled in
            if enabled {
                remote.start()
            } else {
                remote.stop()
            }
        }
        .alert("恢复所有参数？", isPresented: $confirmsReset) {
            Button("取消", role: .cancel) {}
            Button("恢复默认", role: .destructive) { settings.restoreDefaults() }
        } message: {
            Text("布局、多屏定位、展柜设置、播放器绑定和动画参数将恢复默认值。")
        }
        .alert("解除所有手机配对？", isPresented: $confirmsForgetDevices) {
            Button("取消", role: .cancel) {}
            Button("解除配对", role: .destructive) { remote.forgetAllDevices() }
        } message: {
            Text("手机需要重新扫码，并输入新的配对码。")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("灵动岛设置")
                .font(.system(size: 13, weight: .semibold))
                .padding(.leading, 12)
                .padding(.top, 48)
            VStack(spacing: 4) {
                ForEach(SettingsPane.allCases) { pane in
                    Button { selectedPane = pane } label: {
                        Label(pane.title, systemImage: pane.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(SettingsSidebarButtonStyle(isSelected: selectedPane == pane))
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 4) {
                Text("灵动岛 \(AppInstallation.version)")
                Label(AppInstallation.isInstalled ? "已安装，正在运行" : "正在运行开发副本", systemImage: "checkmark.circle")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(12)
        }
        .padding(.horizontal, 12)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    @ViewBuilder
    private var paneContent: some View {
        switch selectedPane {
        case .island: islandPane
        case .vibeCoding: vibeCodingPane
        case .appsAndMusic: appsAndMusicPane
        case .remote: remotePane
        case .about: aboutPane
        }
    }

    // MARK: - 1. 灵动岛

    private var islandPane: some View {
        SettingsPage(title: "灵动岛") {
            SettingsGroup("基础") {
                Toggle(isOn: $settings.launchAtLoginEnabled) {
                    Label("开机自启动", systemImage: "power")
                }
                Toggle(isOn: $settings.menuBarStashEnabled) {
                    Label("菜单栏图标收纳", systemImage: "tray.and.arrow.down")
                }
                HStack {
                    Label("灵动岛菜单栏入口", systemImage: "capsule.inset.filled")
                    Spacer()
                    Button("恢复图标") { AppDelegate.shared?.restoreMenuBarIcon() }
                        .disabled(menuBarEntry.isRecovering)
                    if #available(macOS 26.0, *) {
                        Button("系统菜单栏", action: MenuBarEntry.openSystemSettings)
                    }
                }
                if let message = menuBarEntry.recoveryMessage {
                    Text(message)
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            SettingsGroup("屏幕与顶部定位") {
                HStack {
                    Label("显示屏幕", systemImage: "display.2")
                    Spacer()
                    Picker("显示屏幕", selection: $settings.islandScreenMode) {
                        ForEach(IslandScreenMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                Toggle(isOn: $settings.useAutoPositioning) {
                    Label("自动适配不同 Mac 刘海与无刘海屏", systemImage: "wand.and.stars")
                }
                Toggle(isOn: $settings.fullScreenGuardEnabled) {
                    Label("全屏防误触（看视频/演示时提高触发门槛）", systemImage: "rectangle.inset.filled")
                }
                Toggle(isOn: $settings.hideCompactAnchorOnNotchless) {
                    Label("无刘海屏收起时隐藏顶部提示条", systemImage: "eye.slash")
                }
                HStack {
                    Label("组件与外观排版", systemImage: "slider.horizontal.3")
                    Spacer()
                    Button("显示触发区") { AppDelegate.shared?.showTriggerAreaPreview() }
                    Button("自定义组件与布局") { AppDelegate.shared?.openCustomizePanel() }
                        .buttonStyle(.borderedProminent)
                }
            }

            SettingsGroup("手感与响应预设") {
                HStack {
                    Label("触发灵敏度", systemImage: "cursorarrow.motionlines")
                    Spacer()
                    Picker("触发灵敏度", selection: triggerPresetBinding) {
                        Text("灵敏").tag(TriggerPreset.snappy)
                        Text("均衡").tag(TriggerPreset.balanced)
                        Text("防误触").tag(TriggerPreset.guarded)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                HStack {
                    Label("动画手感", systemImage: "sparkles")
                    Spacer()
                    Picker("动画手感", selection: animationPresetBinding) {
                        Text("轻快").tag(AnimationPreset.swift)
                        Text("柔和").tag(AnimationPreset.smooth)
                        Text("优雅").tag(AnimationPreset.graceful)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                HStack {
                    Text("随时预览当前展开与收起动画，无需把鼠标悬停到顶部。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("试播动画") { AppDelegate.shared?.testIslandAnimation() }
                }
            }

            SettingsGroup("高级选项") {
                SettingsDisclosureRow(title: "高级参数微调（几何、触发像素与贝塞尔曲线）", isExpanded: $showsAdvancedTuning) {
                    VStack(alignment: .leading, spacing: 14) {
                        Divider()
                        Text("岛屿形状与圆角").font(.subheadline.weight(.semibold))
                        NumericSetting(title: "收缩宽度", value: $settings.compactWidth.doubleValue, range: 90...240, suffix: "px")
                        NumericSetting(title: "收缩高度", value: $settings.compactHeight.doubleValue, range: 1...10, suffix: "px")
                        NumericSetting(title: "顶部融合高度", value: $settings.topBarHeight.doubleValue, range: 27...70, suffix: "px")
                        if !settings.useAutoPositioning {
                            NumericSetting(title: "整体上移", value: $settings.topBarYOffset.doubleValue, range: 18...64, suffix: "px")
                        }
                        NumericSetting(title: "收起态圆角", value: $settings.compactCornerRadius.doubleValue, range: 0...40, suffix: "pt")
                        NumericSetting(title: "展开态圆角", value: $settings.expandedCornerRadius.doubleValue, range: 0...40, suffix: "pt")

                        Divider()
                        Text("触发区域与延迟").font(.subheadline.weight(.semibold))
                        NumericSetting(title: "区域宽度", value: $settings.hoverZoneWidth.doubleValue, range: 120...360, suffix: "px")
                        NumericSetting(title: "区域高度", value: $settings.hoverZoneHeight.doubleValue, range: 3...24, suffix: "px")
                        if !settings.useAutoPositioning {
                            NumericSetting(title: "纵向偏移", value: $settings.hoverZoneYOffset.doubleValue, range: 16...64, suffix: "px")
                        }
                        SliderSetting(title: "进入延迟", value: $settings.hoverEnterDelay, range: 0...0.35, step: 0.01, suffix: "s", decimals: 2)
                        SliderSetting(title: "隐藏延迟", value: $settings.hideDelay, range: 0...0.6, step: 0.01, suffix: "s", decimals: 2)

                        Divider()
                        Text("展开与收起动画曲线").font(.subheadline.weight(.semibold))
                        AnimationTimingSetting(
                            title: "展开",
                            symbol: "arrow.down.right.and.arrow.up.left",
                            duration: $settings.expandDuration,
                            curve: $settings.expandTimingCurve,
                            fallbackCurve: "0.65, 0, 0.35, 1"
                        )
                        AnimationTimingSetting(
                            title: "收起",
                            symbol: "arrow.up.left.and.arrow.down.right",
                            duration: $settings.collapseDuration,
                            curve: $settings.collapseTimingCurve,
                            fallbackCurve: "0.25, 0.1, 0.25, 1"
                        )
                        SliderSetting(title: "内容淡入延迟", value: $settings.revealDelay, range: 0...0.8, step: 0.01, suffix: "s", decimals: 2)
                        SliderSetting(title: "内容淡入时长", value: $settings.contentFadeInDuration, range: 0...0.8, step: 0.01, suffix: "s", decimals: 2)
                        SliderSetting(title: "内容淡出时长", value: $settings.contentFadeOutDuration, range: 0...0.5, step: 0.01, suffix: "s", decimals: 2)

                        HStack {
                            Spacer()
                            Button("恢复外观默认") { settings.restoreLayoutDefaults() }
                            Button("恢复动画默认") { settings.restoreAnimationDefaults() }
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
    }

    // MARK: - 2. Vibe Coding

    private var vibeCodingPane: some View {
        let _ = vibeStatusTick
        let folderURL = settings.resolvedVibeGalleryFolderURL
        let status = VibeGalleryLocalStore.shared.summaryStatus(for: folderURL)
        let generatedPrompt = VibeGalleryPromptTemplate.prompt(forFolderPath: settings.displayVibeGalleryFolderPath)

        return SettingsPage(title: "Vibe Coding 展柜") {
            SettingsGroup("外观与数据源") {
                HStack {
                    Label("展柜外观", systemImage: "circle.lefthalf.filled")
                    Spacer()
                    Picker("展柜外观", selection: $settings.vibeGalleryAppearance) {
                        ForEach(VibeGalleryAppearance.allCases, id: \.self) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                HStack {
                    Label("内容来源", systemImage: "folder.badge.gearshape")
                    Spacer()
                    Picker("内容来源", selection: $settings.vibeGallerySourceMode) {
                        Text("本地文件夹").tag(VibeGallerySourceMode.localFolder)
                        Text("外部服务（灵枢）").tag(VibeGallerySourceMode.externalService)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                if settings.vibeGallerySourceMode == .localFolder {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("项目根目录", systemImage: "folder")
                            Spacer()
                            Button("选择文件夹") { chooseVibeFolder() }
                            Button("在访达中打开") { openVibeFolderInFinder() }
                                .disabled(!status.exists)
                            Button("预览展柜") { VibeCodingWindowController.shared.present() }
                                .buttonStyle(.borderedProminent)
                        }
                        Text(settings.displayVibeGalleryFolderPath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)

                        HStack(spacing: 6) {
                            Image(systemName: status.exists ? "checkmark.circle.fill" : "exclamationmark.circle")
                                .foregroundStyle(status.exists ? .green : .orange)
                            if !status.exists {
                                Text("目录尚不存在，点击「选择文件夹」或新建目录后即可自动读取。")
                            } else if status.hasCatalog {
                                Text("已读取目录索引，共 \(status.count) 个展示项目。")
                            } else {
                                Text("自动扫描模式：已识别 \(status.count) 个一级子项目（使用下方 AI 提示词可升级为精美索引）。")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                } else {
                    Divider()
                    let resolvedExternal = VibeCodingWindowController.resolveExternalScriptPath(from: settings.vibeGalleryExternalScriptPath)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("外部服务脚本", systemImage: "terminal")
                            Spacer()
                            Button("自动检测") {
                                if let found = VibeCodingWindowController.discoverExternalScriptPath() {
                                    settings.vibeGalleryExternalScriptPath = found
                                    vibeStatusTick += 1
                                }
                            }
                            Button("选择目录或脚本") { chooseExternalScript() }
                            Button("预览展柜") { VibeCodingWindowController.shared.present() }
                                .buttonStyle(.borderedProminent)
                        }
                        TextField("选择灵枢项目目录或 serve-vibe-standalone.mjs 脚本路径", text: $settings.vibeGalleryExternalScriptPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.caption, design: .monospaced))
                        HStack(spacing: 6) {
                            Image(systemName: resolvedExternal != nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(resolvedExternal != nil ? .green : .orange)
                            if let resolvedExternal {
                                Text("已识别服务脚本：\(URL(fileURLWithPath: resolvedExternal).lastPathComponent)")
                            } else {
                                Text("未找到 serve-vibe-standalone.mjs，可点击「自动检测」或选择灵枢项目目录。")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        HStack {
                            Text("本地端口")
                            Spacer()
                            TextField("3751", value: $settings.vibeGalleryExternalPort, format: .number.grouping(.never))
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 84)
                        }
                    }
                }
            }

            SettingsGroup("给 AI 的一键配置提示词") {
                Text("把下面这段提示词直接发给 Cursor、Claude、Gemini 或 ChatGPT，它会自动扫描你选定的项目目录，为每个作品提炼简介、标签与预览截图，并生成展柜可直接读取的标准索引。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(generatedPrompt, forType: .string)
                        didCopyPrompt = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                            didCopyPrompt = false
                        }
                    } label: {
                        Label(didCopyPrompt ? "已复制到剪贴板" : "一键复制 AI 提示词", systemImage: didCopyPrompt ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)

                    Button("刷新目录状态") { vibeStatusTick += 1 }
                    Spacer()
                }

                SettingsDisclosureRow(title: "预览提示词内容", isExpanded: $showsPromptPreview) {
                    ScrollView {
                        Text(generatedPrompt)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(maxHeight: 210)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.top, 6)
                }
            }

            SettingsGroup("AI 通知与手机联动") {
                Toggle("开启 AI 灵动岛通知提醒", isOn: $settings.aiNotificationsEnabled)
                Text("当 AI 开始运行、等待确认或任务完成时，从屏幕顶部灵动岛弹性弹出胶囊提示，不打断当前焦点。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if settings.aiNotificationsEnabled {
                    Divider()
                    aiAdapterRow(
                        title: "Antigravity（反重力）",
                        subtitle: aiNotifier.isAntigravityHookInstalled
                            ? "已接入全局钩子，运行 / 提问 / 授权 / 完成自动提醒"
                            : "一键写入 ~/.gemini/config/hooks.json",
                        installed: aiNotifier.isAntigravityHookInstalled,
                        onInstall: { aiNotifier.installAntigravityHook() },
                        onUninstall: { aiNotifier.uninstallAntigravityHook() }
                    )

                    aiAdapterRow(
                        title: "Claude Code（含 DeepSeek 模型）",
                        subtitle: aiNotifier.isClaudeCodeHookInstalled
                            ? "已接入 ~/.claude/settings.json，运行 / 确认 / 完成自动提醒"
                            : "一键安全合并 Claude Code 通知钩子，不改动现有环境配置",
                        installed: aiNotifier.isClaudeCodeHookInstalled,
                        onInstall: { aiNotifier.installClaudeCodeHook() },
                        onUninstall: { aiNotifier.uninstallClaudeCodeHook() }
                    )

                    aiAdapterRow(
                        title: "Codex（含 DeepSeek / GPT 模型）",
                        subtitle: aiNotifier.isCodexHookInstalled
                            ? "已链式接入 ~/.codex/config.toml，保留原系统通知链"
                            : "一键安全链式包装 Codex 通知，完成或等待输入自动提醒",
                        installed: aiNotifier.isCodexHookInstalled,
                        onInstall: { aiNotifier.installCodexHook() },
                        onUninstall: { aiNotifier.uninstallCodexHook() }
                    )

                    if let statusMsg = aiNotifier.hookStatusMessage {
                        Text(statusMsg)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text("说明：点「同意」会优先在后台直接点击对应对话的授权按钮（不打断当前页面，也不误发其他对话内容）；若你已在页面里手动同意，顶部弹窗会自动消失；点卡片或「回复」则直接跳转至对应对话。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()
                    Toggle("正在查看对应对话页面时不弹窗（免打扰）", isOn: $settings.aiNotificationsSuppressInActivePage)
                    Toggle("同步推送到已连接的手机遥控", isOn: $settings.aiNotificationsSyncToMobile)
                    Toggle("收到授权/询问/完成通知时播放轻提示音", isOn: $settings.aiNotificationsPlaySound)

                    Divider()
                    HStack(spacing: 8) {
                        Button("测试「请求授权」") {
                            aiNotifier.sendTest(kind: .confirm)
                        }
                        Button("测试「AI 询问」") {
                            aiNotifier.sendTest(kind: .question)
                        }
                        Button("测试「已完成」") {
                            aiNotifier.sendTest(kind: .done)
                        }
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(AINotificationManager.hookExampleCommand, forType: .string)
                            didCopyAINotifyHook = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                didCopyAINotifyHook = false
                            }
                        } label: {
                            Label(didCopyAINotifyHook ? "已复制命令" : "复制 Webhook", systemImage: didCopyAINotifyHook ? "checkmark" : "terminal")
                        }
                    }

                    HStack(spacing: 6) {
                        Image(systemName: aiNotifier.isListening ? "checkmark.circle.fill" : "clock")
                            .foregroundStyle(aiNotifier.isListening ? Color.green : Color.secondary)
                        Text(aiNotifier.isListening
                             ? "本机通知端口已就绪：127.0.0.1:\(AINotificationManager.localPort)/notify（仅本机可访问）"
                             : "正在启动本机通知端口…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - 3. 应用与音乐

    private var appsAndMusicPane: some View {
        SettingsPage(title: "应用与音乐") {
            appManagementSection

            SettingsGroup("音乐播放") {
                HStack {
                    Label("绑定播放器", systemImage: "music.note")
                    Spacer()
                    Picker("绑定播放器", selection: $settings.mediaPlayerBundleID) {
                        Text("不显示").tag(String?.none)
                        ForEach(MediaPlayerOption.allCases) { option in
                            Text(option.title + (option.isInstalled ? "" : "（未安装）"))
                                .tag(Optional(option.rawValue))
                                .disabled(!option.isInstalled)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }

                Divider()

                HStack(spacing: 12) {
                    Label(mediaPlayer.isBusy ? "正在连接播放器…" : mediaPlayer.primaryStatusText,
                          systemImage: mediaPlayer.lastError == nil ? "music.note" : "exclamationmark.triangle")
                        .font(.callout).lineLimit(2)
                    Spacer()
                    Button(action: mediaPlayer.togglePlayPause) {
                        Image(systemName: mediaPlayer.playbackControlSymbol)
                            .frame(width: 24, height: 24)
                    }
                    .disabled(mediaPlayer.isBusy || settings.mediaPlayerBundleID == nil)
                    .help(mediaPlayer.playbackControlTitle)
                    .accessibilityLabel(mediaPlayer.playbackControlTitle)
                    Button("歌曲详情") { MusicWindowController.shared.present() }
                }

                if let error = mediaPlayer.lastError {
                    Text(error).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("重试连接", action: mediaPlayer.retryConnection).disabled(mediaPlayer.isBusy)
                        if mediaPlayer.permissionRequired { Button("前往授权", action: mediaPlayer.openPermissionSettings) }
                    }
                }
            }

            if mediaPlayer.selectedOption == .soda {
                SettingsGroup("辅助功能权限") {
                    HStack {
                        Label(accessibility.isGranted ? "已授权" : "当前应用未获授权",
                              systemImage: accessibility.isGranted ? "checkmark.circle" : "lock")
                        Spacer()
                        if !accessibility.isGranted {
                            Button("前往授权", action: mediaPlayer.openPermissionSettings)
                        }
                    }
                    if !accessibility.isGranted {
                        Text("尚无歌曲时，自动开始播放需要辅助功能权限。若已开启仍显示未授权，请移除旧条目，再添加下方的当前应用。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("定位当前应用", action: AppInstallation.revealInFinder)
                            Button("重新检测") { mediaPlayer.retryConnection() }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. 手机遥控

    private var remotePane: some View {
        SettingsPage(title: "手机遥控") {
            SettingsGroup("局域网连接") {
                Toggle(isOn: $settings.remoteControlEnabled) {
                    Label("允许手机遥控", systemImage: "iphone")
                }

                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: remoteStatusSymbol)
                        .foregroundStyle(remoteStatusColor)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(remoteStatusTitle)
                            .font(.callout)
                        Text(remoteStatusDetail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if case .failed = remote.state {
                        Button("重试") { remote.retry() }
                    }
                }

                if remote.state == .running && !remote.setupAvailable {
                    Label(
                        "首次连接向导未启动，请检查 17880 端口是否被占用。",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }

                if remote.state == .running {
                    HStack(alignment: .top, spacing: 20) {
                        if let qrImage = remote.qrImage {
                            Image(nsImage: qrImage)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 132, height: 132)
                                .padding(7)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .accessibilityLabel("手机配对二维码")
                        } else {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                                .frame(width: 146, height: 146)
                                .overlay {
                                    Image(systemName: "wifi.exclamationmark")
                                        .font(.title2)
                                        .foregroundStyle(.secondary)
                                }
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            Text("配对码")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(remote.pairingCode)
                                .font(.system(size: 30, weight: .semibold, design: .monospaced))
                                .textSelection(.enabled)

                            if let pairingURL = remote.pairingURL {
                                Text(pairingURL.absoluteString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                                HStack {
                                    Button("复制首次连接链接") { remote.copyPairingLink() }
                                    Button("刷新配对码") { remote.refreshPairingCode() }
                                }
                                Text("配对码约 9 分钟自动刷新。支持手机竖屏、横屏与平板仪表盘布局。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("未发现可供手机访问的局域网 IPv4 地址。")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }

                            if let device = remote.connectedDeviceName {
                                Label("正在控制：\(device)", systemImage: "dot.radiowaves.left.and.right")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                }
            }

            SettingsGroup("权限与电脑画面（录屏查看）") {
                HStack {
                    Label(
                        accessibility.isGranted ? "辅助功能已授权（可控制鼠标与键盘）" : "尚未允许控制鼠标与键盘",
                        systemImage: accessibility.isGranted ? "checkmark.circle.fill" : "lock"
                    )
                    .foregroundStyle(accessibility.isGranted ? Color.primary : Color.orange)
                    Spacer()
                    if !accessibility.isGranted {
                        Button("前往授权") { remote.requestAccessibility() }
                    }
                }
                Divider()
                HStack {
                    Label(
                        remoteScreen.hasPermission ? "屏幕录制权限已授权" : "尚未授予屏幕录制权限",
                        systemImage: remoteScreen.hasPermission ? "checkmark.circle.fill" : "video.slash"
                    )
                    .foregroundStyle(remoteScreen.hasPermission ? Color.primary : Color.orange)
                    Spacer()
                    Button("刷新状态") { remoteScreen.refreshPermissionState() }
                    if !remoteScreen.hasPermission {
                        Button("前往授权") { remoteScreen.openSystemSettings() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                Toggle(isOn: Binding(get: { remoteScreen.isEnabled }, set: { remoteScreen.setEnabled($0) })) {
                    Label("允许已配对手机查看电脑实时画面", systemImage: "display")
                }
                Text("授权后只需开启一次即可长期生效（重启自动保持）。仅在手机切到「画面」页点击开始时按需抓帧，退出或断开连接后立即停止零占用。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SettingsGroup("已配对设备") {
                HStack {
                    Label("\(remote.trustedDeviceCount) 台已配对设备", systemImage: "iphone.gen3")
                    Spacer()
                    Button("全部解除") { confirmsForgetDevices = true }
                        .disabled(remote.trustedDeviceCount == 0)
                }
                if !remote.trustedDevices.isEmpty {
                    Divider()
                    VStack(spacing: 10) {
                        ForEach(remote.trustedDevices) { device in
                            HStack(spacing: 10) {
                                Image(systemName: remote.connectedDeviceID == device.id
                                      ? "dot.radiowaves.left.and.right" : "iphone")
                                    .foregroundStyle(remote.connectedDeviceID == device.id ? .green : .secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name)
                                        .font(.callout)
                                    Text(remote.connectedDeviceID == device.id
                                         ? "当前已连接"
                                         : "配对于 \(device.pairedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("移除") {
                                    remote.forgetDevice(id: device.id)
                                }
                            }
                        }
                    }
                }
            }

            SettingsGroup("连接帮助") {
                SettingsDisclosureRow(title: "首次连接与证书安装指南", isExpanded: $showsCertGuide) {
                    VStack(alignment: .leading, spacing: 10) {
                        Divider()
                        HStack {
                            Label("局域网 CA 证书", systemImage: "checkmark.seal")
                            Spacer()
                            Button("导出证书") { remote.exportCertificate() }
                                .disabled(remote.state != .running)
                            Button("复制下载地址") { remote.copyCertificateLink() }
                                .disabled(remote.certificateURL == nil)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("1. 用手机扫描上方二维码，打开首次连接向导。")
                            Text("2. 点击「下载证书」，无需数据线即可保存到手机。")
                            Text("3. 在手机系统设置中安装 CA 证书（小米/HyperOS 路径：设置 > 密码与安全 > 系统安全 > 加密与凭据 > 安装证书 > CA 证书）。")
                            Text("4. 回到向导点击「打开遥控器」，输入配对码即可使用触控板、Vibe Coding 快捷面板与电脑画面。")
                        }
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 6)
                }
            }
        }
    }

    // MARK: - 5. 关于与更新

    private var aboutPane: some View {
        SettingsPage(title: "关于与更新") {
            SettingsGroup("当前版本") {
                HStack {
                    Label("灵动岛 \(AppInstallation.version)", systemImage: "capsule.inset.filled")
                    Spacer()
                    Button("检查更新") { AppDelegate.shared?.checkForUpdates() }
                        .buttonStyle(.borderedProminent)
                }
                HStack {
                    Text(AppInstallation.isInstalled ? "已安装到应用程序" : "当前运行的是开发副本")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("在访达中显示", action: AppInstallation.revealInFinder)
                    Button("活动监视器", action: AppInstallation.openActivityMonitor)
                }
                HStack {
                    Label("GitHub 开源主页", systemImage: "link")
                    Spacer()
                    Button("打开仓库") {
                        if let url = URL(string: "https://github.com/weizhiyan/Mac-dynamic-island") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }

            SettingsGroup("恢复默认") {
                HStack {
                    Text("恢复所有参数（布局、定位、展柜与动画）")
                    Spacer()
                    Button("恢复参数") { confirmsReset = true }
                }
                HStack {
                    Text("恢复默认快捷应用列表")
                    Spacer()
                    Button("恢复应用") { appStore.restoreDefaultApps() }
                }
            }
        }
    }

    // MARK: - 预设绑定与辅助方法

    private enum TriggerPreset { case snappy, balanced, guarded }
    private enum AnimationPreset { case swift, smooth, graceful }

    private var triggerPresetBinding: Binding<TriggerPreset> {
        Binding(
            get: {
                if settings.hoverEnterDelay <= 0.01 { return .snappy }
                if settings.hoverEnterDelay >= 0.10 { return .guarded }
                return .balanced
            },
            set: { preset in
                switch preset {
                case .snappy:
                    settings.hoverEnterDelay = 0
                    settings.hideDelay = 0.10
                case .balanced:
                    settings.hoverEnterDelay = 0.04
                    settings.hideDelay = 0.14
                case .guarded:
                    settings.hoverEnterDelay = 0.14
                    settings.hideDelay = 0.22
                }
            }
        )
    }

    private var animationPresetBinding: Binding<AnimationPreset> {
        Binding(
            get: {
                if settings.expandDuration <= 0.40 { return .swift }
                if settings.expandDuration >= 0.62 { return .graceful }
                return .smooth
            },
            set: { preset in
                switch preset {
                case .swift:
                    settings.expandDuration = 0.34
                    settings.collapseDuration = 0.48
                    settings.revealDelay = 0.18
                    settings.contentFadeInDuration = 0.22
                case .smooth:
                    settings.expandDuration = 0.50
                    settings.collapseDuration = 0.70
                    settings.revealDelay = 0.31
                    settings.contentFadeInDuration = 0.35
                case .graceful:
                    settings.expandDuration = 0.68
                    settings.collapseDuration = 0.88
                    settings.revealDelay = 0.40
                    settings.contentFadeInDuration = 0.42
                }
            }
        )
    }

    private func chooseVibeFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择 Vibe Coding 项目文件夹"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            settings.vibeGalleryFolderPath = url.path
            vibeStatusTick += 1
        }
    }

    private func openVibeFolderInFinder() {
        let url = settings.resolvedVibeGalleryFolderURL
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        }
    }

    private func chooseExternalScript() {
        let panel = NSOpenPanel()
        panel.title = "选择外部展柜项目目录或启动脚本"
        panel.prompt = "选择"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            if let resolved = VibeCodingWindowController.resolveExternalScriptPath(from: url.path) {
                settings.vibeGalleryExternalScriptPath = resolved
            } else {
                settings.vibeGalleryExternalScriptPath = url.path
            }
            vibeStatusTick += 1
        }
    }

    private var remoteStatusTitle: String {
        switch remote.state {
        case .stopped: "手机遥控已关闭"
        case .starting: "正在启动局域网服务"
        case .running: "局域网服务已运行"
        case .failed: "手机遥控启动失败"
        }
    }

    private var remoteStatusDetail: String {
        switch remote.state {
        case .stopped:
            return "打开开关后才会监听本地端口。"
        case .starting:
            return "正在生成本机证书并寻找可用端口。"
        case .running:
            if let port = remote.port {
                if let setupPort = remote.setupPort {
                    return "安全控制端口 \(port)，首次连接向导端口 \(setupPort)。仅限当前局域网，同一时间只允许一台手机控制。"
                }
                return "仅限当前局域网访问，端口 \(port)，同一时间只允许一台手机控制。"
            }
            return "仅限当前局域网访问，同一时间只允许一台手机控制。"
        case .failed(let message):
            return message
        }
    }

    private var remoteStatusSymbol: String {
        switch remote.state {
        case .stopped: "pause.circle"
        case .starting: "arrow.triangle.2.circlepath"
        case .running: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var remoteStatusColor: Color {
        switch remote.state {
        case .stopped: .secondary
        case .starting: .orange
        case .running: .green
        case .failed: .red
        }
    }

    private var appManagementSection: some View {
        SettingsGroup("快捷应用") {
            HStack {
                Text("\(appStore.apps.count) 个应用 · 支持拖拽排序")
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    openAppPicker()
                } label: {
                    Label("添加应用", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            let sortedApps = appStore.apps.sorted(by: { $0.order < $1.order })
            if sortedApps.isEmpty {
                EmptyState(title: "还没有快捷应用", symbol: "app")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88, maximum: 108), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(sortedApps) { app in
                        AppTile(app: app) {
                            appStore.removeApp(app)
                        }
                        .onDrag {
                            draggedApp = app
                            return NSItemProvider(object: app.id.uuidString as NSString)
                        }
                        .onDrop(
                            of: [UTType.text],
                            delegate: AppTileDropDelegate(target: app, draggedApp: $draggedApp, appStore: appStore)
                        )
                    }
                }
                .animation(.easeInOut(duration: 0.16), value: sortedApps)
            }
        }
    }

    @ViewBuilder
    private func aiAdapterRow(
        title: String,
        subtitle: String,
        installed: Bool,
        onInstall: @escaping () -> Void,
        onUninstall: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: installed ? "checkmark.circle.fill" : "sparkles")
                .foregroundStyle(installed ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if installed {
                Button("取消接入", action: onUninstall)
            } else {
                Button("一键接入", action: onInstall)
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func openAppPicker() {
        let panel = NSOpenPanel()
        panel.title = "选择应用"
        panel.prompt = "添加"
        panel.message = "可以一次选择多个应用"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.resolvesAliases = true

        if panel.runModal() == .OK {
            appStore.addApps(at: panel.urls)
        }
    }
}

extension Notification.Name {
    static let selectSettingsPane = Notification.Name("DynamicIsland.selectSettingsPane")
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case island
    case vibeCoding
    case appsAndMusic
    case remote
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .island: "灵动岛"
        case .vibeCoding: "Vibe Coding"
        case .appsAndMusic: "应用与音乐"
        case .remote: "手机遥控"
        case .about: "关于与更新"
        }
    }

    var symbol: String {
        switch self {
        case .island: "capsule.inset.filled"
        case .vibeCoding: "sparkles.rectangle.stack"
        case .appsAndMusic: "square.grid.2x2"
        case .remote: "iphone"
        case .about: "info.circle"
        }
    }
}

private struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title)
                .font(.system(size: 22, weight: .semibold))
            content
        }
    }
}

private struct SettingsSidebarButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : .clear)
            )
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.headline)
                .padding(.leading, 4)

            VStack(alignment: .leading, spacing: 14) {
                content
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(nsColor: .controlBackgroundColor).opacity(0.62),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(0.055), lineWidth: 1)
            }
        }
    }
}

private struct SliderSetting: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let suffix: String
    let decimals: Int

    init(title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, suffix: String, decimals: Int = 0) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
        self.suffix = suffix
        self.decimals = decimals
    }

    var body: some View {
        HStack(spacing: 14) {
            Text(title)
                .frame(width: 118, alignment: .leading)

            Slider(value: $value, in: range, step: step)

            Text(formattedValue)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
        }
    }

    private var formattedValue: String {
        let number = String(format: "%.\(decimals)f", value)
        return suffix.isEmpty ? number : "\(number) \(suffix)"
    }
}

private struct AnimationTimingSetting: View {
    let title: String
    let symbol: String
    @Binding var duration: TimeInterval
    @Binding var curve: String
    let fallbackCurve: String

    private var parsedCurve: BezierControlPoints {
        BezierControlPoints(curve) ?? BezierControlPoints(fallbackCurve)!
    }

    private var isCurveValid: Bool {
        BezierControlPoints(curve) != nil
    }

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Label(title, systemImage: symbol)
                    .font(.system(size: 13, weight: .semibold))

                HStack(spacing: 12) {
                    Text("时长")
                        .frame(width: 52, alignment: .leading)
                    Slider(value: $duration, in: 0.1...1.5, step: 0.01)
                    Text(String(format: "%.2f s", duration))
                        .font(.system(.body, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 62, alignment: .trailing)
                }

                HStack(spacing: 12) {
                    Text("贝塞尔")
                        .frame(width: 52, alignment: .leading)
                    TextField("x1, y1, x2, y2", text: $curve)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .accessibilityLabel("\(title)贝塞尔曲线")
                }

                if !isCurveValid {
                    Text("请输入 4 个数值，x1 和 x2 需在 0...1 之间")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            BezierCurvePreview(points: parsedCurve)
                .frame(width: 112, height: 68)
        }
        .padding(.vertical, 2)
    }
}

private struct BezierCurvePreview: View {
    let points: BezierControlPoints

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 6
            let width = max(1, size.width - inset * 2)
            let height = max(1, size.height - inset * 2)

            var guides = Path()
            for fraction in [0.25, 0.5, 0.75] as [CGFloat] {
                guides.move(to: CGPoint(x: inset, y: inset + height * fraction))
                guides.addLine(to: CGPoint(x: inset + width, y: inset + height * fraction))
                guides.move(to: CGPoint(x: inset + width * fraction, y: inset))
                guides.addLine(to: CGPoint(x: inset + width * fraction, y: inset + height))
            }
            context.stroke(guides, with: .color(.secondary.opacity(0.18)), lineWidth: 0.5)

            let start = CGPoint(x: inset, y: inset + height)
            let end = CGPoint(x: inset + width, y: inset)
            let control1 = CGPoint(x: inset + width * points.x1, y: inset + height * (1 - points.y1))
            let control2 = CGPoint(x: inset + width * points.x2, y: inset + height * (1 - points.y2))

            var curve = Path()
            curve.move(to: start)
            curve.addCurve(to: end, control1: control1, control2: control2)
            context.stroke(curve, with: .color(.accentColor), lineWidth: 2)

            let dotSize: CGFloat = 4
            context.fill(Path(ellipseIn: CGRect(x: control1.x - dotSize / 2, y: control1.y - dotSize / 2, width: dotSize, height: dotSize)), with: .color(.secondary))
            context.fill(Path(ellipseIn: CGRect(x: control2.x - dotSize / 2, y: control2.y - dotSize / 2, width: dotSize, height: dotSize)), with: .color(.secondary))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("贝塞尔曲线预览")
    }
}

private struct BezierControlPoints {
    let x1: CGFloat
    let y1: CGFloat
    let x2: CGFloat
    let y2: CGFloat

    init?(_ value: String) {
        let parts = value.split(separator: ",", omittingEmptySubsequences: false)
        let values = parts
            .compactMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard parts.count == 4, values.count == 4, values.allSatisfy(\.isFinite),
              (0...1).contains(values[0]), (0...1).contains(values[2]) else { return nil }
        x1 = CGFloat(values[0])
        y1 = CGFloat(values[1])
        x2 = CGFloat(values[2])
        y2 = CGFloat(values[3])
    }
}

private struct NumericSetting: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let suffix: String

    var body: some View {
        HStack(spacing: 14) {
            Text(title)
                .frame(width: 118, alignment: .leading)

            Slider(value: $value, in: range, step: 1)
                .accessibilityLabel(title)

            TextField("", value: $value, format: .number.precision(.fractionLength(0)))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 64)
                .accessibilityLabel("\(title)，\(suffix)")
                .onChange(of: value) { _, newValue in
                    value = newValue.isFinite ? min(max(newValue, range.lowerBound), range.upperBound) : range.lowerBound
                }

            Text(suffix)
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .leading)
        }
    }
}

private struct SettingsDisclosureRow<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 14)
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.05) : Color.clear)
                    .padding(.horizontal, -6)
            )
            .onHover { isHovered = $0 }

            if isExpanded {
                content
            }
        }
    }
}

private struct EmptyState: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text(title)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

private struct AppTile: View {
    let app: AppItem
    let onDelete: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 8) {
                appIcon
                    .frame(width: 56, height: 56)

                Text(app.name)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(minHeight: 92)
            .frame(maxWidth: .infinity)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("移除")
            .padding(5)
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.28))
        }
    }

    @ViewBuilder
    private var appIcon: some View {
        if app.path != nil {
            Image(nsImage: IconLoader.icon(for: app))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "app")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
        }
    }
}

private struct AppTileDropDelegate: DropDelegate {
    let target: AppItem
    @Binding var draggedApp: AppItem?
    let appStore: AppStore

    func dropEntered(info: DropInfo) {
        guard let draggedApp, draggedApp.id != target.id else { return }
        appStore.moveApp(draggedApp, before: target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedApp = nil
        return true
    }
}

private extension Binding where Value == CGFloat {
    var doubleValue: Binding<Double> {
        Binding<Double>(
            get: { Double(wrappedValue) },
            set: { wrappedValue = CGFloat($0) }
        )
    }
}
