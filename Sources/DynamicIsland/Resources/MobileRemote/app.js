(() => {
  "use strict";

  const PROTOCOL_VERSION = 1;
  const STORAGE = {
    deviceId: "dynamicIsland.remote.deviceId",
    deviceName: "dynamicIsland.remote.deviceName",
    token: "dynamicIsland.remote.token",
    pointerSpeed: "dynamicIsland.remote.pointerSpeed",
    scrollSpeed: "dynamicIsland.remote.scrollSpeed",
    pointerAccel: "dynamicIsland.remote.pointerAccel",
    naturalScroll: "dynamicIsland.remote.naturalScroll",
    hapticEnabled: "dynamicIsland.remote.hapticEnabled",
    leftHanded: "dynamicIsland.remote.leftHanded",
    vibePhrases: "dynamicIsland.remote.vibePhrases",
    voiceMode: "dynamicIsland.remote.voiceMode",
    macVoicePreset: "dynamicIsland.remote.macVoicePreset",
    inputPrimaryMode: "dynamicIsland.remote.inputPrimaryMode",
    liveSyncTyping: "dynamicIsland.remote.liveSyncTyping",
    vibeSubmitWithEnter: "dynamicIsland.remote.vibeSubmitWithEnter",
    showVibePhrases: "dynamicIsland.remote.showVibePhrases",
    lastMode: "dynamicIsland.remote.lastMode",
    pointerSubMode: "dynamicIsland.remote.pointerSubMode"
  };
  const DEFAULT_VIBE_PHRASES = [
    "继续",
    "帮我检查一下",
    "修复这个报错",
    "总结当前改动",
    "提交代码"
  ];
  const RECONNECT_MAX_MS = 8000;
  const WATCHDOG_MS = 8000;
  const PING_INTERVAL_MS = 2000;
  const MAX_KEYBOARD_TEXT_LENGTH = 2048;
  const DOUBLE_TAP_WINDOW_MS = 320;
  const DOUBLE_TAP_DISTANCE_PX = 34;
  const TAP_HOLD_DRAG_MS = 165;
  const TWO_FINGER_SYNC_MS = 140;
  const TWO_FINGER_MAX_DIST_PX = 230;
  const THREE_FINGER_THRESHOLD_PX = 44;
  const DRAFT_STORAGE_KEY = "dynamicIsland.remote.keyboardDraft";
  const DEFAULT_VISIBLE_RUNNING_APPS = 8;

  const byId = (id) => document.getElementById(id);
  const elements = {
    appShell: byId("appShell"),
    introStage: byId("introStage"),
    introBinaryCanvas: byId("introBinaryCanvas"),
    aiNoticeIsland: byId("aiNoticeIsland"),
    aiNoticeCopy: byId("aiNoticeCopy"),
    aiNoticeTag: byId("aiNoticeTag"),
    aiNoticeTitle: byId("aiNoticeTitle"),
    aiNoticeApp: byId("aiNoticeApp"),
    aiNoticeBody: byId("aiNoticeBody"),
    aiNoticeConfirmBtn: byId("aiNoticeConfirmBtn"),
    aiNoticeFocusBtn: byId("aiNoticeFocusBtn"),
    aiNoticeDismissBtn: byId("aiNoticeDismissBtn"),
    hostName: byId("hostName"),
    connectionBar: byId("connectionBar"),
    connectionText: byId("connectionText"),
    reconnectButton: byId("reconnectButton"),
    dockSettingsButton: byId("dockSettingsButton"),
    railSettingsButton: byId("railSettingsButton"),
    bottomNavDock: byId("bottomNavDock"),
    pairPanel: byId("pairPanel"),
    pairForm: byId("pairForm"),
    pairCode: byId("pairCode"),
    pairMessage: byId("pairMessage"),
    controlPanel: byId("controlPanel"),
    pointerModeButton: byId("pointerModeButton"),
    controlModeButton: byId("controlModeButton"),
    screenModeButton: byId("screenModeButton"),
    sectionTabs: byId("sectionTabs"),
    navIndicator: byId("navIndicator"),
    topApps: byId("topApps"),
    pointerModeToggle: byId("pointerModeToggle"),
    pointerView: byId("pointerView"),
    pointerNormalPane: byId("pointerNormalPane"),
    controlCenterView: byId("controlCenterView"),
    screenView: byId("screenView"),
    touchpad: byId("touchpad"),
    touchpadState: byId("touchpadState"),
    touchpadHint: byId("touchpadHint"),
    dragButton: byId("dragButton"),
    leftClickButton: byId("leftClickButton"),
    rightClickButton: byId("rightClickButton"),
    keyboardButton: byId("keyboardButton"),
    keyboardButtonIcon: byId("keyboardButtonIcon"),
    keyboardButtonLabel: byId("keyboardButtonLabel"),
    vibeSection: byId("vibeSection"),
    vibeApps: byId("vibeApps"),
    chooseVibeAppButton: byId("chooseVibeAppButton"),
    vibePhrasesWrap: byId("vibePhrasesWrap"),
    vibePhrases: byId("vibePhrases"),
    editVibePhrasesButton: byId("editVibePhrasesButton"),
    vibeTargetStatus: byId("vibeTargetStatus"),
    vibeSubmitWithEnter: byId("vibeSubmitWithEnter"),
    vibeInput: byId("vibeInput"),
    vibeApproveButton: byId("vibeApproveButton"),
    vibeVoiceButton: byId("vibeVoiceButton"),
    vibeVoiceLabel: byId("vibeVoiceLabel"),
    vibeStopButton: byId("vibeStopButton"),
    vibeSendButton: byId("vibeSendButton"),
    vibeTouchpad: byId("vibeTouchpad"),
    screenViewport: byId("screenViewport"),
    screenImage: byId("screenImage"),
    screenStatus: byId("screenStatus"),
    screenLiveDot: byId("screenLiveDot"),
    screenZoomButton: byId("screenZoomButton"),
    screenToggleButton: byId("screenToggleButton"),
    screenTouchpad: byId("screenTouchpad"),
    screenDragButton: byId("screenDragButton"),
    screenKeyboardButton: byId("screenKeyboardButton"),
    keyboardTools: byId("keyboardTools"),
    keyboardPrimaryRow: byId("keyboardPrimaryRow"),
    keyboardInput: byId("keyboardInput"),
    closeKeyboardButton: byId("closeKeyboardButton"),
    sendTextButton: byId("sendTextButton"),
    sendTextButtonLabel: byId("sendTextButtonLabel"),
    voiceButton: byId("voiceButton"),
    voicePrimaryRow: byId("voicePrimaryRow"),
    voicePrimaryButton: byId("voicePrimaryButton"),
    voicePrimaryLabel: byId("voicePrimaryLabel"),
    switchToKeyboardButton: byId("switchToKeyboardButton"),
    backspaceButton: byId("backspaceButton"),
    enterButton: byId("enterButton"),
    recentApps: byId("recentApps"),
    refreshAppsButton: byId("refreshAppsButton"),
    toggleMoreAppsButton: byId("toggleMoreAppsButton"),
    showAllAppsButton: byId("showAllAppsButton"),
    appsSheet: byId("appsSheet"),
    closeAppsButton: byId("closeAppsButton"),
    appSearch: byId("appSearch"),
    allApps: byId("allApps"),
    settingsSheet: byId("settingsSheet"),
    closeSettingsButton: byId("closeSettingsButton"),
    inputPrimaryModeSeg: byId("inputPrimaryModeSeg"),
    voiceModeSeg: byId("voiceModeSeg"),
    macVoicePresetRow: byId("macVoicePresetRow"),
    macVoicePreset: byId("macVoicePreset"),
    liveSyncTypingToggle: byId("liveSyncTypingToggle"),
    showVibePhrasesToggle: byId("showVibePhrasesToggle"),
    pointerSpeed: byId("pointerSpeed"),
    pointerSpeedValue: byId("pointerSpeedValue"),
    scrollSpeed: byId("scrollSpeed"),
    scrollSpeedValue: byId("scrollSpeedValue"),
    pointerAccelToggle: byId("pointerAccelToggle"),
    naturalScrollToggle: byId("naturalScrollToggle"),
    hapticToggle: byId("hapticToggle"),
    leftHandedToggle: byId("leftHandedToggle"),
    orientationButton: byId("orientationButton"),
    orientationStatus: byId("orientationStatus"),
    resetPairingButton: byId("resetPairingButton"),
    phrasesSheet: byId("phrasesSheet"),
    closePhrasesButton: byId("closePhrasesButton"),
    addPhraseForm: byId("addPhraseForm"),
    newPhraseInput: byId("newPhraseInput"),
    phrasesEditorList: byId("phrasesEditorList"),
    resetPhrasesButton: byId("resetPhrasesButton"),
    donePhrasesButton: byId("donePhrasesButton"),
    toast: byId("toast")
  };

  const prefs = {
    pointerSpeed: 1.3,
    scrollSpeed: 1.2,
    pointerAccel: true,
    naturalScroll: true,
    hapticEnabled: true,
    leftHanded: false,
    voiceMode: "phone",
    macVoicePreset: "fnSpace",
    inputPrimaryMode: "keyboard",
    liveSyncTyping: true,
    vibeSubmitWithEnter: true,
    showVibePhrases: false,
    lastMode: "pointer",
    pointerSubMode: "normal"
  };

  const state = {
    socket: null,
    authenticated: false,
    connected: false,
    reconnectAttempt: 0,
    reconnectTimer: 0,
    connectTimer: 0,
    livenessProbeTimer: 0,
    backgroundSuspendTimer: 0,
    pingTimer: 0,
    watchdogTimer: 0,
    lastMessageAt: 0,
    lastFlushAt: 0,
    flushTimer: 0,
    smoothedVelocity: 0,
    pageSuspended: false,
    suppressReconnect: false,
    mode: "pointer",
    pointerSubMode: "normal",
    appsExpanded: false,
    pairCode: "",
    token: "",
    apps: [],
    installedApps: [],
    vibeTarget: null,
    vibeFocusRequest: 0,
    vibePhrases: [...DEFAULT_VIBE_PHRASES],
    pickingVibeApp: false,
    screenActive: false,
    screenNextTimer: 0,
    screenWatchdog: 0,
    screenZoomed: false,
    screenBlobURL: null,
    activeAINotice: null,
    aiNoticeTimer: 0,
    dragLatched: false,
    keyboardComposing: false,
    keyboardSyncedText: "",
    activeInputPanel: "keyboard",
    macVoiceActive: false,
    macVoiceHolding: false,
    prefsDirty: false,
    prefsSyncTimer: 0,
    keyboardRevision: 0,
    keyboardSendID: 0,
    keyboardPending: null,
    keyboardSendTimer: 0,
    vibePending: null,
    vibeSendTimer: 0,
    speechRecognition: null,
    speechTargetInput: null,
    speechTargetButton: null,
    speechStarting: false,
    speechListening: false,
    speechStartTimer: 0,
    speechBaseValue: "",
    orientationLockActive: false,
    orientationEnteredFullscreen: false,
    scrollMomentumFrame: 0,
    scrollVelocityX: 0,
    scrollVelocityY: 0,
    scrollSampleAt: 0,
    wakeLock: null,
    pendingMoveX: 0,
    pendingMoveY: 0,
    pendingScrollX: 0,
    pendingScrollY: 0,
    frameRequested: false,
    toastTimer: 0,
    lastTapAt: 0,
    lastTapX: 0,
    lastTapY: 0,
    tapStreak: 0,
    hintDismissed: false,
    system: {
      volume: 0.5,
      muted: false,
      brightness: 0.7,
      brightnessSupported: true
    },
    baselineViewportHeight: window.innerHeight
  };

  const touchpadControllers = [];

  function storageGet(key) {
    try { return localStorage.getItem(key); } catch { return null; }
  }
  function storageSet(key, value) {
    try { localStorage.setItem(key, value); } catch { /* ignore */ }
  }
  function storageRemove(key) {
    try { localStorage.removeItem(key); } catch { /* ignore */ }
  }
  function clamp(value, minimum, maximum) {
    return Math.min(Math.max(value, minimum), maximum);
  }

  function normalizeSavedMode(rawMode) {
    if (rawMode === "pointer" || rawMode === "control" || rawMode === "screen") return rawMode;
    if (rawMode === "apps" || rawMode === "shortcuts") return "control";
    return "pointer";
  }

  function createDeviceIdentity() {
    let id = storageGet(STORAGE.deviceId);
    if (!id) {
      id = typeof crypto.randomUUID === "function"
        ? crypto.randomUUID()
        : `device-${Date.now()}-${Math.random().toString(16).slice(2)}`;
      storageSet(STORAGE.deviceId, id);
    }
    const ua = navigator.userAgent || "";
    const xiaomiMatch = ua.match(/\b(?:Xiaomi|Redmi|POCO|MIX|MI)\s+[^;)]*/i);
    const androidModelMatch = ua.match(/Android[^;)]*;\s*([^;)]+?)(?:\s+Build\/|\))/i);
    const ipadMatch = /iPad/i.test(ua) ? "iPad" : (/iPhone/i.test(ua) ? "iPhone" : "");
    const model = (xiaomiMatch?.[0] || androidModelMatch?.[1] || ipadMatch || "")
      .replace(/\s+Build\/.*$/i, "")
      .trim() || null;
    const name = storageGet(STORAGE.deviceName) || model || "移动设备";
    if (!storageGet(STORAGE.deviceName)) storageSet(STORAGE.deviceName, name);
    return { id, name, model };
  }

  const device = createDeviceIdentity();
  state.token = storageGet(STORAGE.token) || "";
  state.pairCode = new URL(window.location.href).searchParams.get("pair")?.trim().toUpperCase() || "";

  function setConnectionState(kind, text) {
    if (elements.connectionBar) elements.connectionBar.dataset.state = kind;
    if (elements.connectionText) elements.connectionText.textContent = text;
  }

  function showPairPanel(message = "") {
    closeKeyboard();
    elements.appShell?.classList.add("is-pairing");
    elements.pairPanel.hidden = false;
    elements.controlPanel.hidden = true;
    if (elements.bottomNavDock) elements.bottomNavDock.hidden = true;
    elements.pairMessage.textContent = message;
    elements.pairCode.setAttribute("aria-invalid", String(Boolean(message)));
    if (state.pairCode) elements.pairCode.value = state.pairCode;
    if (document.activeElement !== elements.pairCode && message) {
      window.setTimeout(() => elements.pairCode.focus(), 30);
    }
  }

  function showControls() {
    elements.appShell?.classList.remove("is-pairing");
    elements.pairPanel.hidden = true;
    elements.controlPanel.hidden = false;
    if (elements.bottomNavDock) elements.bottomNavDock.hidden = false;
    elements.pairMessage.textContent = "";
    requestAnimationFrame(() => {
      updateNavIndicator(false);
      resizeActivePad();
    });
  }

  function showToast(message, duration = 2000) {
    window.clearTimeout(state.toastTimer);
    elements.toast.textContent = message;
    elements.toast.hidden = false;
    state.toastTimer = window.setTimeout(() => {
      elements.toast.hidden = true;
    }, duration);
  }

  function haptic(pattern = 10) {
    if (!prefs.hapticEnabled) return;
    if (typeof navigator.vibrate === "function") navigator.vibrate(pattern);
  }

  function dismissTouchpadHint() {
    if (state.hintDismissed || !elements.touchpadHint) return;
    state.hintDismissed = true;
    elements.touchpadHint.hidden = true;
  }

  function websocketURL() {
    return `wss://${window.location.host}/ws`;
  }

  function sendJSON(value) {
    if (!state.socket || state.socket.readyState !== WebSocket.OPEN) return false;
    state.socket.send(JSON.stringify(value));
    return true;
  }

  function sendHello() {
    const auth = state.token
      ? { method: "token", token: state.token }
      : { method: "pair", code: state.pairCode };
    sendJSON({ t: "hello", v: PROTOCOL_VERSION, device, auth });
  }

  function requestAppsRefresh() {
    if (state.connected) sendJSON({ t: "apps" });
  }

  function requestInstalledApps() {
    if (state.connected) sendJSON({ t: "apps", scope: "all" });
  }

  function requestSystemState() {
    if (state.connected) sendJSON({ t: "systemState" });
  }

  function connect() {
    if (state.pageSuspended) return;
    window.clearTimeout(state.reconnectTimer);
    state.reconnectTimer = 0;
    window.clearTimeout(state.connectTimer);
    state.connectTimer = 0;
    window.clearTimeout(state.livenessProbeTimer);
    state.livenessProbeTimer = 0;
    state.suppressReconnect = false;
    closeSocket(false);

    if (!state.token && !state.pairCode) {
      setConnectionState("offline", "需要配对");
      showPairPanel("");
      return;
    }

    setConnectionState("connecting", "正在连接 Mac");
    elements.reconnectButton.hidden = true;
    let socket;
    try {
      socket = new WebSocket(websocketURL());
    } catch {
      setConnectionState("offline", "无法建立安全连接");
      showPairPanel("请确认已安装 Mac 的局域网证书。");
      return;
    }

    socket.binaryType = "arraybuffer";
    state.socket = socket;

    // 防止切后台刚恢复 Wi-Fi 时 WebSocket 一直卡在 CONNECTING 假死
    state.connectTimer = window.setTimeout(() => {
      state.connectTimer = 0;
      if (state.socket !== socket || state.authenticated) return;
      try { socket.close(4001, "Connect timeout"); } catch { /* ignore */ }
      if (state.socket === socket) {
        state.socket = null;
        handleDisconnect();
      }
    }, 4000);

    socket.addEventListener("open", () => {
      if (state.socket !== socket) return;
      state.reconnectAttempt = 0;
      state.lastMessageAt = Date.now();
      setConnectionState("connecting", "正在验证设备");
      sendHello();
    });

    socket.addEventListener("message", (event) => {
      if (state.socket !== socket) return;
      state.lastMessageAt = Date.now();
      if (state.livenessProbeTimer) {
        window.clearTimeout(state.livenessProbeTimer);
        state.livenessProbeTimer = 0;
      }
      if (event.data instanceof ArrayBuffer) {
        handleBinaryMessage(event.data);
        return;
      }
      if (typeof event.data !== "string") return;
      try {
        handleMessage(JSON.parse(event.data));
      } catch {
        showToast("Mac 返回了无法识别的消息。");
      }
    });

    socket.addEventListener("close", () => {
      if (state.socket !== socket) return;
      window.clearTimeout(state.connectTimer);
      state.connectTimer = 0;
      state.socket = null;
      handleDisconnect();
    });

    socket.addEventListener("error", () => {
      if (state.socket !== socket) return;
      setConnectionState("offline", "连接失败");
    });
  }

  function closeSocket(shouldReconnect) {
    stopScreen(true);
    stopConnectionTimers();
    window.clearTimeout(state.connectTimer);
    state.connectTimer = 0;
    window.clearTimeout(state.livenessProbeTimer);
    state.livenessProbeTimer = 0;
    const socket = state.socket;
    state.socket = null;
    if (socket) {
      socket.onopen = null;
      socket.onmessage = null;
      socket.onclose = null;
      socket.onerror = null;
      try { socket.close(1000, "Client reconnect"); } catch { /* ignore */ }
    }
    state.authenticated = false;
    state.connected = false;
    if (elements.keyboardButton) elements.keyboardButton.disabled = true;
    closeKeyboard();
    if (elements.controlModeButton) elements.controlModeButton.disabled = true;
    if (elements.screenModeButton) elements.screenModeButton.disabled = true;
    if (shouldReconnect) scheduleReconnect();
  }

  function handleDisconnect() {
    stopScreen(false);
    const wasAuthenticated = state.authenticated;
    state.authenticated = false;
    state.connected = false;
    releaseAll(false);
    if (elements.keyboardButton) elements.keyboardButton.disabled = true;
    closeKeyboard();
    if (elements.controlModeButton) elements.controlModeButton.disabled = true;
    if (elements.screenModeButton) elements.screenModeButton.disabled = true;
    stopConnectionTimers();
    releaseWakeLock();

    if (state.suppressReconnect) {
      elements.reconnectButton.hidden = false;
      return;
    }
    setConnectionState("offline", wasAuthenticated ? "连接已断开" : "无法连接 Mac");
    scheduleReconnect();
  }

  function scheduleReconnect() {
    if (state.pageSuspended || state.suppressReconnect || state.reconnectTimer) return;
    const base = Math.min(1000 * (2 ** state.reconnectAttempt), RECONNECT_MAX_MS);
    const delayMs = base + Math.floor(Math.random() * 350);
    state.reconnectAttempt += 1;
    elements.reconnectButton.hidden = false;
    state.reconnectTimer = window.setTimeout(() => {
      state.reconnectTimer = 0;
      connect();
    }, delayMs);
  }

  function startConnectionTimers() {
    stopConnectionTimers();
    state.lastMessageAt = Date.now();
    state.pingTimer = window.setInterval(() => {
      if (state.authenticated) sendJSON({ t: "ping", id: Date.now() });
    }, PING_INTERVAL_MS);
    state.watchdogTimer = window.setInterval(() => {
      if (!state.socket || state.socket.readyState !== WebSocket.OPEN) return;
      if (Date.now() - state.lastMessageAt <= WATCHDOG_MS) return;
      try { state.socket.close(4000, "Heartbeat timeout"); } catch { /* ignore */ }
    }, 1000);
  }

  function stopConnectionTimers() {
    window.clearInterval(state.pingTimer);
    window.clearInterval(state.watchdogTimer);
    state.pingTimer = 0;
    state.watchdogTimer = 0;
  }

  function handleMessage(message) {
    switch (message.t) {
      case "welcome":
        handleWelcome(message);
        break;
      case "apps":
        if (message.scope === "all") state.installedApps = Array.isArray(message.apps) ? message.apps : [];
        else state.apps = Array.isArray(message.apps) ? message.apps : [];
        renderApps();
        break;
      case "systemState":
        applySystemState(message);
        break;
      case "focusResult":
        if (message.id !== state.vibeFocusRequest || message.appId !== state.vibeTarget?.id) break;
        elements.vibeTargetStatus.textContent = `${state.vibeTarget.name} · ${message.message}`;
        break;
      case "screen":
        receiveScreen(message);
        break;
      case "aiNotice":
        showAINotice(message);
        break;
      case "aiNoticeDismiss":
        if (!message.id || state.aiNotice?.id === message.id) {
          dismissAINotice(false);
        }
        break;
      case "denied":
        handleDenied(message);
        break;
      case "notice":
        if (message.message) showToast(message.message);
        break;
      case "textResult":
        handleTextResult(message);
        break;
      case "pong":
        break;
      default:
        break;
    }
  }

  function handleWelcome(message) {
    state.authenticated = true;
    state.connected = true;
    state.suppressReconnect = false;
    state.reconnectAttempt = 0;
    if (typeof message.token === "string" && message.token) {
      state.token = message.token;
      storageSet(STORAGE.token, state.token);
    }
    state.pairCode = "";
    scrubPairCodeFromURL();
    if (message.prefs && typeof message.prefs === "object") {
      applyRemotePrefs(message.prefs);
    } else {
      schedulePrefsSync(true);
    }
    elements.hostName.textContent = message.host?.name || "这台 Mac";
    elements.keyboardButton.disabled = message.features?.keyboard !== true;
    const controlDisabled = message.features?.appSwitching === false && message.features?.shortcuts === false;
    if (elements.controlModeButton) elements.controlModeButton.disabled = controlDisabled;
    if (elements.screenModeButton) elements.screenModeButton.disabled = false;
    if (state.mode === "control" && controlDisabled) setMode("pointer");
    showControls();
    const accessibilityMissing = message.features?.accessibility === false;
    setConnectionState(accessibilityMissing ? "limited" : "connected",
      accessibilityMissing ? "已连接 · Mac 需授权" : "已连接");
    elements.reconnectButton.hidden = true;
    startConnectionTimers();
    requestWakeLock();
    if (accessibilityMissing) {
      showToast("请在 Mac 的辅助功能设置中允许灵动岛。", 3600);
    }
    updateKeyboardDraft();
    updateVibeSendState();
    requestAppsRefresh();
    requestInstalledApps();
    requestSystemState();
  }

  function handleDenied(message) {
    const reason = String(message.reason || "unknown");
    const text = message.message || "连接被 Mac 拒绝。";
    const needsNewPairing = reason === "unknown" || reason === "expiredCode" || reason === "invalidDevice";
    state.suppressReconnect = needsNewPairing || reason === "busy" || reason === "blocked";
    setConnectionState("offline", text);

    if (reason === "unknown") {
      state.token = "";
      storageRemove(STORAGE.token);
      showPairPanel("此设备需要重新配对。");
      return;
    }
    if (reason === "expiredCode" || reason === "invalidDevice") {
      state.token = "";
      state.pairCode = "";
      storageRemove(STORAGE.token);
      showPairPanel(text);
      return;
    }
    if (reason === "busy" || reason === "blocked") {
      elements.reconnectButton.hidden = false;
      showToast(text, 3000);
      return;
    }
    showPairPanel(text);
  }

  function scrubPairCodeFromURL() {
    try {
      const url = new URL(window.location.href);
      if (!url.searchParams.has("pair")) return;
      url.searchParams.delete("pair");
      window.history.replaceState({}, "", `${url.pathname}${url.search}${url.hash}`);
    } catch { /* ignore */ }
  }

  // ===== 指针与滚动队列 =====
  // 复用 9 字节二进制缓冲区，避免 120Hz 滑动时高频分配 ArrayBuffer 触发 GC 卡顿
  const BINARY_FRAME_BUFFER = new ArrayBuffer(9);
  const BINARY_FRAME_VIEW = new DataView(BINARY_FRAME_BUFFER);
  const MOVE_FLUSH_INTERVAL_MS = 7;

  function queueMove(dx, dy) {
    if (!Number.isFinite(dx) || !Number.isFinite(dy)) return;
    state.pendingMoveX = clamp(state.pendingMoveX + dx, -10000, 10000);
    state.pendingMoveY = clamp(state.pendingMoveY + dy, -10000, 10000);
    scheduleFastFlush();
  }

  function queueScroll(dx, dy) {
    if (!Number.isFinite(dx) || !Number.isFinite(dy)) return;
    state.pendingScrollX = clamp(state.pendingScrollX + dx, -10000, 10000);
    state.pendingScrollY = clamp(state.pendingScrollY + dy, -10000, 10000);
    scheduleFastFlush();
  }

  // 零延迟首包直发 + 7ms (~140Hz) 高频节流：消除原 rAF 额外 8~16.6ms 渲染等待延迟
  function scheduleFastFlush() {
    const elapsed = performance.now() - state.lastFlushAt;
    if (elapsed >= MOVE_FLUSH_INTERVAL_MS) {
      if (state.flushTimer) {
        window.clearTimeout(state.flushTimer);
        state.flushTimer = 0;
      }
      flushInput();
      return;
    }
    if (state.flushTimer) return;
    state.flushTimer = window.setTimeout(() => {
      state.flushTimer = 0;
      flushInput();
    }, Math.max(1, MOVE_FLUSH_INTERVAL_MS - elapsed));
  }

  function flushInput() {
    state.frameRequested = false;
    if (state.flushTimer) {
      window.clearTimeout(state.flushTimer);
      state.flushTimer = 0;
    }
    if (!state.connected || !state.socket || state.socket.readyState !== WebSocket.OPEN) {
      state.pendingMoveX = 0;
      state.pendingMoveY = 0;
      state.pendingScrollX = 0;
      state.pendingScrollY = 0;
      return;
    }
    let sent = false;
    if (Math.abs(state.pendingMoveX) >= 0.01 || Math.abs(state.pendingMoveY) >= 0.01) {
      sendBinaryFrame(0x01, state.pendingMoveX, state.pendingMoveY);
      state.pendingMoveX = 0;
      state.pendingMoveY = 0;
      sent = true;
    }
    if (Math.abs(state.pendingScrollX) >= 0.01 || Math.abs(state.pendingScrollY) >= 0.01) {
      const now = performance.now();
      const dt = state.scrollSampleAt ? clamp(now - state.scrollSampleAt, 4, 40) : 12;
      const weight = state.scrollSampleAt ? 1 - Math.exp(-dt / 28) : 1;
      state.scrollVelocityX += (state.pendingScrollX / dt - state.scrollVelocityX) * weight;
      state.scrollVelocityY += (state.pendingScrollY / dt - state.scrollVelocityY) * weight;
      state.scrollSampleAt = now;
      sendBinaryFrame(0x02, state.pendingScrollX, state.pendingScrollY);
      state.pendingScrollX = 0;
      state.pendingScrollY = 0;
      sent = true;
    }
    if (sent) state.lastFlushAt = performance.now();
  }

  function sendBinaryFrame(type, x, y) {
    if (!state.socket || state.socket.readyState !== WebSocket.OPEN) return;
    BINARY_FRAME_VIEW.setUint8(0, type);
    BINARY_FRAME_VIEW.setFloat32(1, x, true);
    BINARY_FRAME_VIEW.setFloat32(5, y, true);
    state.socket.send(BINARY_FRAME_BUFFER);
  }

  function sendButton(button, operation, clicks = 1) {
    if (!state.connected) return;
    stopScrollMomentum();
    flushInput();
    sendJSON({ t: "button", button, op: operation, clicks });
  }

  function sendShortcut(action, toastText = "") {
    if (!state.connected || !action) return;
    stopScrollMomentum();
    flushInput();
    sendJSON({ t: "shortcut", action });
    haptic(10);
    if (toastText) showToast(toastText, 1200);
  }

  function sendKeyboardKey(key) {
    if (!state.connected || state.keyboardComposing) return;
    stopScrollMomentum();
    sendJSON({ t: "key", key });
    haptic(6);
  }

  function pointerGain(dx, dy, dtMs) {
    const base = prefs.pointerSpeed;
    const distance = Math.hypot(dx, dy);
    if (!prefs.pointerAccel) return base;
    const dt = clamp(dtMs, 4, 48);
    const rawVelocity = (distance / dt) * 16.67;
    // 对采样间隔抖动引发的速度尖峰做 EMA 平滑，保留原始方向零延迟，手感更接近原生妙控板
    state.smoothedVelocity = dtMs > 80
      ? rawVelocity
      : (state.smoothedVelocity * 0.58 + rawVelocity * 0.42);
    const velocity = state.smoothedVelocity;
    if (velocity < 0.85) {
      return base * (0.62 + 0.24 * (velocity / 0.85));
    }
    const norm = clamp((velocity - 0.85) / 22, 0, 1);
    const smooth = norm * norm * (3 - 2 * norm);
    const curve = 0.86 + 1.54 * smooth + (velocity > 26 ? Math.min((velocity - 26) * 0.028, 0.62) : 0);
    return base * curve;
  }

  function stopScrollMomentum(sendToMac = true) {
    if (!state.scrollMomentumFrame) return;
    window.cancelAnimationFrame(state.scrollMomentumFrame);
    state.scrollMomentumFrame = 0;
    if (sendToMac && state.connected) sendJSON({ t: "scroll", op: "momentumEnd" });
  }

  function startScrollMomentum(controller) {
    const now = performance.now();
    if (now - state.scrollSampleAt > 90) return;
    let vx = clamp(state.scrollVelocityX, -4, 4);
    let vy = clamp(state.scrollVelocityY, -4, 4);
    if (Math.hypot(vx, vy) < 0.08) return;
    sendJSON({ t: "scroll", op: "momentumBegin" });
    let lastAt = now;
    const tick = (timestamp) => {
      if (!state.connected || controller.hasPointers() || document.visibilityState === "hidden") {
        stopScrollMomentum();
        return;
      }
      const dt = clamp(timestamp - lastAt, 1, 32);
      lastAt = timestamp;
      const decay = Math.exp(-dt / 320);
      sendBinaryFrame(0x02, vx * 320 * (1 - decay), vy * 320 * (1 - decay));
      vx *= decay;
      vy *= decay;
      if (Math.hypot(vx, vy) < 0.012 || timestamp - now > 1400) {
        state.scrollMomentumFrame = 0;
        sendJSON({ t: "scroll", op: "momentumEnd" });
        return;
      }
      state.scrollMomentumFrame = window.requestAnimationFrame(tick);
    };
    state.scrollMomentumFrame = window.requestAnimationFrame(tick);
  }

  // ===== 60fps 光学点阵矩阵触控板引擎（柔和磨砂漫射微光 + 高斯径向涟漪，无生硬扫光） =====
  const padMatrixMap = new WeakMap();

  function createPadMatrixEngine(surfaceEl) {
    const canvas = surfaceEl?.querySelector(".pad-matrix-canvas");
    if (!canvas) {
      return {
        setPointers() {},
        triggerRipple() {},
        resize() {}
      };
    }
    const ctx = canvas.getContext("2d", { alpha: true });
    let width = 0;
    let height = 0;
    let dpr = 1;
    let activePoints = [];
    const trails = [];
    const ripples = [];
    let rafId = 0;
    const SPACING = 16;
    const RIPPLE_MS = 780;
    const TRAIL_MS = 320;

    function resize() {
      const rect = surfaceEl.getBoundingClientRect();
      if (rect.width < 2 || rect.height < 2) return;
      width = rect.width;
      height = rect.height;
      dpr = Math.min(window.devicePixelRatio || 1, 2);
      canvas.width = Math.round(width * dpr);
      canvas.height = Math.round(height * dpr);
      draw(performance.now(), false);
    }

    function schedule() {
      if (rafId) return;
      rafId = window.requestAnimationFrame((now) => {
        rafId = 0;
        draw(now, true);
      });
    }

    function draw(now, allowNext) {
      if (!ctx || width < 2 || height < 2) return;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, width, height);

      for (let i = trails.length - 1; i >= 0; i -= 1) {
        if (now - trails[i].t > TRAIL_MS) trails.splice(i, 1);
      }
      for (let i = ripples.length - 1; i >= 0; i -= 1) {
        if (now - ripples[i].t > RIPPLE_MS) ripples.splice(i, 1);
      }

      // 手指下方柔和磨砂白光底晕
      for (const pt of activePoints) {
        const grad = ctx.createRadialGradient(pt.x, pt.y, 0, pt.x, pt.y, 108);
        grad.addColorStop(0, "rgba(255, 255, 255, 0.068)");
        grad.addColorStop(0.55, "rgba(255, 255, 255, 0.022)");
        grad.addColorStop(1, "rgba(255, 255, 255, 0)");
        ctx.fillStyle = grad;
        ctx.fillRect(pt.x - 108, pt.y - 108, 216, 216);
      }

      // 轻触柔和漫射底晕（无生硬圆环边界）
      for (const rp of ripples) {
        const p = (now - rp.t) / RIPPLE_MS;
        if (p <= 0 || p >= 1) continue;
        const eased = 1 - ((1 - p) ** 3);
        const fade = (1 - p) ** 1.6;
        const glowRadius = 56 + eased * 124;
        const grad = ctx.createRadialGradient(rp.x, rp.y, 0, rp.x, rp.y, glowRadius);
        grad.addColorStop(0, `rgba(255, 255, 255, ${(0.065 * fade).toFixed(4)})`);
        grad.addColorStop(0.55, `rgba(255, 255, 255, ${(0.028 * fade).toFixed(4)})`);
        grad.addColorStop(1, "rgba(255, 255, 255, 0)");
        ctx.fillStyle = grad;
        ctx.fillRect(rp.x - glowRadius, rp.y - glowRadius, glowRadius * 2, glowRadius * 2);
      }

      const cols = Math.floor((width - 20) / SPACING);
      const rows = Math.floor((height - 20) / SPACING);
      const offsetX = (width - cols * SPACING) / 2;
      const offsetY = (height - rows * SPACING) / 2;
      const hasDynamic = activePoints.length > 0 || trails.length > 0 || ripples.length > 0;

      for (let r = 0; r <= rows; r += 1) {
        const y = offsetY + r * SPACING;
        for (let c = 0; c <= cols; c += 1) {
          const x = offsetX + c * SPACING;
          let energy = 0;

          // 跟手指尖高斯柔光
          for (const pt of activePoints) {
            const dist = Math.hypot(x - pt.x, y - pt.y);
            if (dist < 112) {
              const gauss = Math.exp(-(dist * dist) / (2 * 42 * 42));
              energy = Math.max(energy, gauss * 0.78);
            }
          }

          // 微弱顺滑拖尾
          if (trails.length > 0 && energy < 0.72) {
            for (const tr of trails) {
              const age = 1 - (now - tr.t) / TRAIL_MS;
              if (age <= 0) continue;
              const dist = Math.hypot(x - tr.x, y - tr.y);
              if (dist < 74) {
                const gauss = Math.exp(-(dist * dist) / (2 * 28 * 28)) * (age * age);
                energy = Math.max(energy, gauss * 0.42);
              }
            }
          }

          // 轻点高斯径向扩散微光（easeOutCubic 柔和扩展 + 宽衰减带，绝不刺眼）
          if (ripples.length > 0) {
            for (const rp of ripples) {
              const p = (now - rp.t) / RIPPLE_MS;
              if (p <= 0 || p >= 1) continue;
              const eased = 1 - ((1 - p) ** 3);
              const fade = (1 - p) ** 1.45;
              const dist = Math.hypot(x - rp.x, y - rp.y);
              const waveRadius = eased * 158;
              const sigma = 42 + eased * 18;
              const delta = dist - waveRadius;
              const ringGaussian = Math.exp(-(delta * delta) / (2 * sigma * sigma));
              const coreGaussian = Math.exp(-(dist * dist) / (2 * 52 * 52)) * (1 - eased * 0.75);
              const combined = Math.max(ringGaussian * 0.56, coreGaussian * 0.42) * fade;
              energy = Math.max(energy, combined);
            }
          }

          const alpha = 0.08 + energy * 0.72;
          const radius = 1.0 + energy * 1.05;
          ctx.fillStyle = `rgba(255,255,255,${alpha.toFixed(3)})`;
          ctx.beginPath();
          ctx.arc(x, y, radius, 0, Math.PI * 2);
          ctx.fill();
        }
      }

      if (allowNext && hasDynamic) {
        schedule();
      }
    }

    const observer = typeof ResizeObserver === "function" ? new ResizeObserver(resize) : null;
    observer?.observe(surfaceEl);
    requestAnimationFrame(resize);

    const api = {
      setPointers(points, clientRect) {
        const now = performance.now();
        activePoints = points.map((pt) => ({ x: pt.x - clientRect.left, y: pt.y - clientRect.top }));
        for (const pt of activePoints) {
          trails.push({ x: pt.x, y: pt.y, t: now });
          if (trails.length > 24) trails.shift();
        }
        schedule();
      },
      triggerRipple(clientX, clientY) {
        const rect = surfaceEl.getBoundingClientRect();
        ripples.push({ x: clientX - rect.left, y: clientY - rect.top, t: performance.now() });
        if (ripples.length > 5) ripples.shift();
        schedule();
      },
      resize
    };
    padMatrixMap.set(surfaceEl, api);
    return api;
  }

  function resizeActivePad() {
    if (state.mode === "pointer") {
      const target = state.pointerSubMode === "vibe" ? elements.vibeTouchpad : elements.touchpad;
      padMatrixMap.get(target)?.resize();
    } else if (state.mode === "screen") {
      padMatrixMap.get(elements.screenTouchpad)?.resize();
    }
  }

  // ===== 通用触控板控制器组件（光学点阵矩阵 + 双击按住拖拽 + 防误触右键 + 三指切桌面） =====
  function createTouchpadController(surfaceEl, options = {}) {
    if (!surfaceEl) return null;
    const pointers = new Map();
    const matrix = createPadMatrixEngine(surfaceEl);
    let gesture = null;
    let tapHoldTimer = 0;
    const stateBadge = surfaceEl.querySelector("[data-pad-state]") || (options.primary ? elements.touchpadState : null);

    function updateRings() {
      const bounds = surfaceEl.getBoundingClientRect();
      matrix.setPointers([...pointers.values()], bounds);
    }

    function centerOfPointers() {
      let x = 0;
      let y = 0;
      for (const point of pointers.values()) {
        x += point.x;
        y += point.y;
      }
      const count = Math.max(pointers.size, 1);
      return { x: x / count, y: y / count };
    }

    function syncBadge() {
      if (stateBadge) stateBadge.hidden = !state.dragLatched && !gesture?.tapDragging;
    }

    function engageTapHoldDrag() {
      if (!gesture || gesture.tapDragging || pointers.size !== 1 || state.dragLatched) return;
      gesture.tapDragging = true;
      gesture.tapHoldCandidate = false;
      state.tapStreak = 0;
      state.lastTapAt = 0;
      sendButton("left", "down");
      updateDragButtons();
      syncBadge();
      haptic(14);
    }

    function onPointerDown(event) {
      if (!state.connected || event.button !== 0) return;
      if (event.target.closest("button")) return;
      event.preventDefault();
      stopScrollMomentum();
      surfaceEl.setPointerCapture?.(event.pointerId);
      pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      updateRings();
      surfaceEl.classList.add("is-active");
      const now = performance.now();

      if (pointers.size === 1) {
        state.scrollVelocityX = 0;
        state.scrollVelocityY = 0;
        state.scrollSampleAt = 0;
        const withinTapWindow = now - state.lastTapAt <= DOUBLE_TAP_WINDOW_MS;
        const withinTapDist = Math.hypot(
          event.clientX - state.lastTapX,
          event.clientY - state.lastTapY
        ) <= DOUBLE_TAP_DISTANCE_PX;
        const tapHoldCandidate = !state.dragLatched && state.tapStreak === 1 && withinTapWindow && withinTapDist;

        gesture = {
          startX: event.clientX,
          startY: event.clientY,
          lastX: event.clientX,
          lastY: event.clientY,
          lastAt: now,
          startedAt: now,
          maxPointers: 1,
          secondPointerDelayMs: Infinity,
          twoFingerDist: Infinity,
          tapHoldCandidate,
          tapDragging: false,
          moved: false,
          scrolling: false,
          threeFingerTriggered: false
        };
        window.clearTimeout(tapHoldTimer);
        if (tapHoldCandidate) {
          tapHoldTimer = window.setTimeout(engageTapHoldDrag, TAP_HOLD_DRAG_MS);
        }
        return;
      }

      window.clearTimeout(tapHoldTimer);
      if (gesture) {
        gesture.tapHoldCandidate = false;
        if (pointers.size > gesture.maxPointers) {
          gesture.maxPointers = pointers.size;
        }
        if (pointers.size === 2) {
          gesture.secondPointerDelayMs = Math.min(gesture.secondPointerDelayMs, now - gesture.startedAt);
          const pts = [...pointers.values()];
          gesture.twoFingerDist = Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y);
        }
        if (pointers.size === 2 || pointers.size === 3) {
          if (gesture.scrolling) {
            flushInput();
            sendJSON({ t: "scroll", op: "end" });
            gesture.scrolling = false;
          }
          const center = centerOfPointers();
          gesture.startX = center.x;
          gesture.startY = center.y;
          gesture.lastX = center.x;
          gesture.lastY = center.y;
          gesture.lastAt = now;
        }
      }
    }

    function onPointerMove(event) {
      if (!pointers.has(event.pointerId) || !gesture) return;
      event.preventDefault();
      pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      updateRings();
      const now = performance.now();

      if (gesture.maxPointers === 3 && pointers.size === 3) {
        if (gesture.threeFingerTriggered) return;
        const center = centerOfPointers();
        const totalDx = center.x - gesture.startX;
        const totalDy = center.y - gesture.startY;
        if (Math.hypot(totalDx, totalDy) < THREE_FINGER_THRESHOLD_PX) return;
        gesture.threeFingerTriggered = true;
        gesture.moved = true;
        if (options.primary) dismissTouchpadHint();
        if (Math.abs(totalDx) > Math.abs(totalDy)) {
          sendShortcut(totalDx < 0 ? "spaceRight" : "spaceLeft", totalDx < 0 ? "右侧桌面" : "左侧桌面");
        } else {
          sendShortcut(totalDy < 0 ? "missionControl" : "appExpose", totalDy < 0 ? "调度中心" : "应用窗口");
        }
        return;
      }

      if (pointers.size !== gesture.maxPointers || gesture.maxPointers > 2) return;
      const center = centerOfPointers();
      const dx = center.x - gesture.lastX;
      const dy = center.y - gesture.lastY;
      const totalMove = Math.hypot(center.x - gesture.startX, center.y - gesture.startY);
      const threshold = gesture.maxPointers === 1 ? (gesture.tapHoldCandidate ? 2.2 : 2.0) : 2.0;
      if (!gesture.moved && !state.dragLatched && !gesture.tapDragging && totalMove < threshold) return;

      if (gesture.tapHoldCandidate && !gesture.tapDragging && gesture.maxPointers === 1) {
        window.clearTimeout(tapHoldTimer);
        engageTapHoldDrag();
      }

      const dtMs = now - gesture.lastAt;
      gesture.lastX = center.x;
      gesture.lastY = center.y;
      gesture.lastAt = now;
      gesture.moved = true;
      if (options.primary) dismissTouchpadHint();
      window.clearTimeout(tapHoldTimer);

      if (gesture.maxPointers === 2 && !state.dragLatched && !gesture.tapDragging) {
        if (!gesture.scrolling) {
          sendJSON({ t: "scroll", op: "begin" });
          gesture.scrolling = true;
        }
        const dir = prefs.naturalScroll ? 1 : -1;
        const scale = prefs.scrollSpeed * dir;
        queueScroll(dx * scale, dy * scale);
      } else if (gesture.maxPointers === 1) {
        const gain = pointerGain(dx, dy, dtMs);
        queueMove(dx * gain, dy * gain);
      }
    }

    function onPointerEnd(event) {
      if (!pointers.has(event.pointerId)) return;
      event.preventDefault();
      window.clearTimeout(tapHoldTimer);
      pointers.delete(event.pointerId);
      updateRings();

      if (gesture?.scrolling) {
        flushInput();
        sendJSON({ t: "scroll", op: "end" });
        gesture.scrolling = false;
      }

      if (pointers.size > 0) return;

      if (gesture) {
        const duration = performance.now() - gesture.startedAt;
        if (gesture.tapDragging) {
          sendButton("left", "up");
        } else if (gesture.maxPointers === 2 && gesture.moved) {
          startScrollMomentum(controller);
        } else if (!state.dragLatched && !gesture.moved && gesture.maxPointers === 1 && duration < 380) {
          matrix.triggerRipple(gesture.startX, gesture.startY);
          const now = performance.now();
          const withinWindow = now - state.lastTapAt <= DOUBLE_TAP_WINDOW_MS;
          const withinDistance = Math.hypot(
            gesture.startX - state.lastTapX,
            gesture.startY - state.lastTapY
          ) <= DOUBLE_TAP_DISTANCE_PX;
          state.tapStreak = withinWindow && withinDistance ? Math.min(state.tapStreak + 1, 3) : 1;
          state.lastTapAt = now;
          state.lastTapX = gesture.startX;
          state.lastTapY = gesture.startY;
          sendButton("left", "click", state.tapStreak);
          haptic(7);
        } else if (!state.dragLatched && !gesture.moved && gesture.maxPointers === 2 &&
                   duration < 280 &&
                   gesture.secondPointerDelayMs <= TWO_FINGER_SYNC_MS &&
                   gesture.twoFingerDist <= TWO_FINGER_MAX_DIST_PX) {
          matrix.triggerRipple(gesture.startX, gesture.startY);
          state.tapStreak = 0;
          sendButton("right", "click", 1);
          haptic(9);
        }
      }
      gesture = null;
      surfaceEl.classList.remove("is-active");
      updateDragButtons();
      syncBadge();
    }

    function reset() {
      window.clearTimeout(tapHoldTimer);
      pointers.clear();
      gesture = null;
      surfaceEl.classList.remove("is-active");
      updateRings();
      syncBadge();
    }

    surfaceEl.addEventListener("pointerdown", onPointerDown);
    surfaceEl.addEventListener("pointermove", onPointerMove);
    surfaceEl.addEventListener("pointerup", onPointerEnd);
    for (const type of ["pointercancel", "lostpointercapture"]) {
      surfaceEl.addEventListener(type, (event) => {
        if (pointers.has(event.pointerId)) releaseAll();
      });
    }
    surfaceEl.addEventListener("contextmenu", (event) => event.preventDefault());

    const controller = {
      reset,
      syncBadge,
      hasPointers: () => pointers.size > 0,
      isLongPressed: () => Boolean(gesture?.tapDragging)
    };
    touchpadControllers.push(controller);
    return controller;
  }

  function releaseAll(sendToMac = true) {
    stopScrollMomentum(sendToMac);
    if (sendToMac && state.connected) sendJSON({ t: "release" });
    saveKeyboardDraft();
    state.dragLatched = false;
    state.pendingMoveX = 0;
    state.pendingMoveY = 0;
    state.pendingScrollX = 0;
    state.pendingScrollY = 0;
    state.scrollVelocityX = 0;
    state.scrollVelocityY = 0;
    state.scrollSampleAt = 0;
    touchpadControllers.forEach((ctrl) => ctrl.reset());
    updateDragButtons();
  }

  function toggleDrag() {
    if (!state.connected) return;
    if (touchpadControllers.some((ctrl) => ctrl.isLongPressed())) {
      releaseAll();
      return;
    }
    state.dragLatched = !state.dragLatched;
    sendButton("left", state.dragLatched ? "down" : "up");
    updateDragButtons();
    haptic(12);
  }

  function updateDragButtons() {
    const active = state.dragLatched;
    elements.dragButton?.setAttribute("aria-pressed", String(active));
    elements.screenDragButton?.setAttribute("aria-pressed", String(active));
    document.querySelectorAll('[data-pad-action="drag"]').forEach((btn) => {
      btn.setAttribute("aria-pressed", String(active));
    });
    touchpadControllers.forEach((ctrl) => ctrl.syncBadge());
  }

  // ===== 竖条音量 / 亮度滑块 =====
  const sliderLock = {
    volume: { dragging: false, ignoreUntil: 0 },
    brightness: { dragging: false, ignoreUntil: 0 }
  };

  function applySystemState(message) {
    const now = performance.now();
    const volLocked = sliderLock.volume.dragging || now < sliderLock.volume.ignoreUntil;
    const briLocked = sliderLock.brightness.dragging || now < sliderLock.brightness.ignoreUntil;

    if (!volLocked) {
      if (typeof message.volume === "number" && Number.isFinite(message.volume)) {
        state.system.volume = clamp(message.volume, 0, 1);
      }
      if (typeof message.muted === "boolean") {
        state.system.muted = message.muted;
      }
    }
    if (!briLocked && typeof message.brightness === "number" && Number.isFinite(message.brightness)) {
      state.system.brightness = clamp(message.brightness, 0, 1);
    }
    if (typeof message.brightnessSupported === "boolean") {
      state.system.brightnessSupported = message.brightnessSupported;
    }
    renderLevelSliders();
  }

  // 滑块内部光学点阵：底部最亮，向上柔和渐隐无缝过渡到液面前沿（消除生硬阶梯）
  function drawSliderMatrix(sliderEl, level, muted, dragging) {
    const canvas = sliderEl.querySelector(".slider-matrix-canvas");
    if (!canvas) return;
    const rect = sliderEl.getBoundingClientRect();
    if (rect.width < 2 || rect.height < 2) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const w = rect.width;
    const h = rect.height;
    const cw = Math.round(w * dpr);
    const ch = Math.round(h * dpr);
    if (canvas.width !== cw || canvas.height !== ch) {
      canvas.width = cw;
      canvas.height = ch;
    }
    const ctx = canvas.getContext("2d", { alpha: true });
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);

    const effective = muted ? 0 : clamp(level, 0, 1);
    const yLine = h * (1 - effective);
    const spacing = 11;
    const cols = Math.floor((w - 14) / spacing);
    const rows = Math.floor((h - 14) / spacing);
    const offsetX = (w - cols * spacing) / 2;
    const offsetY = (h - rows * spacing) / 2;
    const activeHeight = Math.max(h - yLine, 1);
    const feather = 22;

    for (let r = 0; r <= rows; r += 1) {
      const y = offsetY + r * spacing;
      let alpha = 0.065;
      let radius = 0.9;

      if (effective > 0.005) {
        // 液面附近柔和羽化过渡，彻底消除硬切感
        const aboveEdge = yLine - y;
        const edgeMask = aboveEdge <= 0
          ? 1
          : clamp(1 - aboveEdge / feather, 0, 1) ** 2;

        if (edgeMask > 0.01) {
          // 底部 (y ≈ h) 最亮，越往上 (y → yLine) 越柔和渐隐
          const bottomProgress = clamp((y - yLine) / activeHeight, 0, 1);
          const smoothCurve = bottomProgress ** 1.35;
          const peakBoost = dragging ? 0.14 : 0;
          const activeAlpha = (0.14 + smoothCurve * (0.52 + effective * 0.24) + peakBoost) * edgeMask;
          const activeRadius = 0.95 + smoothCurve * (0.68 + (dragging ? 0.18 : 0)) * edgeMask;
          alpha = Math.max(alpha, activeAlpha);
          radius = Math.max(radius, activeRadius);
        }
      }

      ctx.fillStyle = `rgba(255,255,255,${clamp(alpha, 0, 0.95).toFixed(3)})`;
      for (let c = 0; c <= cols; c += 1) {
        const x = offsetX + c * spacing;
        ctx.beginPath();
        ctx.arc(x, y, radius, 0, Math.PI * 2);
        ctx.fill();
      }
    }
  }

  function renderLevelSliders() {
    const volPct = Math.round(state.system.volume * 100);
    const briPct = Math.round(state.system.brightness * 100);
    document.querySelectorAll('[data-level-slider="volume"]').forEach((el) => {
      const pct = state.system.muted ? 0 : volPct;
      const intensity = state.system.muted ? 0 : clamp(state.system.volume, 0, 1);
      el.style.setProperty("--level", `${pct}%`);
      el.style.setProperty("--intensity", intensity.toFixed(3));
      el.classList.toggle("is-muted", state.system.muted);
      el.setAttribute("aria-valuenow", String(volPct));
      const val = el.querySelector(".vslider-value");
      if (val) val.textContent = state.system.muted ? "静音" : String(volPct);
      const iconUse = el.querySelector("use");
      if (iconUse) {
        iconUse.setAttribute("href", state.system.muted || volPct === 0 ? "/icons.svg?v=17#mute" : (volPct < 45 ? "/icons.svg?v=17#volume-down" : "/icons.svg?v=17#volume-up"));
      }
      drawSliderMatrix(el, state.system.volume, state.system.muted, sliderLock.volume.dragging);
    });
    document.querySelectorAll('[data-level-slider="brightness"]').forEach((el) => {
      const intensity = clamp(state.system.brightness, 0, 1);
      el.style.setProperty("--level", `${briPct}%`);
      el.style.setProperty("--intensity", intensity.toFixed(3));
      el.setAttribute("aria-valuenow", String(briPct));
      const val = el.querySelector(".vslider-value");
      if (val) val.textContent = String(briPct);
      const sunSvg = el.querySelector(".vslider-icon-static svg");
      if (sunSvg) {
        sunSvg.style.transform = `scale(${0.86 + state.system.brightness * 0.24}) rotate(${Math.round(state.system.brightness * 90)}deg)`;
      }
      drawSliderMatrix(el, state.system.brightness, false, sliderLock.brightness.dragging);
    });
  }

  function bindVerticalSliders() {
    document.querySelectorAll("[data-level-slider]").forEach((sliderEl) => {
      const target = sliderEl.dataset.levelSlider;
      let drag = null;
      let lastSentAt = 0;
      let lastHapticBucket = -1;

      function emitLevel(val, force = false) {
        const now = performance.now();
        if (!force && now - lastSentAt < 40) return;
        lastSentAt = now;
        if (state.connected) {
          sendJSON({ t: "setLevel", target, value: val });
        }
      }

      sliderEl.addEventListener("pointerdown", (event) => {
        if (event.button !== 0 || event.target.closest("[data-mute-toggle]")) return;
        event.preventDefault();
        sliderEl.setPointerCapture?.(event.pointerId);
        const startValue = target === "volume" ? state.system.volume : state.system.brightness;
        const travel = Math.max(sliderEl.clientHeight * 0.85, 110);
        drag = { id: event.pointerId, startY: event.clientY, startValue, travel };
        if (sliderLock[target]) sliderLock[target].dragging = true;
        lastHapticBucket = Math.floor(startValue * 100 / 6);
        sliderEl.classList.add("is-dragging");
        renderLevelSliders();
        haptic(6);
      });

      sliderEl.addEventListener("pointermove", (event) => {
        if (!drag || drag.id !== event.pointerId) return;
        event.preventDefault();
        const deltaY = drag.startY - event.clientY;
        const next = clamp(drag.startValue + deltaY / drag.travel, 0, 1);
        if (target === "volume") {
          state.system.volume = next;
          if (next > 0.01) state.system.muted = false;
        } else {
          state.system.brightness = next;
        }
        renderLevelSliders();
        const pct = Math.round(next * 100);
        const bucket = Math.floor(pct / 6);
        if (pct === 0 || pct === 100) {
          if (bucket !== lastHapticBucket) {
            lastHapticBucket = bucket;
            haptic(14);
          }
        } else if (bucket !== lastHapticBucket) {
          lastHapticBucket = bucket;
          haptic(5);
        }
        emitLevel(next, false);
      });

      const endDrag = (event) => {
        if (!drag || drag.id !== event.pointerId) return;
        drag = null;
        sliderEl.classList.remove("is-dragging");
        if (sliderLock[target]) {
          sliderLock[target].dragging = false;
          sliderLock[target].ignoreUntil = performance.now() + 200;
        }
        const finalVal = target === "volume" ? state.system.volume : state.system.brightness;
        renderLevelSliders();
        emitLevel(finalVal, true);
      };
      sliderEl.addEventListener("pointerup", endDrag);
      sliderEl.addEventListener("pointercancel", endDrag);
      if (typeof ResizeObserver === "function") {
        new ResizeObserver(() => renderLevelSliders()).observe(sliderEl);
      }
    });

    document.querySelectorAll("[data-mute-toggle]").forEach((btn) => {
      bindControlPress(btn, () => {
        sendShortcut("mute");
      });
    });
  }

  // ===== 键盘实时同步与语音主控 =====
  function isMacHoldVoicePreset() {
    return prefs.voiceMode === "mac" && prefs.macVoicePreset === "rightOptionHold";
  }

  function renderInputPanelMode() {
    const preferVoice = prefs.inputPrimaryMode === "voice";
    const iconUse = elements.keyboardButtonIcon?.querySelector("use");
    if (iconUse) {
      iconUse.setAttribute("href", preferVoice ? "/icons.svg?v=17#mic" : "/icons.svg?v=17#keyboard");
    }
    if (elements.keyboardButtonLabel) {
      elements.keyboardButtonLabel.textContent = preferVoice ? "语音" : "键盘";
    }
    elements.keyboardButton?.classList.toggle("is-voice-entry", preferVoice);

    const showVoicePrimary = state.activeInputPanel === "voice";
    if (elements.keyboardPrimaryRow) elements.keyboardPrimaryRow.hidden = showVoicePrimary;
    if (elements.voicePrimaryRow) elements.voicePrimaryRow.hidden = !showVoicePrimary;

    const listening = state.macVoiceActive || state.macVoiceHolding ||
      ((state.speechStarting || state.speechListening) && state.speechTargetInput === elements.keyboardInput);

    if (elements.voicePrimaryButton) {
      elements.voicePrimaryButton.setAttribute("aria-pressed", String(listening));
    }
    if (elements.voiceButton) {
      const btnActive = (prefs.voiceMode === "mac" && (state.macVoiceActive || state.macVoiceHolding)) ||
        ((state.speechStarting || state.speechListening) && state.speechTargetInput === elements.keyboardInput);
      elements.voiceButton.setAttribute("aria-pressed", String(btnActive));
    }
    if (elements.vibeVoiceButton) {
      const vibeActive = (prefs.voiceMode === "mac" && (state.macVoiceActive || state.macVoiceHolding)) ||
        ((state.speechStarting || state.speechListening) && state.speechTargetInput === elements.vibeInput);
      elements.vibeVoiceButton.setAttribute("aria-pressed", String(vibeActive));
      if (elements.vibeVoiceLabel) {
        if (prefs.voiceMode === "mac") {
          if (isMacHoldVoicePreset()) {
            elements.vibeVoiceLabel.textContent = state.macVoiceHolding ? "松开结束 · Mac 录音中" : "按住说话 · 右 Option";
          } else if (prefs.macVoicePreset === "fnSpace") {
            elements.vibeVoiceLabel.textContent = state.macVoiceActive ? "正在录音 · 再点结束" : "点击语音输入 · 微信语音";
          } else {
            elements.vibeVoiceLabel.textContent = state.macVoiceActive ? "正在录音 · 再点结束" : "点击语音输入 · Mac 语音";
          }
        } else {
          elements.vibeVoiceLabel.textContent = vibeActive
            ? (state.speechStarting ? "正在唤醒语音…" : "正在聆听 · 点击结束")
            : "点击语音输入";
        }
      }
    }
    if (elements.voicePrimaryLabel) {
      if (prefs.voiceMode === "mac") {
        if (isMacHoldVoicePreset()) {
          elements.voicePrimaryLabel.textContent = state.macVoiceHolding ? "松开结束 · Mac 录音中" : "按住说话 · 右 Option";
        } else if (prefs.macVoicePreset === "fnSpace") {
          elements.voicePrimaryLabel.textContent = state.macVoiceActive ? "录音中 · 再点结束" : "点击说话 · 微信 Fn+空格";
        } else {
          elements.voicePrimaryLabel.textContent = state.macVoiceActive ? "再点停止 · Mac 语音中" : "点击开始 · Mac 语音";
        }
      } else {
        elements.voicePrimaryLabel.textContent = listening
          ? (state.speechStarting ? "正在启动手机语音…" : "正在听，点击结束")
          : "点击说话 · 手机转文字";
      }
    }
    if (elements.keyboardInput) {
      elements.keyboardInput.placeholder = prefs.liveSyncTyping ? "输入文字，实时同步到 Mac" : "输入文字后发送";
    }
  }

  function updateKeyboardViewport() {
    const viewport = window.visualViewport;
    if (viewport?.scale === 1) {
      elements.appShell.style.setProperty("--remote-viewport-height", `${viewport.height}px`);
      const shrunk = state.baselineViewportHeight - viewport.height > 130;
      const vibeFocused = document.activeElement === elements.vibeInput;
      elements.appShell.classList.toggle("is-vibe-ime-open", shrunk && vibeFocused);
    } else {
      elements.appShell.style.removeProperty("--remote-viewport-height");
      elements.appShell.classList.remove("is-vibe-ime-open");
    }
  }

  function openKeyboard(panelOverride = null) {
    if (!state.connected || elements.keyboardButton.disabled) return;
    releaseAll();
    state.activeInputPanel = panelOverride || prefs.inputPrimaryMode || "keyboard";
    if (prefs.liveSyncTyping) {
      elements.keyboardInput.value = "";
      state.keyboardSyncedText = "";
    }
    elements.keyboardTools.hidden = false;
    elements.keyboardButton.setAttribute("aria-expanded", "true");
    elements.appShell.classList.add("is-typing");
    renderInputPanelMode();
    updateKeyboardViewport();
    updateKeyboardDraft();
    requestAnimationFrame(resizeKeyboardInput);
    if (state.activeInputPanel === "keyboard") {
      elements.keyboardInput.focus({ preventScroll: true });
    }
  }

  function closeKeyboard(restoreFocus = false) {
    if (!elements.keyboardTools || elements.keyboardTools.hidden) return;
    if (state.speechTargetInput === elements.keyboardInput) stopVoiceInput();
    releaseMacVoiceHold();
    if (prefs.liveSyncTyping) {
      elements.keyboardInput.value = "";
      state.keyboardSyncedText = "";
    } else {
      saveKeyboardDraft();
    }
    elements.keyboardInput.blur();
    state.keyboardComposing = false;
    elements.keyboardTools.hidden = true;
    elements.keyboardButton.setAttribute("aria-expanded", "false");
    elements.appShell.classList.remove("is-typing");
    updateKeyboardViewport();
    if (restoreFocus && state.mode === "pointer" && state.pointerSubMode === "normal") {
      elements.keyboardButton.focus({ preventScroll: true });
    }
  }

  function saveKeyboardDraft() {
    try {
      if (prefs.liveSyncTyping) {
        sessionStorage.removeItem(DRAFT_STORAGE_KEY);
        return;
      }
      const value = elements.keyboardInput.value;
      if (value) sessionStorage.setItem(DRAFT_STORAGE_KEY, value);
      else sessionStorage.removeItem(DRAFT_STORAGE_KEY);
    } catch { /* ignore */ }
  }

  function syncKeyboardToMac() {
    if (!prefs.liveSyncTyping || !state.connected || state.keyboardComposing) return;
    const nextValue = elements.keyboardInput.value;
    if (nextValue === state.keyboardSyncedText) return;
    const prevChars = Array.from(state.keyboardSyncedText);
    const nextChars = Array.from(nextValue);
    let prefix = 0;
    const maxPrefix = Math.min(prevChars.length, nextChars.length);
    while (prefix < maxPrefix && prevChars[prefix] === nextChars[prefix]) {
      prefix += 1;
    }
    const deleteCount = prevChars.length - prefix;
    const insertText = nextChars.slice(prefix).join("");
    if (deleteCount === 0 && !insertText) {
      state.keyboardSyncedText = nextValue;
      return;
    }
    if (insertText.length > MAX_KEYBOARD_TEXT_LENGTH) {
      showToast("单次输入过长，请分段输入", 2000);
      return;
    }
    if (sendJSON({ t: "syncEdit", deleteCount, text: insertText })) {
      state.keyboardSyncedText = nextValue;
    }
  }

  function updateKeyboardDraft() {
    const value = elements.keyboardInput.value;
    const voiceBusy = (state.speechStarting || state.speechListening) && state.speechTargetInput === elements.keyboardInput;
    if (prefs.liveSyncTyping) {
      elements.sendTextButton.disabled = !state.connected || state.keyboardComposing;
      if (elements.sendTextButtonLabel) {
        elements.sendTextButtonLabel.textContent = "回车";
      }
    } else {
      elements.sendTextButton.disabled = !state.connected || !value || state.keyboardComposing || voiceBusy ||
        Boolean(state.keyboardPending) || value.length > MAX_KEYBOARD_TEXT_LENGTH;
      if (elements.sendTextButtonLabel) {
        elements.sendTextButtonLabel.textContent = state.keyboardPending ? "发送中" : "发送";
      }
      saveKeyboardDraft();
    }
    renderInputPanelMode();
  }

  function updateVibeSendState() {
    const value = elements.vibeInput.value.trim();
    const voiceBusy = (state.speechStarting || state.speechListening) && state.speechTargetInput === elements.vibeInput;
    elements.vibeSendButton.disabled = !state.connected || !value || voiceBusy || Boolean(state.vibePending) || value.length > MAX_KEYBOARD_TEXT_LENGTH;
    elements.vibeSendButton.textContent = state.vibePending ? "发送中" : "发送";
    renderInputPanelMode();
  }

  function sendKeyboardText() {
    if (state.keyboardComposing || !state.connected) return;
    if (prefs.liveSyncTyping) {
      syncKeyboardToMac();
      sendKeyboardKey("enter");
      elements.keyboardInput.value = "";
      state.keyboardSyncedText = "";
      resizeKeyboardInput();
      updateKeyboardDraft();
      return;
    }
    if (state.keyboardPending) return;
    const value = elements.keyboardInput.value;
    if (!value || value.length > MAX_KEYBOARD_TEXT_LENGTH) return;
    const id = ++state.keyboardSendID;
    const pending = { id, text: value, revision: state.keyboardRevision, source: "keyboard" };
    if (!sendJSON({ t: "text", id, text: value })) {
      showToast("连接已断开", 1600);
      return;
    }
    state.keyboardPending = pending;
    updateKeyboardDraft();
    state.keyboardSendTimer = window.setTimeout(() => {
      if (state.keyboardPending !== pending) return;
      state.keyboardPending = null;
      updateKeyboardDraft();
      showToast("未收到确认，请先检查 Mac", 2200);
    }, 5000);
  }

  function sendVibeText(customText = null) {
    if (!state.connected || state.vibePending) return;
    const raw = customText !== null ? customText : elements.vibeInput.value;
    const value = raw.trim();
    if (!value) return;
    if (value.length > MAX_KEYBOARD_TEXT_LENGTH) {
      showToast("这段文字太长，请分段发送。");
      return;
    }
    const id = ++state.keyboardSendID;
    const payload = {
      t: "text",
      id,
      text: value,
      ...(state.vibeTarget ? {
        appId: state.vibeTarget.id,
        action: elements.vibeSubmitWithEnter.checked ? "submit" : "insert"
      } : {})
    };
    const pending = { id, text: value, clearInput: customText === null, source: "vibe", submitAfter: !state.vibeTarget && elements.vibeSubmitWithEnter.checked };
    if (!sendJSON(payload)) {
      showToast("连接已断开，文字未发送。");
      return;
    }
    state.vibePending = pending;
    updateVibeSendState();
    state.vibeSendTimer = window.setTimeout(() => {
      if (state.vibePending !== pending) return;
      state.vibePending = null;
      updateVibeSendState();
      showToast("未收到确认，请检查 Mac 输入焦点。", 3000);
    }, 5000);
  }

  function handleTextResult(message) {
    if (state.vibePending && message.id === state.vibePending.id) {
      const pending = state.vibePending;
      window.clearTimeout(state.vibeSendTimer);
      state.vibePending = null;
      if (message.accepted === true) {
        if (pending.clearInput) {
          elements.vibeInput.value = "";
          resizeVibeInput();
        }
        if (pending.submitAfter) sendKeyboardKey("enter");
        elements.vibeTargetStatus.textContent = state.vibeTarget ? `${state.vibeTarget.name} · 已发送` : "已输入到 Mac";
        haptic(8);
      } else {
        showToast(message.message || "Mac 未能输入文字，请检查辅助功能权限。", 3200);
      }
      updateVibeSendState();
      return;
    }

    const pending = state.keyboardPending;
    if (!pending || message.id !== pending.id) return;
    window.clearTimeout(state.keyboardSendTimer);
    state.keyboardPending = null;
    if (message.accepted === true) {
      if (!state.keyboardComposing && state.keyboardRevision === pending.revision &&
          elements.keyboardInput.value === pending.text) {
        elements.keyboardInput.value = "";
      }
      updateKeyboardDraft();
      haptic(8);
    } else {
      updateKeyboardDraft();
      showToast(message.message || "Mac 未能输入文字，请检查辅助功能权限。", 3200);
    }
  }

  // ===== 语音输入（支持手机语音转文字 & Mac 电脑语音/微信输入法） =====
  function triggerMacVoice(op = "tap", appId = null) {
    if (!state.connected) return;
    const payload = { t: "macVoice", preset: prefs.macVoicePreset, op };
    if (appId) payload.appId = appId;
    sendJSON(payload);
    if (isMacHoldVoicePreset()) {
      if (op === "down") {
        state.macVoiceHolding = true;
        state.macVoiceActive = true;
        haptic(12);
      } else if (op === "up") {
        state.macVoiceHolding = false;
        state.macVoiceActive = false;
        haptic(8);
      } else {
        state.macVoiceActive = !state.macVoiceActive;
        state.macVoiceHolding = state.macVoiceActive;
        haptic(10);
      }
    } else {
      state.macVoiceActive = !state.macVoiceActive;
      haptic(12);
      showToast(state.macVoiceActive ? "已触发 Mac 语音输入" : "已发送停止语音快捷键", 1400);
    }
    renderInputPanelMode();
  }

  function releaseMacVoiceHold() {
    if (!state.macVoiceHolding) return;
    state.macVoiceHolding = false;
    state.macVoiceActive = false;
    if (state.connected) {
      sendJSON({ t: "macVoice", preset: prefs.macVoicePreset, op: "up" });
    }
    renderInputPanelMode();
  }

  function bindVoiceTriggerButton(button, options = {}) {
    if (!button) return;
    let holdPointerId = null;
    let holdStartedAt = 0;

    button.addEventListener("pointerdown", (event) => {
      if (event.button !== 0 || button.disabled) return;
      if (prefs.voiceMode === "mac" && isMacHoldVoicePreset()) {
        event.preventDefault();
        holdPointerId = event.pointerId;
        holdStartedAt = performance.now();
        button.setPointerCapture?.(event.pointerId);
        const appId = options.useVibeTarget ? state.vibeTarget?.id || null : null;
        triggerMacVoice("down", appId);
      }
    });

    const endHold = (event) => {
      if (holdPointerId === null || event.pointerId !== holdPointerId) return;
      event.preventDefault();
      holdPointerId = null;
      const duration = performance.now() - holdStartedAt;
      if (duration < 220 && options.switchToVoicePanelOnTap) {
        releaseMacVoiceHold();
        elements.keyboardInput.blur();
        state.activeInputPanel = "voice";
        renderInputPanelMode();
      } else if (duration < 220 && options.allowTapToggleFallback) {
        releaseMacVoiceHold();
        showToast("按住说话，松开结束（可在设置更换触发方式）", 2200);
      } else {
        releaseMacVoiceHold();
      }
    };
    button.addEventListener("pointerup", endHold);
    button.addEventListener("pointercancel", endHold);

    button.addEventListener("click", (event) => {
      if (button.disabled) return;
      if (prefs.voiceMode === "mac" && isMacHoldVoicePreset()) {
        event.preventDefault();
        return;
      }
      if (prefs.voiceMode === "mac") {
        const appId = options.useVibeTarget ? state.vibeTarget?.id || null : null;
        triggerMacVoice("tap", appId);
        return;
      }
      togglePhoneVoiceInput(options.targetInput, button);
    });
  }

  function speechRecognitionClass() {
    return window.SpeechRecognition || window.webkitSpeechRecognition || null;
  }

  function stopVoiceInput() {
    window.clearTimeout(state.speechStartTimer);
    state.speechStartTimer = 0;
    const recognition = state.speechRecognition;
    state.speechRecognition = null;
    state.speechStarting = false;
    if (recognition) {
      try {
        if (state.speechListening) recognition.stop();
        else recognition.abort();
      } catch { /* ignore */ }
    }
    const prevInput = state.speechTargetInput;
    state.speechListening = false;
    if (state.speechTargetButton) state.speechTargetButton.setAttribute("aria-pressed", "false");
    state.speechTargetInput = null;
    state.speechTargetButton = null;
    state.speechBaseValue = "";
    if (prevInput === elements.keyboardInput && prefs.liveSyncTyping) {
      syncKeyboardToMac();
    }
    updateKeyboardDraft();
    updateVibeSendState();
  }

  function togglePhoneVoiceInput(targetInput, targetButton) {
    const Recognition = speechRecognitionClass();
    if (!Recognition) {
      showToast("当前浏览器不支持手机语音，可在设置切为「Mac 电脑语音」。", 3200);
      return;
    }
    if (state.speechStarting || state.speechListening) {
      const sameTarget = state.speechTargetInput === targetInput;
      stopVoiceInput();
      if (sameTarget) return;
    }
    const recognition = new Recognition();
    recognition.lang = navigator.language?.toLowerCase().startsWith("zh") ? "zh-CN" : (navigator.language || "zh-CN");
    recognition.continuous = false;
    recognition.interimResults = true;
    state.speechRecognition = recognition;
    state.speechTargetInput = targetInput;
    state.speechTargetButton = targetButton;
    state.speechStarting = true;
    targetButton.setAttribute("aria-pressed", "true");
    updateKeyboardDraft();
    updateVibeSendState();

    recognition.onstart = () => {
      if (state.speechRecognition !== recognition) return;
      window.clearTimeout(state.speechStartTimer);
      state.speechStarting = false;
      state.speechListening = true;
      state.speechBaseValue = targetInput.value;
      if (targetInput === elements.vibeInput) elements.vibeTargetStatus.textContent = "正在听，请说话…";
      updateKeyboardDraft();
      updateVibeSendState();
      haptic(12);
    };
    recognition.onresult = (event) => {
      if (state.speechRecognition !== recognition) return;
      const parts = [];
      let allFinal = true;
      for (let i = 0; i < event.results.length; i += 1) {
        parts.push(event.results[i][0].transcript);
        if (!event.results[i].isFinal) allFinal = false;
      }
      const transcript = parts.join("").trim();
      const base = state.speechBaseValue.trimEnd();
      targetInput.value = base && transcript ? `${base} ${transcript}` : base || transcript;
      if (targetInput === elements.vibeInput) resizeVibeInput();
      else {
        resizeKeyboardInput();
        if (state.activeInputPanel === "voice" && elements.voicePrimaryLabel && transcript) {
          elements.voicePrimaryLabel.textContent = transcript.length > 18 ? `…${transcript.slice(-18)}` : transcript;
        }
        if (prefs.liveSyncTyping && allFinal) syncKeyboardToMac();
      }
      state.keyboardRevision += 1;
      updateKeyboardDraft();
      updateVibeSendState();
    };
    recognition.onerror = (event) => {
      if (state.speechRecognition !== recognition) return;
      stopVoiceInput();
      if (event.error === "not-allowed" || event.error === "service-not-allowed") {
        showToast("请允许浏览器使用麦克风后重试。", 3200);
      } else if (event.error !== "aborted") {
        showToast("语音输入未能启动，请检查网络和麦克风权限。", 2800);
      }
    };
    recognition.onend = () => {
      if (state.speechRecognition !== recognition) return;
      stopVoiceInput();
    };
    try {
      recognition.start();
      state.speechStartTimer = window.setTimeout(() => {
        if (state.speechRecognition === recognition && state.speechStarting) {
          stopVoiceInput();
          showToast("语音服务响应超时。", 2600);
        }
      }, 8000);
    } catch {
      stopVoiceInput();
      showToast("语音输入无法启动。", 2600);
    }
  }

  function resizeKeyboardInput() {
    const input = elements.keyboardInput;
    input.style.height = "auto";
    input.style.height = `${Math.min(Math.max(input.scrollHeight, 40), 56)}px`;
  }

  function resizeVibeInput() {
    const input = elements.vibeInput;
    input.style.height = "auto";
    input.style.height = `${Math.min(Math.max(input.scrollHeight, 42), 96)}px`;
  }

  // ===== 常用短句 =====
  function loadVibePhrases() {
    const raw = storageGet(STORAGE.vibePhrases);
    if (!raw) return;
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed) && parsed.length > 0) {
        state.vibePhrases = parsed.map((s) => String(s).trim()).filter(Boolean).slice(0, 16);
      }
    } catch { /* ignore */ }
  }

  function renderVibePhrases() {
    elements.vibePhrases.replaceChildren();
    state.vibePhrases.forEach((phrase) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "phrase-chip";
      btn.textContent = phrase;
      bindControlPress(btn, () => {
        sendVibeText(phrase);
      });
      elements.vibePhrases.append(btn);
    });
  }

  function saveVibePhrases() {
    state.vibePhrases = state.vibePhrases.map((s) => String(s).trim()).filter(Boolean).slice(0, 16);
    storageSet(STORAGE.vibePhrases, JSON.stringify(state.vibePhrases));
    renderVibePhrases();
    schedulePrefsSync();
  }

  function renderPhrasesEditor() {
    if (!elements.phrasesEditorList) return;
    elements.phrasesEditorList.replaceChildren();
    if (!state.vibePhrases.length) {
      const empty = document.createElement("div");
      empty.className = "empty-apps";
      empty.textContent = "还没有常用文案，在上方添加一条吧";
      elements.phrasesEditorList.append(empty);
      return;
    }
    state.vibePhrases.forEach((phrase, index) => {
      const row = document.createElement("div");
      row.className = "phrase-edit-row";

      const input = document.createElement("input");
      input.type = "text";
      input.maxLength = 60;
      input.value = phrase;
      input.ariaLabel = `第 ${index + 1} 条文案`;
      input.addEventListener("change", () => {
        const next = input.value.trim();
        if (next) {
          state.vibePhrases[index] = next;
          saveVibePhrases();
        } else {
          input.value = state.vibePhrases[index] || "";
        }
      });

      const upBtn = document.createElement("button");
      upBtn.type = "button";
      upBtn.className = "phrase-row-btn";
      upBtn.textContent = "↑";
      upBtn.disabled = index === 0;
      upBtn.title = "上移";
      upBtn.addEventListener("click", () => {
        if (index <= 0) return;
        const tmp = state.vibePhrases[index - 1];
        state.vibePhrases[index - 1] = state.vibePhrases[index];
        state.vibePhrases[index] = tmp;
        saveVibePhrases();
        renderPhrasesEditor();
      });

      const delBtn = document.createElement("button");
      delBtn.type = "button";
      delBtn.className = "phrase-row-btn is-delete";
      delBtn.textContent = "✕";
      delBtn.title = "删除";
      delBtn.addEventListener("click", () => {
        state.vibePhrases.splice(index, 1);
        saveVibePhrases();
        renderPhrasesEditor();
      });

      row.append(input, upBtn, delBtn);
      elements.phrasesEditorList.append(row);
    });
  }

  function openPhrasesSheet() {
    if (!elements.phrasesSheet || elements.phrasesSheet.open) return;
    elements.phrasesSheet.classList.remove("is-closing");
    if (elements.newPhraseInput) elements.newPhraseInput.value = "";
    renderPhrasesEditor();
    elements.phrasesSheet.showModal();
  }

  function closePhrasesSheet() {
    closeDialogAnimated(elements.phrasesSheet);
  }

  // ===== 导航滑动微光胶囊 & 视图切换 =====
  function updateNavIndicator(animated = true) {
    const ind = elements.navIndicator;
    const active = elements.sectionTabs?.querySelector('[role="tab"].is-active');
    if (!ind || !active || elements.bottomNavDock?.hidden) return;
    const w = active.offsetWidth;
    const h = active.offsetHeight;
    if (w <= 0 || h <= 0) return;
    if (!animated) ind.classList.remove("is-animated");
    ind.style.opacity = "1";
    ind.style.width = `${w}px`;
    ind.style.height = `${h}px`;
    ind.style.transform = `translate3d(${active.offsetLeft}px, ${active.offsetTop}px, 0)`;
    if (!animated) {
      requestAnimationFrame(() => ind.classList.add("is-animated"));
    }
  }

  function triggerViewEntrance(container) {
    if (!container) return;
    container.classList.remove("is-entering");
    void container.offsetWidth;
    container.classList.add("is-entering");
  }

  function setPointerSubMode(subMode, persist = true) {
    const next = subMode === "vibe" ? "vibe" : "normal";
    state.pointerSubMode = next;
    prefs.pointerSubMode = next;
    if (persist) {
      storageSet(STORAGE.pointerSubMode, next);
      schedulePrefsSync();
    }
    if (next === "vibe") closeKeyboard();
    if (elements.pointerNormalPane) elements.pointerNormalPane.hidden = next !== "normal";
    if (elements.vibeSection) elements.vibeSection.hidden = next !== "vibe";
    if (elements.pointerModeToggle) {
      const isVibe = next === "vibe";
      elements.pointerModeToggle.setAttribute("aria-pressed", String(isVibe));
      elements.pointerModeToggle.setAttribute("aria-label", isVibe ? "切换回常规触控板" : "切换到 Vibe Coding");
      elements.pointerModeToggle.title = isVibe ? "当前：Vibe Coding（点击切回常规）" : "切换到 Vibe Coding";
    }
    if (state.mode === "pointer") {
      triggerViewEntrance(next === "vibe" ? elements.vibeSection : elements.pointerNormalPane);
      requestAnimationFrame(resizeActivePad);
      if (next === "vibe" && state.connected) requestInstalledApps();
    }
  }

  function setMode(rawMode, persist = true) {
    const mode = normalizeSavedMode(rawMode);
    if (mode === state.mode) return;
    closeKeyboard();
    stopScreen(true);
    releaseAll();
    state.mode = mode;
    prefs.lastMode = mode;
    if (persist) {
      storageSet(STORAGE.lastMode, mode);
      schedulePrefsSync();
    }
    elements.appShell.classList.toggle("is-pointer-mode", mode === "pointer");
    elements.pointerView.hidden = mode !== "pointer";
    elements.controlCenterView.hidden = mode !== "control";
    elements.screenView.hidden = mode !== "screen";
    for (const tab of elements.sectionTabs.querySelectorAll('[role="tab"]')) {
      const selected = tab.dataset.mode === mode;
      tab.classList.toggle("is-active", selected);
      tab.setAttribute("aria-selected", String(selected));
      tab.tabIndex = selected ? 0 : -1;
    }
    const activeView = mode === "pointer"
      ? (state.pointerSubMode === "vibe" ? elements.vibeSection : elements.pointerNormalPane)
      : mode === "control" ? elements.controlCenterView
      : elements.screenView;
    triggerViewEntrance(activeView);
    requestAnimationFrame(() => {
      updateNavIndicator(true);
      resizeActivePad();
      if (mode === "control") renderLevelSliders();
    });
    if (mode === "control" && state.connected) {
      requestAppsRefresh();
      requestSystemState();
    }
    if (mode === "pointer" && state.pointerSubMode === "vibe" && state.connected) {
      requestInstalledApps();
    }
    if (mode === "screen" && state.connected) startScreen();
    updateKeyboardDraft();
  }

  // ===== 应用列表与 Vibe AI 快切 =====
  function appIcon(app) {
    if (app.icon) {
      const image = document.createElement("img");
      image.src = `data:image/png;base64,${app.icon}`;
      image.alt = "";
      image.draggable = false;
      return image;
    }
    const fallback = document.createElement("span");
    fallback.className = "app-fallback";
    fallback.textContent = (app.name || "?").trim().charAt(0).toUpperCase();
    return fallback;
  }

  function appButton(app, compact, action = () => activateApp(app)) {
    const button = document.createElement("button");
    button.type = "button";
    button.dataset.appId = app.id;
    button.title = app.name;
    if (compact) {
      button.className = `recent-app${app.active ? " is-active" : ""}`;
      button.append(appIcon(app));
      const label = document.createElement("span");
      label.textContent = app.name;
      button.append(label);
    } else {
      button.className = `all-app-item${app.active ? " is-active" : ""}`;
      button.append(appIcon(app));
      const copy = document.createElement("span");
      copy.className = "all-app-copy";
      const name = document.createElement("strong");
      name.textContent = app.name;
      copy.append(name);
      if (app.active) {
        const status = document.createElement("small");
        status.textContent = "当前应用";
        copy.append(status);
      }
      button.append(copy);
      if (app.active) {
        const mark = document.createElement("span");
        mark.className = "active-mark";
        button.append(mark);
      }
    }
    button.addEventListener("click", action);
    return button;
  }

  function renderTopApps() {
    elements.topApps.replaceChildren();
    state.apps.slice(0, 12).forEach((app) => elements.topApps.append(appButton(app, true)));
  }

  function vibeCandidates() {
    const apps = state.installedApps.length ? state.installedApps : state.apps;
    const matcher = /antigravity|claude|cursor|code|windsurf|terminal|iterm|warp|灵枢|chatgpt|gemini|codex/i;
    const preferred = apps.filter((app) => matcher.test(app.name));
    const list = preferred.length ? preferred : apps;
    if (state.vibeTarget && !list.some((a) => a.id === state.vibeTarget.id)) {
      return [state.vibeTarget, ...list].slice(0, 10);
    }
    return list.slice(0, 10);
  }

  function renderVibeApps() {
    elements.vibeApps.replaceChildren();
    const apps = vibeCandidates();
    if (!apps.length) {
      const empty = document.createElement("span");
      empty.className = "vibe-target-status";
      empty.textContent = "正在读取 Mac 应用…";
      elements.vibeApps.append(empty);
      return;
    }
    apps.forEach((app) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = `vibe-app-chip${state.vibeTarget?.id === app.id ? " is-target" : ""}`;
      btn.append(appIcon(app));
      const label = document.createElement("span");
      label.className = "chip-name";
      label.textContent = app.name;
      btn.append(label);
      bindControlPress(btn, () => selectVibeApp(app));
      elements.vibeApps.append(btn);
    });
  }

  function selectVibeApp(app) {
    state.vibeTarget = app;
    renderVibeApps();
    if (state.pickingVibeApp) {
      state.pickingVibeApp = false;
      closeAppsSheet();
    }
    if (!state.connected) return;
    state.vibeFocusRequest = Date.now();
    elements.vibeTargetStatus.textContent = `${app.name} · 正在切换到前台`;
    sendJSON({ t: "focusInput", id: state.vibeFocusRequest, appId: app.id });
    haptic(8);
  }

  function renderApps() {
    renderTopApps();
    renderVibeApps();
    elements.recentApps.replaceChildren();
    const limit = state.appsExpanded ? 24 : DEFAULT_VISIBLE_RUNNING_APPS;
    const recent = state.apps.slice(0, limit);
    if (elements.toggleMoreAppsButton) {
      const hasMore = state.apps.length > DEFAULT_VISIBLE_RUNNING_APPS;
      elements.toggleMoreAppsButton.hidden = !hasMore;
      elements.toggleMoreAppsButton.textContent = state.appsExpanded ? "收起" : `更多 (${state.apps.length})`;
    }
    if (recent.length === 0) {
      for (let i = 0; i < 4; i += 1) {
        const placeholder = document.createElement("div");
        placeholder.className = "app-placeholder";
        elements.recentApps.append(placeholder);
      }
    } else {
      recent.forEach((app) => elements.recentApps.append(appButton(app, true)));
    }
    renderAllApps();
  }

  function renderAllApps() {
    const query = elements.appSearch.value.trim().toLocaleLowerCase();
    const source = state.installedApps.length ? state.installedApps : state.apps;
    const apps = source.filter((app) => !query || app.name.toLocaleLowerCase().includes(query));
    elements.allApps.replaceChildren();
    if (apps.length === 0) {
      const empty = document.createElement("div");
      empty.className = "empty-apps";
      empty.textContent = source.length === 0 ? "没有可用的应用" : "没有匹配的应用";
      elements.allApps.append(empty);
      return;
    }
    apps.forEach((app) => elements.allApps.append(appButton(app, false)));
  }

  function activateApp(app) {
    if (!state.connected) return;
    if (state.pickingVibeApp) {
      selectVibeApp(app);
      return;
    }
    sendJSON({ t: "appAction", appId: app.id, id: Date.now() });
    closeAppsSheet();
    showToast(`正在切换到 ${app.name}`, 1200);
    haptic(9);
  }

  function closeDialogAnimated(dialog, onClosed) {
    if (!dialog || !dialog.open) return;
    if (dialog.classList.contains("is-closing")) return;
    dialog.classList.add("is-closing");
    const finish = () => {
      dialog.classList.remove("is-closing");
      if (dialog.open) dialog.close();
      onClosed?.();
    };
    window.setTimeout(finish, 185);
  }

  function openAppsSheet() {
    if (!state.connected || elements.appsSheet.open) return;
    elements.appsSheet.classList.remove("is-closing");
    requestAppsRefresh();
    requestInstalledApps();
    elements.appSearch.value = "";
    renderAllApps();
    elements.appsSheet.showModal();
  }

  function closeAppsSheet() {
    state.pickingVibeApp = false;
    closeDialogAnimated(elements.appsSheet);
  }

  function openSettingsSheet() {
    if (!elements.settingsSheet.open) {
      elements.settingsSheet.classList.remove("is-closing");
      elements.settingsSheet.showModal();
    }
  }

  function closeSettingsSheet() {
    closeDialogAnimated(elements.settingsSheet);
  }

  // ===== 手机端顶部微型灵动岛：AI 联动通知 =====
  function dismissAINotice(notifyMac = false) {
    window.clearTimeout(state.aiNoticeTimer);
    state.aiNoticeTimer = 0;
    const current = state.activeAINotice;
    state.activeAINotice = null;
    if (elements.aiNoticeIsland) elements.aiNoticeIsland.hidden = true;
    if (notifyMac && current && state.connected) {
      sendJSON({ t: "aiNoticeAction", action: "dismiss", noticeId: current.id });
    }
  }

  function showAINotice(message) {
    if (!elements.aiNoticeIsland || !message) return;
    if (message.kind === "running") return;
    window.clearTimeout(state.aiNoticeTimer);
    state.activeAINotice = message;
    const rawKind = message.kind || "info";
    const kind = rawKind === "confirm" ? "confirm" : (rawKind === "question" ? "question" : (rawKind === "done" ? "done" : "info"));
    elements.aiNoticeIsland.dataset.kind = kind;
    if (elements.aiNoticeTag) {
      if (kind === "confirm") {
        elements.aiNoticeTag.textContent = "授权";
        elements.aiNoticeTag.hidden = false;
      } else if (kind === "question") {
        elements.aiNoticeTag.textContent = "询问";
        elements.aiNoticeTag.hidden = false;
      } else {
        elements.aiNoticeTag.hidden = true;
      }
    }
    elements.aiNoticeTitle.textContent = message.title || (kind === "confirm" ? "AI 请求授权" : (kind === "question" ? "AI 向你提问" : "AI 任务已完成"));
    elements.aiNoticeBody.textContent = message.body || "";
    elements.aiNoticeBody.hidden = !message.body;
    if (message.appName) {
      elements.aiNoticeApp.textContent = message.appName;
      elements.aiNoticeApp.hidden = false;
    } else {
      elements.aiNoticeApp.hidden = true;
    }
    elements.aiNoticeConfirmBtn.hidden = kind !== "confirm";
    elements.aiNoticeFocusBtn.textContent = kind === "question" ? "回复" : "查看";
    elements.aiNoticeFocusBtn.hidden = kind === "confirm" || (!message.appName && kind !== "question");
    elements.aiNoticeIsland.hidden = false;
    haptic(kind === "confirm" ? [14, 48, 14] : (kind === "question" ? [10, 36, 10] : 10));
    const ttl = (kind === "confirm" || kind === "question") ? 22000 : 5500;
    state.aiNoticeTimer = window.setTimeout(() => dismissAINotice(false), ttl);
  }

  // ===== 电脑画面低延迟二进制推流 + 真实宽高比自适应 =====
  function syncScreenViewportAspect() {
    const img = elements.screenImage;
    const vp = elements.screenViewport;
    if (!img || !vp) return;
    if (img.naturalWidth > 0 && img.naturalHeight > 0) {
      const ratio = clamp(img.naturalWidth / img.naturalHeight, 0.75, 2.8);
      vp.style.setProperty("--screen-aspect", ratio.toFixed(4));
      vp.classList.remove("is-idle");
      vp.classList.add("is-streaming");
      requestAnimationFrame(() => padMatrixMap.get(elements.screenTouchpad)?.resize());
    }
  }

  function handleBinaryMessage(buffer) {
    if (!state.screenActive || buffer.byteLength < 2) return;
    const bytes = new Uint8Array(buffer);
    if (bytes[0] !== 0x10) return;
    window.clearTimeout(state.screenWatchdog);
    state.screenWatchdog = 0;

    const blob = new Blob([bytes.subarray(1)], { type: "image/jpeg" });
    const nextUrl = URL.createObjectURL(blob);
    const prevUrl = state.screenBlobURL;
    state.screenBlobURL = nextUrl;

    elements.screenImage.onload = () => {
      if (prevUrl) URL.revokeObjectURL(prevUrl);
      syncScreenViewportAspect();
      if (state.screenActive && state.connected) {
        sendJSON({ t: "screenAck" });
      }
    };
    elements.screenImage.src = nextUrl;
    elements.screenImage.hidden = false;
    elements.screenStatus.hidden = true;

    state.screenWatchdog = window.setTimeout(() => {
      if (state.screenActive && state.connected) {
        sendJSON({ t: "screen", zoomed: state.screenZoomed });
      }
    }, 2200);
  }

  function startScreen() {
    if (state.screenActive || !state.connected) return;
    state.screenActive = true;
    elements.screenLiveDot.classList.add("is-live");
    elements.screenToggleButton.textContent = "暂停";
    elements.screenToggleButton.setAttribute("aria-label", "停止查看画面");
    elements.screenStatus.hidden = false;
    elements.screenStatus.textContent = "正在建立低延迟画面流…";
    requestScreenFrame();
  }

  function stopScreen(notifyMac = true) {
    const wasActive = state.screenActive;
    window.clearTimeout(state.screenNextTimer);
    window.clearTimeout(state.screenWatchdog);
    state.screenNextTimer = 0;
    state.screenWatchdog = 0;
    state.screenActive = false;
    elements.screenLiveDot?.classList.remove("is-live");
    if (elements.screenToggleButton) {
      elements.screenToggleButton.textContent = "开始";
      elements.screenToggleButton.setAttribute("aria-label", "开始查看画面");
    }
    if (elements.screenViewport && elements.screenImage?.hidden) {
      elements.screenViewport.classList.add("is-idle");
      elements.screenViewport.classList.remove("is-streaming");
    }
    if (wasActive && notifyMac && state.connected) {
      sendJSON({ t: "screenStop" });
    }
  }

  function requestScreenFrame() {
    if (!state.screenActive || !state.connected || document.visibilityState === "hidden") return;
    window.clearTimeout(state.screenWatchdog);
    sendJSON({ t: "screen", zoomed: state.screenZoomed });
    state.screenWatchdog = window.setTimeout(() => {
      if (state.screenActive && state.connected) requestScreenFrame();
    }, 2500);
  }

  function receiveScreen(message) {
    if (!state.screenActive) return;
    window.clearTimeout(state.screenWatchdog);
    state.screenWatchdog = 0;
    if (message.image) {
      elements.screenImage.onload = syncScreenViewportAspect;
      elements.screenImage.src = `data:image/jpeg;base64,${message.image}`;
      elements.screenImage.hidden = false;
      elements.screenStatus.hidden = true;
    } else if (message.message && message.message !== "正在更新画面") {
      elements.screenStatus.hidden = false;
      elements.screenStatus.textContent = message.message;
    }
  }

  // ===== 横屏锁定与左右手模式 =====
  function resetLandscapeLock() {
    window.screen.orientation?.unlock?.();
    state.orientationLockActive = false;
    state.orientationEnteredFullscreen = false;
    elements.orientationButton.setAttribute("aria-pressed", "false");
    elements.orientationStatus.textContent = "跟随设备方向";
    elements.appShell.classList.remove("is-landscape-locked");
  }

  async function toggleLandscapeLock() {
    const orientation = window.screen.orientation;
    if (typeof orientation?.lock !== "function") {
      showToast("直接旋转手机或平板即可自动切换横屏布局。", 2800);
      return;
    }
    if (state.orientationLockActive) {
      orientation.unlock();
      state.orientationLockActive = false;
      elements.orientationButton.setAttribute("aria-pressed", "false");
      elements.orientationStatus.textContent = "跟随设备方向";
      elements.appShell.classList.remove("is-landscape-locked");
      if (state.orientationEnteredFullscreen && document.fullscreenElement) {
        await document.exitFullscreen().catch(() => {});
      }
      state.orientationEnteredFullscreen = false;
      return;
    }
    try {
      if (!document.fullscreenElement && elements.appShell.requestFullscreen) {
        await elements.appShell.requestFullscreen();
        state.orientationEnteredFullscreen = true;
      }
      await orientation.lock("landscape");
      state.orientationLockActive = true;
      elements.orientationButton.setAttribute("aria-pressed", "true");
      elements.orientationStatus.textContent = "横屏已锁定";
      elements.appShell.classList.add("is-landscape-locked");
      showToast("已切换到横屏操作。", 1400);
    } catch {
      resetLandscapeLock();
      showToast("直接旋转手机或平板即可自动切换横屏布局。", 2800);
    }
  }

  function applyLeftHanded() {
    document.body.classList.toggle("is-left-handed", prefs.leftHanded);
  }

  function bindControlPress(button, action) {
    if (!button) return;
    let press = null;
    let lastPointerActivation = -Infinity;
    button.addEventListener("pointerdown", (event) => {
      if (event.button !== 0 || button.disabled) return;
      if (document.activeElement === elements.keyboardInput || document.activeElement === elements.vibeInput) {
        event.preventDefault();
      }
      press = { id: event.pointerId, x: event.clientX, y: event.clientY };
      button.setPointerCapture?.(event.pointerId);
    });
    button.addEventListener("pointerup", (event) => {
      if (!press || press.id !== event.pointerId) return;
      const moved = Math.hypot(event.clientX - press.x, event.clientY - press.y);
      press = null;
      if (button.disabled || moved > 12) return;
      event.preventDefault();
      lastPointerActivation = performance.now();
      action();
    });
    for (const type of ["pointercancel", "lostpointercapture"]) {
      button.addEventListener(type, () => { press = null; });
    }
    button.addEventListener("click", (event) => {
      if (button.disabled || (event.detail !== 0 && performance.now() - lastPointerActivation < 700)) return;
      action();
    });
  }

  function bindSheetBackdropClose(dialog, closeFn) {
    dialog.addEventListener("click", (event) => {
      if (event.target !== dialog || event.detail === 0) return;
      const bounds = dialog.getBoundingClientRect();
      if (event.clientX < bounds.left || event.clientX > bounds.right ||
          event.clientY < bounds.top || event.clientY > bounds.bottom) closeFn();
    });
  }

  async function requestWakeLock() {
    if (!("wakeLock" in navigator) || document.visibilityState !== "visible") return;
    try {
      state.wakeLock = await navigator.wakeLock.request("screen");
      state.wakeLock.addEventListener("release", () => { state.wakeLock = null; });
    } catch { state.wakeLock = null; }
  }

  function releaseWakeLock() {
    if (!state.wakeLock) return;
    state.wakeLock.release().catch(() => {});
    state.wakeLock = null;
  }

  function suspendForBackground() {
    window.clearTimeout(state.backgroundSuspendTimer);
    // 1.2 秒宽限期：短时间下拉通知栏/扫一眼其他应用不断连；真正切走超过 1.2 秒再安全挂起
    state.backgroundSuspendTimer = window.setTimeout(() => {
      state.backgroundSuspendTimer = 0;
      if (document.visibilityState !== "hidden") return;
      state.pageSuspended = true;
      stopScreen(true);
      releaseAll(true);
      closeSocket(false);
      releaseWakeLock();
      setConnectionState("offline", "已暂停，返回后自动重连");
    }, 1200);
  }

  function ensureLiveConnection() {
    window.clearTimeout(state.backgroundSuspendTimer);
    state.backgroundSuspendTimer = 0;
    state.pageSuspended = false;
    state.suppressReconnect = false;

    if (!state.token && !state.pairCode) return;

    // 情况 1：socket 已断开或尚未完成认证 -> 立即重置退避秒连
    if (!state.socket || state.socket.readyState !== WebSocket.OPEN || !state.authenticated) {
      state.reconnectAttempt = 0;
      connect();
      return;
    }

    // 情况 2：移动浏览器从后台冻结恢复后，WebSocket 常处于「表面 OPEN 实际半开假死」状态：
    // 立即发一次探活 ping，1.5 秒内未收到 pong 则立刻强杀重建连接！
    if (state.livenessProbeTimer) return;
    sendJSON({ t: "ping", id: Date.now() });
    state.livenessProbeTimer = window.setTimeout(() => {
      state.livenessProbeTimer = 0;
      if (state.pageSuspended) return;
      state.reconnectAttempt = 0;
      connect();
    }, 1500);
  }

  function resumeFromBackground() {
    ensureLiveConnection();
  }

  function bindEvents() {
    createTouchpadController(elements.touchpad, { primary: true });
    createTouchpadController(elements.vibeTouchpad, { compact: true });
    createTouchpadController(elements.screenTouchpad, { compact: true });
    bindVerticalSliders();

    try {
      elements.keyboardInput.value = prefs.liveSyncTyping ? "" : (sessionStorage.getItem(DRAFT_STORAGE_KEY) || "");
    } catch { /* ignore */ }
    resizeKeyboardInput();
    bindControlPress(elements.keyboardButton, () => {
      if (elements.keyboardTools.hidden) openKeyboard();
      else closeKeyboard(true);
    });
    bindControlPress(elements.closeKeyboardButton, () => closeKeyboard(true));
    bindControlPress(elements.sendTextButton, sendKeyboardText);
    bindControlPress(elements.switchToKeyboardButton, () => {
      releaseMacVoiceHold();
      state.activeInputPanel = "keyboard";
      renderInputPanelMode();
      requestAnimationFrame(() => {
        resizeKeyboardInput();
        elements.keyboardInput.focus({ preventScroll: true });
      });
    });
    bindVoiceTriggerButton(elements.voiceButton, {
      targetInput: elements.keyboardInput,
      useVibeTarget: false,
      switchToVoicePanelOnTap: true,
      allowTapToggleFallback: true
    });
    bindVoiceTriggerButton(elements.voicePrimaryButton, {
      targetInput: elements.keyboardInput,
      useVibeTarget: false,
      allowTapToggleFallback: true
    });

    elements.keyboardInput.addEventListener("compositionstart", () => {
      state.keyboardComposing = true;
      updateKeyboardDraft();
    });
    elements.keyboardInput.addEventListener("compositionend", () => {
      state.keyboardComposing = false;
      state.keyboardRevision += 1;
      resizeKeyboardInput();
      if (prefs.liveSyncTyping) syncKeyboardToMac();
      updateKeyboardDraft();
    });
    elements.keyboardInput.addEventListener("beforeinput", (event) => {
      if (!prefs.liveSyncTyping || state.keyboardComposing) return;
      if (event.inputType === "deleteContentBackward" && elements.keyboardInput.value === "") {
        event.preventDefault();
        sendKeyboardKey("backspace");
      }
    });
    elements.keyboardInput.addEventListener("input", () => {
      state.keyboardRevision += 1;
      resizeKeyboardInput();
      if (prefs.liveSyncTyping && !state.keyboardComposing) {
        syncKeyboardToMac();
      }
      updateKeyboardDraft();
    });
    elements.keyboardInput.addEventListener("keydown", (event) => {
      if (event.isComposing || event.keyCode === 229 || state.keyboardComposing) return;
      if (prefs.liveSyncTyping && event.key === "Backspace" && elements.keyboardInput.value === "") {
        event.preventDefault();
        sendKeyboardKey("backspace");
        return;
      }
      if (event.key === "Enter" && (prefs.liveSyncTyping ? !event.shiftKey : (event.metaKey || event.ctrlKey))) {
        event.preventDefault();
        sendKeyboardText();
      }
    });
    bindControlPress(elements.backspaceButton, () => sendKeyboardKey("backspace"));
    bindControlPress(elements.enterButton, () => sendKeyboardKey("enter"));

    // Vibe 常驻输入条
    elements.vibeInput.addEventListener("input", () => { resizeVibeInput(); updateVibeSendState(); });
    elements.vibeInput.addEventListener("focus", updateKeyboardViewport);
    elements.vibeInput.addEventListener("blur", () => window.setTimeout(updateKeyboardViewport, 60));
    elements.vibeInput.addEventListener("keydown", (event) => {
      if (event.isComposing || event.keyCode === 229) return;
      if (event.key === "Enter" && (event.metaKey || event.ctrlKey)) {
        event.preventDefault();
        sendVibeText();
      }
    });
    elements.vibeSubmitWithEnter.addEventListener("change", () => {
      prefs.vibeSubmitWithEnter = elements.vibeSubmitWithEnter.checked;
      storageSet(STORAGE.vibeSubmitWithEnter, String(prefs.vibeSubmitWithEnter));
      schedulePrefsSync();
    });
    bindVoiceTriggerButton(elements.vibeVoiceButton, {
      targetInput: elements.vibeInput,
      useVibeTarget: true,
      allowTapToggleFallback: true
    });
    bindControlPress(elements.vibeApproveButton, () => {
      if (!state.connected) {
        ensureLiveConnection();
        return;
      }
      sendJSON({ t: "aiApproveOrEnter", appId: state.vibeTarget?.id || undefined });
      haptic(10);
    });
    bindControlPress(elements.vibeStopButton, () => {
      sendKeyboardKey("escape");
      window.setTimeout(() => sendShortcut("ctrlC"), 45);
      haptic(10);
      showToast("已发送停止指令", 1000);
    });
    bindControlPress(elements.vibeSendButton, () => sendVibeText());
    bindControlPress(elements.editVibePhrasesButton, openPhrasesSheet);

    // 所有声明式按键与快捷键
    document.querySelectorAll("[data-key]").forEach((btn) => {
      bindControlPress(btn, () => sendKeyboardKey(btn.dataset.key));
    });
    document.querySelectorAll("[data-shortcut]").forEach((btn) => {
      bindControlPress(btn, () => sendShortcut(btn.dataset.shortcut));
    });

    // Vibe 迷你触控板动作按钮
    document.querySelectorAll("[data-pad-action]").forEach((btn) => {
      bindControlPress(btn, () => {
        const act = btn.dataset.padAction;
        if (act === "left") { if (state.dragLatched) releaseAll(); sendButton("left", "click"); haptic(8); }
        else if (act === "right") { sendButton("right", "click"); haptic(8); }
        else if (act === "drag") toggleDrag();
      });
    });

    // 画面工具条按钮
    document.querySelectorAll("[data-screen-action]").forEach((btn) => {
      bindControlPress(btn, () => {
        const act = btn.dataset.screenAction;
        if (act === "left") { if (state.dragLatched) releaseAll(); sendButton("left", "click"); haptic(8); }
        else if (act === "right") { sendButton("right", "click"); haptic(8); }
        else if (act === "drag") toggleDrag();
      });
    });
    bindControlPress(elements.screenZoomButton, () => {
      state.screenZoomed = !state.screenZoomed;
      elements.screenViewport.classList.toggle("is-zoomed", state.screenZoomed);
      elements.screenZoomButton.setAttribute("aria-pressed", String(state.screenZoomed));
      elements.screenZoomButton.textContent = state.screenZoomed ? "适配窗口" : "1:1 放大";
      if (state.screenActive && state.connected) {
        sendJSON({ t: "screen", zoomed: state.screenZoomed });
      }
      requestAnimationFrame(() => padMatrixMap.get(elements.screenTouchpad)?.resize());
    });

    // 手机端 AI 通知联动
    elements.aiNoticeCopy?.addEventListener("click", () => {
      const current = state.activeAINotice;
      if (current && state.connected) {
        sendJSON({ t: "aiNoticeAction", action: "focus", noticeId: current.id, appId: current.appName || undefined });
      }
      dismissAINotice(false);
      haptic(8);
    });
    bindControlPress(elements.aiNoticeConfirmBtn, () => {
      const current = state.activeAINotice;
      if (current && state.connected) {
        sendJSON({ t: "aiNoticeAction", action: "confirm", noticeId: current.id, appId: current.appName || undefined });
        showToast("正在通知 Mac 点击同意…", 1600);
      } else {
        ensureLiveConnection();
        showToast("正在重连 Mac，请稍后再试", 1500);
      }
      dismissAINotice(false);
      haptic(10);
    });
    bindControlPress(elements.aiNoticeFocusBtn, () => {
      const current = state.activeAINotice;
      if (current && state.connected) {
        sendJSON({ t: "aiNoticeAction", action: "focus", noticeId: current.id, appId: current.appName || undefined });
      }
      dismissAINotice(false);
      haptic(8);
    });
    bindControlPress(elements.aiNoticeDismissBtn, () => dismissAINotice(true));
    bindControlPress(elements.screenToggleButton, () => {
      if (state.screenActive) stopScreen(true);
      else startScreen();
    });
    bindControlPress(elements.screenKeyboardButton, () => openKeyboard());

    // 主触控板按键
    bindControlPress(elements.dragButton, toggleDrag);
    bindControlPress(elements.leftClickButton, () => {
      if (state.dragLatched) releaseAll();
      sendButton("left", "click");
      haptic(8);
    });
    bindControlPress(elements.rightClickButton, () => {
      sendButton("right", "click");
      haptic(8);
    });

    // 3-Tab 导航 + 顶部「常规 / Vibe」模式切换
    bindControlPress(elements.pointerModeButton, () => setMode("pointer"));
    bindControlPress(elements.controlModeButton, () => setMode("control"));
    bindControlPress(elements.screenModeButton, () => setMode("screen"));
    bindControlPress(elements.pointerModeToggle, () => {
      const next = state.pointerSubMode === "vibe" ? "normal" : "vibe";
      setPointerSubMode(next);
      haptic(8);
    });
    bindControlPress(elements.chooseVibeAppButton, () => {
      state.pickingVibeApp = true;
      openAppsSheet();
    });

    // 配对表单与弹窗
    elements.pairForm.addEventListener("submit", (event) => {
      event.preventDefault();
      const code = elements.pairCode.value.trim().toUpperCase();
      if (!/^[A-Z2-9]{6}$/.test(code)) {
        elements.pairMessage.textContent = "请输入 Mac 上显示的 6 位配对码。";
        elements.pairCode.setAttribute("aria-invalid", "true");
        elements.pairCode.focus();
        return;
      }
      state.token = "";
      storageRemove(STORAGE.token);
      state.pairCode = code;
      elements.pairMessage.textContent = "";
      connect();
    });
    elements.pairCode.addEventListener("input", () => {
      elements.pairCode.value = elements.pairCode.value.toUpperCase().replace(/[^A-Z2-9]/g, "").slice(0, 6);
      elements.pairCode.removeAttribute("aria-invalid");
    });
    elements.reconnectButton.addEventListener("click", () => {
      state.reconnectAttempt = 0;
      state.suppressReconnect = false;
      connect();
    });
    elements.dockSettingsButton?.addEventListener("click", openSettingsSheet);
    elements.railSettingsButton?.addEventListener("click", openSettingsSheet);
    elements.closeSettingsButton.addEventListener("click", closeSettingsSheet);
    bindSheetBackdropClose(elements.settingsSheet, closeSettingsSheet);
    elements.toggleMoreAppsButton?.addEventListener("click", () => {
      state.appsExpanded = !state.appsExpanded;
      renderApps();
    });
    elements.showAllAppsButton?.addEventListener("click", openAppsSheet);
    elements.closeAppsButton.addEventListener("click", closeAppsSheet);
    bindSheetBackdropClose(elements.appsSheet, closeAppsSheet);
    elements.closePhrasesButton?.addEventListener("click", closePhrasesSheet);
    elements.donePhrasesButton?.addEventListener("click", closePhrasesSheet);
    if (elements.phrasesSheet) bindSheetBackdropClose(elements.phrasesSheet, closePhrasesSheet);
    elements.addPhraseForm?.addEventListener("submit", (event) => {
      event.preventDefault();
      const text = elements.newPhraseInput?.value.trim() || "";
      if (!text) return;
      if (state.vibePhrases.length >= 16) {
        showToast("最多支持 16 条常用文案", 1600);
        return;
      }
      state.vibePhrases.push(text);
      elements.newPhraseInput.value = "";
      saveVibePhrases();
      renderPhrasesEditor();
      haptic(8);
    });
    elements.resetPhrasesButton?.addEventListener("click", () => {
      state.vibePhrases = [...DEFAULT_VIBE_PHRASES];
      saveVibePhrases();
      renderPhrasesEditor();
      showToast("已恢复默认文案", 1400);
    });
    elements.appSearch.addEventListener("input", renderAllApps);
    elements.refreshAppsButton?.addEventListener("click", () => {
      requestAppsRefresh();
      showToast("正在刷新应用列表", 1100);
    });

    // 设置项
    elements.inputPrimaryModeSeg?.addEventListener("click", (event) => {
      const btn = event.target.closest("[data-input-primary]");
      if (!btn) return;
      prefs.inputPrimaryMode = btn.dataset.inputPrimary === "voice" ? "voice" : "keyboard";
      state.activeInputPanel = prefs.inputPrimaryMode;
      storageSet(STORAGE.inputPrimaryMode, prefs.inputPrimaryMode);
      applyPrefsToUI();
      schedulePrefsSync();
    });
    elements.voiceModeSeg?.addEventListener("click", (event) => {
      const btn = event.target.closest("[data-voice-mode]");
      if (!btn) return;
      stopVoiceInput();
      releaseMacVoiceHold();
      prefs.voiceMode = btn.dataset.voiceMode === "mac" ? "mac" : "phone";
      storageSet(STORAGE.voiceMode, prefs.voiceMode);
      applyPrefsToUI();
      schedulePrefsSync();
    });
    elements.macVoicePreset?.addEventListener("change", () => {
      releaseMacVoiceHold();
      prefs.macVoicePreset = elements.macVoicePreset.value || "fnSpace";
      storageSet(STORAGE.macVoicePreset, prefs.macVoicePreset);
      applyPrefsToUI();
      schedulePrefsSync();
    });
    elements.liveSyncTypingToggle?.addEventListener("change", () => {
      prefs.liveSyncTyping = elements.liveSyncTypingToggle.checked;
      storageSet(STORAGE.liveSyncTyping, String(prefs.liveSyncTyping));
      elements.keyboardInput.value = "";
      state.keyboardSyncedText = "";
      updateKeyboardDraft();
      schedulePrefsSync();
    });
    elements.showVibePhrasesToggle?.addEventListener("change", () => {
      prefs.showVibePhrases = elements.showVibePhrasesToggle.checked;
      storageSet(STORAGE.showVibePhrases, String(prefs.showVibePhrases));
      if (elements.vibePhrasesWrap) elements.vibePhrasesWrap.hidden = !prefs.showVibePhrases;
      schedulePrefsSync();
    });

    elements.orientationButton.addEventListener("click", toggleLandscapeLock);
    document.addEventListener("fullscreenchange", () => {
      if (!document.fullscreenElement && state.orientationLockActive) resetLandscapeLock();
    });
    elements.pointerSpeed.addEventListener("input", () => {
      prefs.pointerSpeed = Number(elements.pointerSpeed.value) || 1.3;
      elements.pointerSpeedValue.textContent = `${prefs.pointerSpeed.toFixed(1)}x`;
      storageSet(STORAGE.pointerSpeed, String(prefs.pointerSpeed));
      schedulePrefsSync();
    });
    elements.scrollSpeed.addEventListener("input", () => {
      prefs.scrollSpeed = Number(elements.scrollSpeed.value) || 1.2;
      elements.scrollSpeedValue.textContent = `${prefs.scrollSpeed.toFixed(1)}x`;
      storageSet(STORAGE.scrollSpeed, String(prefs.scrollSpeed));
      schedulePrefsSync();
    });
    elements.pointerAccelToggle.addEventListener("change", () => {
      prefs.pointerAccel = elements.pointerAccelToggle.checked;
      storageSet(STORAGE.pointerAccel, String(prefs.pointerAccel));
      schedulePrefsSync();
    });
    elements.naturalScrollToggle.addEventListener("change", () => {
      prefs.naturalScroll = elements.naturalScrollToggle.checked;
      storageSet(STORAGE.naturalScroll, String(prefs.naturalScroll));
      schedulePrefsSync();
    });
    elements.hapticToggle.addEventListener("change", () => {
      prefs.hapticEnabled = elements.hapticToggle.checked;
      storageSet(STORAGE.hapticEnabled, String(prefs.hapticEnabled));
      schedulePrefsSync();
    });
    elements.leftHandedToggle.addEventListener("change", () => {
      prefs.leftHanded = elements.leftHandedToggle.checked;
      storageSet(STORAGE.leftHanded, String(prefs.leftHanded));
      applyLeftHanded();
      schedulePrefsSync();
    });
    elements.resetPairingButton.addEventListener("click", () => {
      closeSettingsSheet();
      state.token = "";
      state.pairCode = "";
      storageRemove(STORAGE.token);
      state.suppressReconnect = true;
      closeSocket(false);
      setConnectionState("offline", "已清除配对");
      showPairPanel("请输入新的 6 位配对码或重新扫码。");
    });

    window.visualViewport?.addEventListener("resize", updateKeyboardViewport);
    window.addEventListener("resize", () => {
      if (document.activeElement !== elements.vibeInput && document.activeElement !== elements.keyboardInput) {
        state.baselineViewportHeight = window.innerHeight;
      }
      updateKeyboardViewport();
      updateNavIndicator(false);
      renderLevelSliders();
      resizeActivePad();
    });
    window.addEventListener("online", () => ensureLiveConnection());
    window.addEventListener("offline", () => setConnectionState("offline", "手机网络已断开"));
    window.addEventListener("pageshow", () => ensureLiveConnection());
    window.addEventListener("focus", () => {
      if (document.visibilityState === "visible") ensureLiveConnection();
    });
    window.addEventListener("pagehide", () => { releaseMacVoiceHold(); stopScreen(true); releaseAll(true); closeSocket(false); });
    document.addEventListener("visibilitychange", () => {
      if (document.visibilityState === "hidden") {
        releaseMacVoiceHold();
        suspendForBackground();
      } else {
        resumeFromBackground();
      }
    });
    // 任意点击/触摸时若连接已断开（且页面可见），自动立刻触发重连，避免用户操作无响应
    document.addEventListener("pointerdown", () => {
      if (!state.connected && !state.pageSuspended && !state.connectTimer && (state.token || state.pairCode)) {
        ensureLiveConnection();
      }
    }, { passive: true });
    window.addEventListener("keydown", (event) => {
      if (event.key === "Escape" && !event.isComposing && !state.keyboardComposing && !elements.keyboardTools.hidden) {
        closeKeyboard(true);
      }
    });
  }

  function serializePrefs() {
    return {
      pointerSpeed: prefs.pointerSpeed,
      scrollSpeed: prefs.scrollSpeed,
      pointerAccel: prefs.pointerAccel,
      naturalScroll: prefs.naturalScroll,
      hapticEnabled: prefs.hapticEnabled,
      leftHanded: prefs.leftHanded,
      voiceMode: prefs.voiceMode,
      macVoicePreset: prefs.macVoicePreset,
      inputPrimaryMode: prefs.inputPrimaryMode,
      liveSyncTyping: prefs.liveSyncTyping,
      vibeSubmitWithEnter: prefs.vibeSubmitWithEnter,
      showVibePhrases: prefs.showVibePhrases,
      vibePhrases: state.vibePhrases,
      lastMode: prefs.lastMode,
      pointerSubMode: prefs.pointerSubMode
    };
  }

  function schedulePrefsSync(immediate = false) {
    state.prefsDirty = true;
    window.clearTimeout(state.prefsSyncTimer);
    const send = () => {
      state.prefsSyncTimer = 0;
      if (!state.connected) return;
      sendJSON({ t: "savePrefs", prefs: serializePrefs() });
    };
    if (immediate) send();
    else state.prefsSyncTimer = window.setTimeout(send, 160);
  }

  function persistAllPrefsLocally() {
    storageSet(STORAGE.pointerSpeed, String(prefs.pointerSpeed));
    storageSet(STORAGE.scrollSpeed, String(prefs.scrollSpeed));
    storageSet(STORAGE.pointerAccel, String(prefs.pointerAccel));
    storageSet(STORAGE.naturalScroll, String(prefs.naturalScroll));
    storageSet(STORAGE.hapticEnabled, String(prefs.hapticEnabled));
    storageSet(STORAGE.leftHanded, String(prefs.leftHanded));
    storageSet(STORAGE.voiceMode, prefs.voiceMode);
    storageSet(STORAGE.macVoicePreset, prefs.macVoicePreset);
    storageSet(STORAGE.inputPrimaryMode, prefs.inputPrimaryMode);
    storageSet(STORAGE.liveSyncTyping, String(prefs.liveSyncTyping));
    storageSet(STORAGE.vibeSubmitWithEnter, String(prefs.vibeSubmitWithEnter));
    storageSet(STORAGE.showVibePhrases, String(prefs.showVibePhrases));
    storageSet(STORAGE.vibePhrases, JSON.stringify(state.vibePhrases));
    storageSet(STORAGE.lastMode, prefs.lastMode);
    storageSet(STORAGE.pointerSubMode, prefs.pointerSubMode);
  }

  function applyPrefsToUI() {
    elements.pointerSpeed.value = String(prefs.pointerSpeed);
    elements.pointerSpeedValue.textContent = `${prefs.pointerSpeed.toFixed(1)}x`;
    elements.scrollSpeed.value = String(prefs.scrollSpeed);
    elements.scrollSpeedValue.textContent = `${prefs.scrollSpeed.toFixed(1)}x`;
    elements.pointerAccelToggle.checked = prefs.pointerAccel;
    elements.naturalScrollToggle.checked = prefs.naturalScroll;
    elements.hapticToggle.checked = prefs.hapticEnabled;
    elements.leftHandedToggle.checked = prefs.leftHanded;
    applyLeftHanded();

    elements.inputPrimaryModeSeg?.querySelectorAll("[data-input-primary]").forEach((btn) => {
      btn.setAttribute("aria-checked", String(btn.dataset.inputPrimary === prefs.inputPrimaryMode));
    });
    elements.voiceModeSeg?.querySelectorAll("[data-voice-mode]").forEach((btn) => {
      btn.setAttribute("aria-checked", String(btn.dataset.voiceMode === prefs.voiceMode));
    });
    if (elements.macVoicePresetRow) {
      elements.macVoicePresetRow.hidden = prefs.voiceMode !== "mac";
    }
    if (elements.macVoicePreset) {
      elements.macVoicePreset.value = prefs.macVoicePreset;
    }
    if (elements.liveSyncTypingToggle) {
      elements.liveSyncTypingToggle.checked = prefs.liveSyncTyping;
    }
    if (elements.vibeSubmitWithEnter) {
      elements.vibeSubmitWithEnter.checked = prefs.vibeSubmitWithEnter;
    }
    if (elements.showVibePhrasesToggle) {
      elements.showVibePhrasesToggle.checked = prefs.showVibePhrases;
    }
    if (elements.vibePhrasesWrap) {
      elements.vibePhrasesWrap.hidden = !prefs.showVibePhrases;
    }
    renderInputPanelMode();
  }

  function applyRemotePrefs(remote) {
    if (!remote || typeof remote !== "object" || state.prefsDirty) return;
    if (typeof remote.pointerSpeed === "number" && remote.pointerSpeed >= 0.6 && remote.pointerSpeed <= 8) {
      prefs.pointerSpeed = remote.pointerSpeed;
    }
    if (typeof remote.scrollSpeed === "number" && remote.scrollSpeed >= 0.5 && remote.scrollSpeed <= 4) {
      prefs.scrollSpeed = remote.scrollSpeed;
    }
    if (typeof remote.pointerAccel === "boolean") prefs.pointerAccel = remote.pointerAccel;
    if (typeof remote.naturalScroll === "boolean") prefs.naturalScroll = remote.naturalScroll;
    if (typeof remote.hapticEnabled === "boolean") prefs.hapticEnabled = remote.hapticEnabled;
    if (typeof remote.leftHanded === "boolean") prefs.leftHanded = remote.leftHanded;
    if (remote.voiceMode === "phone" || remote.voiceMode === "mac") prefs.voiceMode = remote.voiceMode;
    if (typeof remote.macVoicePreset === "string" && remote.macVoicePreset) prefs.macVoicePreset = remote.macVoicePreset;
    if (remote.inputPrimaryMode === "keyboard" || remote.inputPrimaryMode === "voice") {
      prefs.inputPrimaryMode = remote.inputPrimaryMode;
      state.activeInputPanel = prefs.inputPrimaryMode;
    }
    if (typeof remote.liveSyncTyping === "boolean") prefs.liveSyncTyping = remote.liveSyncTyping;
    if (typeof remote.vibeSubmitWithEnter === "boolean") prefs.vibeSubmitWithEnter = remote.vibeSubmitWithEnter;
    if (typeof remote.showVibePhrases === "boolean") prefs.showVibePhrases = remote.showVibePhrases;
    if (Array.isArray(remote.vibePhrases) && remote.vibePhrases.length > 0) {
      state.vibePhrases = remote.vibePhrases.map((s) => String(s).trim()).filter(Boolean).slice(0, 16);
      renderVibePhrases();
    }
    if (remote.pointerSubMode === "normal" || remote.pointerSubMode === "vibe") {
      prefs.pointerSubMode = remote.pointerSubMode;
      setPointerSubMode(remote.pointerSubMode, false);
    }
    if (typeof remote.lastMode === "string") {
      const normalized = normalizeSavedMode(remote.lastMode);
      prefs.lastMode = normalized;
      setMode(normalized, false);
    }
    persistAllPrefsLocally();
    applyPrefsToUI();
  }

  function restorePreferences() {
    const savedPointerSpeed = Number(storageGet(STORAGE.pointerSpeed));
    if (Number.isFinite(savedPointerSpeed) && savedPointerSpeed >= 0.6 && savedPointerSpeed <= 8) {
      prefs.pointerSpeed = savedPointerSpeed;
    }
    const savedScrollSpeed = Number(storageGet(STORAGE.scrollSpeed));
    if (Number.isFinite(savedScrollSpeed) && savedScrollSpeed >= 0.5 && savedScrollSpeed <= 4) {
      prefs.scrollSpeed = savedScrollSpeed;
    }
    const savedAccel = storageGet(STORAGE.pointerAccel);
    if (savedAccel !== null) prefs.pointerAccel = savedAccel !== "false";
    const savedNaturalScroll = storageGet(STORAGE.naturalScroll);
    if (savedNaturalScroll !== null) prefs.naturalScroll = savedNaturalScroll !== "false";
    const savedHaptic = storageGet(STORAGE.hapticEnabled);
    if (savedHaptic !== null) prefs.hapticEnabled = savedHaptic !== "false";
    prefs.leftHanded = storageGet(STORAGE.leftHanded) === "true";

    const savedVoiceMode = storageGet(STORAGE.voiceMode);
    if (savedVoiceMode === "phone" || savedVoiceMode === "mac") prefs.voiceMode = savedVoiceMode;
    const savedPreset = storageGet(STORAGE.macVoicePreset);
    if (savedPreset) prefs.macVoicePreset = savedPreset;
    const savedPrimary = storageGet(STORAGE.inputPrimaryMode);
    if (savedPrimary === "keyboard" || savedPrimary === "voice") prefs.inputPrimaryMode = savedPrimary;
    state.activeInputPanel = prefs.inputPrimaryMode;
    const savedLiveSync = storageGet(STORAGE.liveSyncTyping);
    if (savedLiveSync !== null) prefs.liveSyncTyping = savedLiveSync !== "false";
    const savedVibeEnter = storageGet(STORAGE.vibeSubmitWithEnter);
    if (savedVibeEnter !== null) prefs.vibeSubmitWithEnter = savedVibeEnter !== "false";
    prefs.showVibePhrases = storageGet(STORAGE.showVibePhrases) === "true";

    const savedSubMode = storageGet(STORAGE.pointerSubMode);
    if (savedSubMode === "normal" || savedSubMode === "vibe") prefs.pointerSubMode = savedSubMode;
    const savedMode = storageGet(STORAGE.lastMode);
    if (savedMode) prefs.lastMode = normalizeSavedMode(savedMode);

    loadVibePhrases();
    renderVibePhrases();
    applyPrefsToUI();
  }

  function registerServiceWorker() {
    if (!("serviceWorker" in navigator) || window.location.protocol !== "https:") return;
    navigator.serviceWorker.register("/sw.js").catch(() => {});
  }

  // ===== 2.7 秒二进制代码波纹开场：极微弱 0/1 矩阵 + 中央 Logo + 3 道柔和铂金涟漪 =====
  function playIntroSequence() {
    const stage = elements.introStage;
    const shell = elements.appShell;
    const canvas = elements.introBinaryCanvas;
    if (!stage || !shell) return;
    if (window.matchMedia?.("(prefers-reduced-motion: reduce)").matches) {
      shell.classList.remove("is-intro-playing");
      stage.hidden = true;
      return;
    }

    let rafId = 0;
    let stopped = false;

    if (canvas) {
      const ctx = canvas.getContext("2d", { alpha: true });
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      const w = window.innerWidth;
      const h = window.innerHeight;
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
      const cx = w / 2;
      const cy = h / 2;
      const maxRadius = Math.hypot(cx, cy) * 1.15;
      const cellX = 14;
      const cellY = 16;
      const cols = Math.ceil(w / cellX) + 1;
      const rows = Math.ceil(h / cellY) + 1;
      const offsetX = (w - (cols - 1) * cellX) / 2;
      const offsetY = (h - (rows - 1) * cellY) / 2;

      const cells = [];
      for (let r = 0; r < rows; r += 1) {
        const y = offsetY + r * cellY;
        for (let c = 0; c < cols; c += 1) {
          const x = offsetX + c * cellX;
          cells.push({
            x,
            y,
            dist: Math.hypot(x - cx, y - cy),
            bit: Math.random() > 0.5 ? 1 : 0,
            baseAlpha: 0.018 + Math.random() * 0.024,
            flipped: false
          });
        }
      }

      // 仅缓慢波动一次：由中央 Logo 柔和向外扩散一圈铂金微光涟漪后平静落幕
      const wave = { start: 440, duration: 1920, peak: 0.28, sigma: 68 };
      const startAt = performance.now();

      const renderFrame = (now) => {
        if (stopped || !ctx) return;
        const elapsed = now - startAt;
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.clearRect(0, 0, w, h);
        ctx.font = '400 9px "SF Mono", ui-monospace, Menlo, Monaco, Consolas, monospace';
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";

        const t = (elapsed - wave.start) / wave.duration;
        const waveActive = t > 0 && t < 1;
        const eased = waveActive ? (1 - ((1 - t) ** 3)) : 0;
        const radius = 20 + eased * maxRadius;
        const envelope = waveActive ? Math.sin(t * Math.PI) : 0;

        for (let i = 0; i < cells.length; i += 1) {
          const cell = cells[i];
          let boost = 0;

          if (waveActive) {
            const delta = cell.dist - radius;
            if (Math.abs(delta) < wave.sigma * 2.5) {
              const gauss = Math.exp(-(delta * delta) / (2 * wave.sigma * wave.sigma));
              boost = gauss * wave.peak * (0.25 + 0.75 * envelope);
              if (!cell.flipped && Math.abs(delta) < 10 && Math.random() < 0.30) {
                cell.bit = cell.bit ? 0 : 1;
                cell.flipped = true;
              }
            }
          }

          const alpha = cell.baseAlpha + boost;
          ctx.fillStyle = `rgba(255,255,255,${alpha.toFixed(3)})`;
          ctx.fillText(cell.bit ? "1" : "0", cell.x, cell.y);
        }

        rafId = window.requestAnimationFrame(renderFrame);
      };
      rafId = window.requestAnimationFrame(renderFrame);
    }

    // 160ms：无框裸 Logo 居中淡出浮现
    window.setTimeout(() => {
      stage.classList.add("is-logo-phase");
    }, 160);

    // 2380ms：单次缓慢波纹回落后平滑淡出进入主界面
    window.setTimeout(() => {
      stage.classList.add("is-fading");
      shell.classList.remove("is-intro-playing");
      shell.classList.add("is-intro-revealing");
      requestAnimationFrame(() => {
        updateNavIndicator(false);
        renderLevelSliders();
        resizeActivePad();
      });
    }, 2380);

    // 2960ms：彻底清理开场层与 Canvas 渲染循环
    window.setTimeout(() => {
      stopped = true;
      if (rafId) window.cancelAnimationFrame(rafId);
      stage.hidden = true;
      shell.classList.remove("is-intro-revealing");
    }, 2960);
  }

  function initialize() {
    bindEvents();
    restorePreferences();
    renderLevelSliders();
    if (elements.controlModeButton) elements.controlModeButton.disabled = true;
    if (elements.screenModeButton) elements.screenModeButton.disabled = true;
    setPointerSubMode(prefs.pointerSubMode, false);
    if (prefs.lastMode && prefs.lastMode !== "pointer") {
      setMode(prefs.lastMode, false);
    } else {
      elements.appShell.classList.add("is-pointer-mode");
      triggerViewEntrance(state.pointerSubMode === "vibe" ? elements.vibeSection : elements.pointerNormalPane);
    }
    updateDragButtons();
    renderApps();
    registerServiceWorker();
    playIntroSequence();

    if (!state.token && !state.pairCode) {
      setConnectionState("offline", "等待配对");
      showPairPanel("");
    } else {
      showControls();
      connect();
    }
  }

  initialize();
})();
