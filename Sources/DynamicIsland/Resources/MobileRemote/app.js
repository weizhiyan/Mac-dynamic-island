(() => {
  "use strict";

  const PROTOCOL_VERSION = 1;
  const STORAGE = {
    deviceId: "dynamicIsland.remote.deviceId",
    deviceName: "dynamicIsland.remote.deviceName",
    token: "dynamicIsland.remote.token",
    sensitivity: "dynamicIsland.remote.sensitivity",
    invertY: "dynamicIsland.remote.invertY"
  };
  const RECONNECT_MAX_MS = 8000;
  const WATCHDOG_MS = 8000;
  const PING_INTERVAL_MS = 2000;

  const byId = (id) => document.getElementById(id);
  const elements = {
    hostName: byId("hostName"),
    deviceLabel: byId("deviceLabel"),
    connectionBar: byId("connectionBar"),
    connectionText: byId("connectionText"),
    reconnectButton: byId("reconnectButton"),
    releaseButton: byId("releaseButton"),
    appsButton: byId("appsButton"),
    pairPanel: byId("pairPanel"),
    pairForm: byId("pairForm"),
    pairCode: byId("pairCode"),
    pairMessage: byId("pairMessage"),
    controlPanel: byId("controlPanel"),
    pointerModeButton: byId("pointerModeButton"),
    airModeButton: byId("airModeButton"),
    appsModeButton: byId("appsModeButton"),
    sectionTabs: byId("sectionTabs"),
    pointerView: byId("pointerView"),
    airView: byId("airView"),
    appsView: byId("appsView"),
    touchpad: byId("touchpad"),
    touchpadState: byId("touchpadState"),
    dragButton: byId("dragButton"),
    leftClickButton: byId("leftClickButton"),
    rightClickButton: byId("rightClickButton"),
    airpad: byId("airpad"),
    airCursor: byId("airCursor"),
    airState: byId("airState"),
    calibrateButton: byId("calibrateButton"),
    sensitivity: byId("sensitivity"),
    invertYButton: byId("invertYButton"),
    recentApps: byId("recentApps"),
    showAllAppsButton: byId("showAllAppsButton"),
    appsSheet: byId("appsSheet"),
    closeAppsButton: byId("closeAppsButton"),
    appSearch: byId("appSearch"),
    allApps: byId("allApps"),
    calibrationDialog: byId("calibrationDialog"),
    calibrationGraphic: byId("calibrationGraphic"),
    calibrationStep: byId("calibrationStep"),
    calibrationTitle: byId("calibrationTitle"),
    calibrationDescription: byId("calibrationDescription"),
    calibrationProgress: byId("calibrationProgress"),
    cancelCalibrationButton: byId("cancelCalibrationButton"),
    toast: byId("toast")
  };

  const state = {
    socket: null,
    authenticated: false,
    connected: false,
    reconnectAttempt: 0,
    reconnectTimer: 0,
    pingTimer: 0,
    watchdogTimer: 0,
    lastMessageAt: 0,
    pageSuspended: false,
    suppressReconnect: false,
    mode: "pointer",
    pairCode: "",
    token: "",
    apps: [],
    dragLatched: false,
    touchLongPressTimer: 0,
    airLongPressTimer: 0,
    airLongPressed: false,
    wakeLock: null,
    sensorListenersAttached: false,
    sensorHasOrientation: false,
    sensorLastAt: 0,
    rawAngleX: 0,
    rawAngleY: 0,
    angleFilterX: createOneEuroFilter(),
    angleFilterY: createOneEuroFilter(),
    calibration: null,
    calibrationRun: 0,
    airFrame: 0,
    airLastFrame: 0,
    pendingMoveX: 0,
    pendingMoveY: 0,
    pendingScrollX: 0,
    pendingScrollY: 0,
    frameRequested: false,
    toastTimer: 0
  };

  const touch = {
    pointers: new Map(),
    gesture: null
  };

  function storageGet(key) {
    try {
      return localStorage.getItem(key);
    } catch {
      return null;
    }
  }

  function storageSet(key, value) {
    try {
      localStorage.setItem(key, value);
    } catch {
      // The remote still works for this page session when storage is unavailable.
    }
  }

  function storageRemove(key) {
    try {
      localStorage.removeItem(key);
    } catch {
      // Ignore storage failures.
    }
  }

  function createDeviceIdentity() {
    let id = storageGet(STORAGE.deviceId);
    if (!id) {
      id = typeof crypto.randomUUID === "function"
        ? crypto.randomUUID()
        : `android-${Date.now()}-${Math.random().toString(16).slice(2)}`;
      storageSet(STORAGE.deviceId, id);
    }

    const userAgent = navigator.userAgent || "";
    const xiaomiMatch = userAgent.match(/\b(?:Xiaomi|Redmi|POCO|MIX|MI)\s+[^;)]*/i);
    const androidModelMatch = userAgent.match(/Android[^;)]*;\s*([^;)]+?)(?:\s+Build\/|\))/i);
    const model = (xiaomiMatch?.[0] || androidModelMatch?.[1] || "")
      .replace(/\s+Build\/.*$/i, "")
      .trim() || null;
    const fallbackName = model || "Android 手机";
    const name = storageGet(STORAGE.deviceName) || fallbackName;
    if (!storageGet(STORAGE.deviceName)) storageSet(STORAGE.deviceName, name);
    return { id, name, model };
  }

  const device = createDeviceIdentity();
  state.token = storageGet(STORAGE.token) || "";
  state.pairCode = new URL(window.location.href).searchParams.get("pair")?.trim().toUpperCase() || "";

  function setConnectionState(kind, text) {
    elements.connectionBar.dataset.state = kind;
    elements.connectionText.textContent = text;
  }

  function showPairPanel(message = "") {
    elements.pairPanel.hidden = false;
    elements.controlPanel.hidden = true;
    elements.sectionTabs.hidden = true;
    elements.pairMessage.textContent = message;
    if (state.pairCode) elements.pairCode.value = state.pairCode;
    if (document.activeElement !== elements.pairCode && message) {
      window.setTimeout(() => elements.pairCode.focus(), 30);
    }
  }

  function showControls() {
    elements.pairPanel.hidden = true;
    elements.controlPanel.hidden = false;
    elements.sectionTabs.hidden = false;
    elements.pairMessage.textContent = "";
  }

  function showToast(message, duration = 2200) {
    window.clearTimeout(state.toastTimer);
    elements.toast.textContent = message;
    elements.toast.hidden = false;
    state.toastTimer = window.setTimeout(() => {
      elements.toast.hidden = true;
    }, duration);
  }

  function haptic(pattern = 10) {
    if (typeof navigator.vibrate === "function") navigator.vibrate(pattern);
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
    sendJSON({
      t: "hello",
      v: PROTOCOL_VERSION,
      device,
      auth
    });
  }

  function connect() {
    if (state.pageSuspended) return;
    window.clearTimeout(state.reconnectTimer);
    state.reconnectTimer = 0;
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
      if (typeof event.data !== "string") return;
      try {
        handleMessage(JSON.parse(event.data));
      } catch {
        showToast("Mac 返回了无法识别的消息。");
      }
    });

    socket.addEventListener("close", () => {
      if (state.socket !== socket) return;
      state.socket = null;
      handleDisconnect();
    });

    socket.addEventListener("error", () => {
      if (state.socket !== socket) return;
      setConnectionState("offline", "连接失败");
    });
  }

  function closeSocket(scheduleReconnect) {
    stopConnectionTimers();
    const socket = state.socket;
    state.socket = null;
    if (socket) {
      socket.onopen = null;
      socket.onmessage = null;
      socket.onclose = null;
      socket.onerror = null;
      try {
        socket.close(1000, "Client reconnect");
      } catch {
        // Ignore a socket that is already closing.
      }
    }
    state.authenticated = false;
    state.connected = false;
    elements.appsButton.disabled = true;
    elements.appsModeButton.disabled = true;
    elements.releaseButton.disabled = true;
    if (scheduleReconnect) scheduleReconnect();
  }

  function handleDisconnect() {
    const wasAuthenticated = state.authenticated;
    state.authenticated = false;
    state.connected = false;
    state.dragLatched = false;
    updateDragButton();
    elements.appsButton.disabled = true;
    elements.appsModeButton.disabled = true;
    elements.releaseButton.disabled = true;
    stopConnectionTimers();
    stopSensors();
    releaseWakeLock();

    if (state.suppressReconnect) {
      elements.reconnectButton.hidden = false;
      return;
    }
    if (wasAuthenticated) {
      setConnectionState("offline", "连接已断开");
    } else {
      setConnectionState("offline", "无法连接 Mac");
    }
    scheduleReconnect();
  }

  function scheduleReconnect() {
    if (state.pageSuspended || state.suppressReconnect || state.reconnectTimer) return;
    const base = Math.min(1000 * (2 ** state.reconnectAttempt), RECONNECT_MAX_MS);
    const delay = base + Math.floor(Math.random() * 350);
    state.reconnectAttempt += 1;
    elements.reconnectButton.hidden = false;
    state.reconnectTimer = window.setTimeout(() => {
      state.reconnectTimer = 0;
      connect();
    }, delay);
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
      try {
        state.socket.close(4000, "Heartbeat timeout");
      } catch {
        // The close event handles the reconnect.
      }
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
        state.apps = Array.isArray(message.apps) ? message.apps : [];
        renderApps();
        break;
      case "denied":
        handleDenied(message);
        break;
      case "notice":
        if (message.message) showToast(message.message);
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
    elements.hostName.textContent = message.host?.name || "这台 Mac";
    elements.deviceLabel.textContent = message.deviceName || device.name;
    elements.appsButton.disabled = message.features?.appSwitching === false;
    elements.appsModeButton.disabled = message.features?.appSwitching === false;
    elements.releaseButton.disabled = false;
    showControls();
    setConnectionState("connected", "已连接，按键会在断线时自动释放");
    elements.reconnectButton.hidden = true;
    startConnectionTimers();
    requestWakeLock();
    if (message.features?.accessibility === false) {
      showToast("Mac 尚未开启辅助功能权限，鼠标操作暂时无效。", 3600);
    }
    if (state.mode === "air") {
      startSensors().then((ready) => {
        if (ready && state.calibration) startAirLoop();
      });
    }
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
    } catch {
      // A stale query string is harmless after the one-time code is consumed.
    }
  }

  function queueMove(dx, dy) {
    if (!Number.isFinite(dx) || !Number.isFinite(dy)) return;
    state.pendingMoveX = clamp(state.pendingMoveX + dx, -10000, 10000);
    state.pendingMoveY = clamp(state.pendingMoveY + dy, -10000, 10000);
    requestFrameFlush();
  }

  function queueScroll(dx, dy) {
    if (!Number.isFinite(dx) || !Number.isFinite(dy)) return;
    state.pendingScrollX = clamp(state.pendingScrollX + dx, -10000, 10000);
    state.pendingScrollY = clamp(state.pendingScrollY + dy, -10000, 10000);
    requestFrameFlush();
  }

  function requestFrameFlush() {
    if (state.frameRequested) return;
    state.frameRequested = true;
    window.requestAnimationFrame(flushInput);
  }

  function flushInput() {
    state.frameRequested = false;
    if (!state.connected || !state.socket || state.socket.readyState !== WebSocket.OPEN) {
      state.pendingMoveX = 0;
      state.pendingMoveY = 0;
      state.pendingScrollX = 0;
      state.pendingScrollY = 0;
      return;
    }

    if (Math.abs(state.pendingMoveX) >= 0.01 || Math.abs(state.pendingMoveY) >= 0.01) {
      sendBinaryFrame(0x01, state.pendingMoveX, state.pendingMoveY);
      state.pendingMoveX = 0;
      state.pendingMoveY = 0;
    }
    if (Math.abs(state.pendingScrollX) >= 0.01 || Math.abs(state.pendingScrollY) >= 0.01) {
      sendBinaryFrame(0x02, state.pendingScrollX, state.pendingScrollY);
      state.pendingScrollX = 0;
      state.pendingScrollY = 0;
    }
  }

  function sendBinaryFrame(type, x, y) {
    if (!state.socket || state.socket.readyState !== WebSocket.OPEN) return;
    const buffer = new ArrayBuffer(9);
    const view = new DataView(buffer);
    view.setUint8(0, type);
    view.setFloat32(1, x, true);
    view.setFloat32(5, y, true);
    state.socket.send(buffer);
  }

  function sendButton(button, operation, clicks = 1) {
    if (!state.connected) return;
    sendJSON({ t: "button", button, op: operation, clicks });
  }

  function releaseAll(sendToMac = true) {
    window.clearTimeout(state.touchLongPressTimer);
    window.clearTimeout(state.airLongPressTimer);
    if (sendToMac && state.connected) sendJSON({ t: "release" });
    state.dragLatched = false;
    state.airLongPressed = false;
    updateDragButton();
    state.pendingMoveX = 0;
    state.pendingMoveY = 0;
    state.pendingScrollX = 0;
    state.pendingScrollY = 0;
    touch.pointers.clear();
    touch.gesture = null;
    elements.touchpad.classList.remove("is-active");
    elements.touchpadState.textContent = "单指移动 · 双指滚动";
  }

  function centerOfPointers() {
    let x = 0;
    let y = 0;
    for (const point of touch.pointers.values()) {
      x += point.x;
      y += point.y;
    }
    const count = Math.max(touch.pointers.size, 1);
    return { x: x / count, y: y / count };
  }

  function onTouchpadPointerDown(event) {
    if (!state.connected) return;
    event.preventDefault();
    elements.touchpad.setPointerCapture?.(event.pointerId);
    touch.pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    elements.touchpad.classList.add("is-active");

    if (touch.pointers.size === 1) {
      touch.gesture = {
        startX: event.clientX,
        startY: event.clientY,
        lastX: event.clientX,
        lastY: event.clientY,
        startedAt: performance.now(),
        distance: 0,
        maxPointers: 1,
        longPressed: false
      };
      elements.touchpadState.textContent = "移动鼠标";
      window.clearTimeout(state.touchLongPressTimer);
      state.touchLongPressTimer = window.setTimeout(beginTouchLongPress, 470);
      return;
    }

    if (touch.pointers.size === 2 && touch.gesture) {
      window.clearTimeout(state.touchLongPressTimer);
      touch.gesture.maxPointers = 2;
      const center = centerOfPointers();
      touch.gesture.lastX = center.x;
      touch.gesture.lastY = center.y;
      elements.touchpadState.textContent = "滚动";
      haptic(6);
    }
  }

  function onTouchpadPointerMove(event) {
    if (!touch.pointers.has(event.pointerId) || !touch.gesture) return;
    event.preventDefault();
    touch.pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });

    if (touch.pointers.size === 1) {
      const dx = event.clientX - touch.gesture.lastX;
      const dy = event.clientY - touch.gesture.lastY;
      touch.gesture.lastX = event.clientX;
      touch.gesture.lastY = event.clientY;
      touch.gesture.distance += Math.hypot(dx, dy);
      if (touch.gesture.distance > 8) {
        window.clearTimeout(state.touchLongPressTimer);
      }
      queueMove(dx * 1.35, dy * 1.35);
      return;
    }

    if (touch.pointers.size >= 2) {
      const center = centerOfPointers();
      const dx = center.x - touch.gesture.lastX;
      const dy = center.y - touch.gesture.lastY;
      touch.gesture.lastX = center.x;
      touch.gesture.lastY = center.y;
      touch.gesture.distance += Math.hypot(dx, dy);
      queueScroll(dx * 1.3, dy * 1.3);
    }
  }

  function onTouchpadPointerEnd(event) {
    if (!touch.pointers.has(event.pointerId)) return;
    event.preventDefault();
    window.clearTimeout(state.touchLongPressTimer);
    touch.pointers.delete(event.pointerId);
    const gesture = touch.gesture;

    if (gesture?.longPressed) {
      sendButton("left", "up");
      elements.touchpadState.textContent = "拖拽结束";
    } else if (
      gesture &&
      touch.pointers.size === 0 &&
      gesture.maxPointers === 1 &&
      gesture.distance < 9 &&
      performance.now() - gesture.startedAt < 430
    ) {
      sendButton("left", "click");
      haptic(8);
    }

    if (touch.pointers.size > 0) {
      const center = centerOfPointers();
      if (touch.gesture) {
        touch.gesture.lastX = center.x;
        touch.gesture.lastY = center.y;
      }
      return;
    }

    touch.gesture = null;
    elements.touchpad.classList.remove("is-active");
    window.setTimeout(() => {
      if (touch.pointers.size === 0) {
        elements.touchpadState.textContent = state.dragLatched ? "拖拽保持中" : "单指移动 · 双指滚动";
      }
    }, 180);
  }

  function beginTouchLongPress() {
    if (!touch.gesture || touch.pointers.size !== 1 || touch.gesture.distance > 8) return;
    touch.gesture.longPressed = true;
    sendButton("left", "down");
    elements.touchpadState.textContent = "拖拽中";
    haptic(16);
  }

  function cancelTouchGestures() {
    window.clearTimeout(state.touchLongPressTimer);
    if (touch.gesture?.longPressed) sendButton("left", "up");
    touch.pointers.clear();
    touch.gesture = null;
    elements.touchpad.classList.remove("is-active");
    elements.touchpadState.textContent = "单指移动 · 双指滚动";
  }

  function toggleDrag() {
    if (!state.connected) return;
    state.dragLatched = !state.dragLatched;
    sendButton("left", state.dragLatched ? "down" : "up");
    updateDragButton();
    elements.touchpadState.textContent = state.dragLatched ? "拖拽保持中" : "单指移动 · 双指滚动";
    haptic(12);
  }

  function updateDragButton() {
    elements.dragButton.setAttribute("aria-pressed", String(state.dragLatched));
  }

  function setMode(mode) {
    if (mode === state.mode) return;
    state.mode = mode;
    const pointer = mode === "pointer";
    const air = mode === "air";
    const apps = mode === "apps";
    elements.pointerView.hidden = !pointer;
    elements.airView.hidden = !air;
    elements.appsView.hidden = !apps;
    elements.pointerModeButton.classList.toggle("is-active", pointer);
    elements.pointerModeButton.setAttribute("aria-selected", String(pointer));
    elements.airModeButton.classList.toggle("is-active", air);
    elements.airModeButton.setAttribute("aria-selected", String(air));
    elements.appsModeButton.classList.toggle("is-active", apps);
    elements.appsModeButton.setAttribute("aria-selected", String(apps));
    cancelTouchGestures();
    if (!air) {
      stopSensors();
    } else if (state.connected) {
      startSensors().then((ready) => {
        if (ready && state.calibration) startAirLoop();
      });
    }
  }

  async function requestSensorPermission(EventType) {
    if (!EventType || typeof EventType.requestPermission !== "function") return true;
    try {
      return (await EventType.requestPermission()) === "granted";
    } catch {
      return false;
    }
  }

  async function startSensors() {
    if (state.sensorListenersAttached) {
      if (state.calibration) startAirLoop();
      return true;
    }
    const orientationAllowed = await requestSensorPermission(window.DeviceOrientationEvent);
    const motionAllowed = await requestSensorPermission(window.DeviceMotionEvent);
    if (!orientationAllowed && !motionAllowed) {
      elements.airState.textContent = "浏览器未授权体感权限";
      showToast("请在浏览器设置中允许运动与方向权限。", 3200);
      return false;
    }

    window.addEventListener("deviceorientation", onDeviceOrientation, true);
    window.addEventListener("devicemotion", onDeviceMotion, true);
    state.sensorListenersAttached = true;
    elements.airpad.classList.add("is-listening");
    elements.airState.textContent = state.calibration ? "体感控制已开启" : "水平握持手机后校准";
    return true;
  }

  function stopSensors() {
    if (!state.sensorListenersAttached) return;
    window.removeEventListener("deviceorientation", onDeviceOrientation, true);
    window.removeEventListener("devicemotion", onDeviceMotion, true);
    state.sensorListenersAttached = false;
    state.sensorHasOrientation = false;
    state.angleFilterX = createOneEuroFilter();
    state.angleFilterY = createOneEuroFilter();
    elements.airpad.classList.remove("is-listening");
    window.cancelAnimationFrame(state.airFrame);
    state.airFrame = 0;
    state.airLastFrame = 0;
  }

  function screenAngle() {
    const angle = window.screen.orientation?.angle;
    if (Number.isFinite(angle)) return ((angle % 360) + 360) % 360;
    const legacyAngle = window.orientation;
    return Number.isFinite(legacyAngle) ? ((legacyAngle % 360) + 360) % 360 : 0;
  }

  function mappedOrientation(beta, gamma) {
    switch (screenAngle()) {
      case 90:
        return { x: -beta, y: gamma };
      case 180:
        return { x: -gamma, y: -beta };
      case 270:
        return { x: beta, y: -gamma };
      default:
        return { x: gamma, y: beta };
    }
  }

  function onDeviceOrientation(event) {
    if (!Number.isFinite(event.beta) || !Number.isFinite(event.gamma)) return;
    const mapped = mappedOrientation(event.beta, event.gamma);
    const now = performance.now();
    state.rawAngleX = filterOneEuro(state.angleFilterX, mapped.x, now);
    state.rawAngleY = filterOneEuro(state.angleFilterY, mapped.y, now);
    state.sensorHasOrientation = true;
    state.sensorLastAt = now;
  }

  function onDeviceMotion(event) {
    if (state.sensorHasOrientation) return;
    const rate = event.rotationRate;
    if (!rate || !Number.isFinite(rate.beta) || !Number.isFinite(rate.gamma)) return;
    const now = performance.now();
    const dt = Math.min((now - state.sensorLastAt) / 1000, 0.05);
    state.sensorLastAt = now;
    if (dt <= 0) return;
    const mapped = mappedOrientation(rate.beta, rate.gamma);
    const integratedX = clamp(state.rawAngleX + mapped.x * dt, -180, 180);
    const integratedY = clamp(state.rawAngleY + mapped.y * dt, -180, 180);
    state.rawAngleX = filterOneEuro(state.angleFilterX, integratedX, now);
    state.rawAngleY = filterOneEuro(state.angleFilterY, integratedY, now);
  }

  function createOneEuroFilter() {
    return {
      value: null,
      derivative: 0,
      timestamp: null
    };
  }

  function lowPassAlpha(cutoff, dt) {
    const timeConstant = 1 / (2 * Math.PI * cutoff);
    return 1 / (1 + timeConstant / dt);
  }

  function filterOneEuro(filter, value, timestamp, minCutoff = 1.2, beta = 0.025) {
    if (filter.value === null || filter.timestamp === null) {
      filter.value = value;
      filter.timestamp = timestamp;
      return value;
    }

    const dt = clamp((timestamp - filter.timestamp) / 1000, 1 / 120, 0.1);
    const derivative = (value - filter.value) / dt;
    const derivativeAlpha = lowPassAlpha(1, dt);
    filter.derivative += derivativeAlpha * (derivative - filter.derivative);
    const cutoff = minCutoff + beta * Math.abs(filter.derivative);
    const valueAlpha = lowPassAlpha(cutoff, dt);
    filter.value += valueAlpha * (value - filter.value);
    filter.timestamp = timestamp;
    return filter.value;
  }

  function hasRecentSensorReading() {
    return performance.now() - state.sensorLastAt < 1200;
  }

  function waitForSensorReading(timeoutMs) {
    const startedAt = performance.now();
    return new Promise((resolve) => {
      const check = () => {
        if (hasRecentSensorReading()) {
          resolve(true);
          return;
        }
        if (performance.now() - startedAt >= timeoutMs) {
          resolve(false);
          return;
        }
        window.setTimeout(check, 60);
      };
      check();
    });
  }

  async function runCalibration() {
    if (!state.connected) return;
    setMode("air");
    const sensorsReady = await startSensors();
    if (!sensorsReady) return;

    const run = ++state.calibrationRun;
    state.calibration = null;
    elements.calibrationDialog.hidden = false;
    setCalibrationStep(
      1,
      "水平握持手机",
      "保持手机朝向 Mac，屏幕面向自己。"
    );

    const hasReading = await waitForSensorReading(1800);
    if (run !== state.calibrationRun) return;
    if (!hasReading) {
      closeCalibration();
      showToast("没有收到手机姿态数据，请检查运动与方向权限。", 3600);
      return;
    }

    const baseline = await sampleCalibration(run, 2600);
    if (!baseline || run !== state.calibrationRun) return;

    setCalibrationStep(
      2,
      "向右前方倾斜",
      "保持约两秒，用手机指向触控区的右上方。"
    );
    const rangeSample = await sampleCalibration(run, 2300);
    if (!rangeSample || run !== state.calibrationRun) return;

    const rangeX = Math.max(9, Math.abs(rangeSample.maxX - baseline.x), Math.abs(rangeSample.minX - baseline.x));
    const rangeY = Math.max(7, Math.abs(rangeSample.maxY - baseline.y), Math.abs(rangeSample.minY - baseline.y));
    state.calibration = {
      baseX: baseline.x,
      baseY: baseline.y,
      rangeX,
      rangeY
    };
    elements.calibrationProgress.style.width = "100%";
    await delay(180);
    if (run !== state.calibrationRun) return;
    closeCalibration();
    elements.airState.textContent = "轻点触控区单击 · 长按拖拽";
    startAirLoop();
    haptic([14, 30, 14]);
    showToast("体感校准完成。");
  }

  function setCalibrationStep(step, title, description) {
    elements.calibrationGraphic.dataset.step = String(step);
    elements.calibrationStep.textContent = `第 ${step} 步，共 2 步`;
    elements.calibrationTitle.textContent = title;
    elements.calibrationDescription.textContent = description;
    elements.calibrationProgress.style.width = "0%";
  }

  async function sampleCalibration(run, durationMs) {
    const startedAt = performance.now();
    let minX = Infinity;
    let maxX = -Infinity;
    let minY = Infinity;
    let maxY = -Infinity;
    let sumX = 0;
    let sumY = 0;
    let count = 0;

    return new Promise((resolve) => {
      const sample = () => {
        if (run !== state.calibrationRun) {
          resolve(null);
          return;
        }
        const elapsed = performance.now() - startedAt;
        elements.calibrationProgress.style.width = `${Math.min(100, (elapsed / durationMs) * 100)}%`;
        if (hasRecentSensorReading()) {
          minX = Math.min(minX, state.rawAngleX);
          maxX = Math.max(maxX, state.rawAngleX);
          minY = Math.min(minY, state.rawAngleY);
          maxY = Math.max(maxY, state.rawAngleY);
          sumX += state.rawAngleX;
          sumY += state.rawAngleY;
          count += 1;
        }
        if (elapsed >= durationMs) {
          resolve(count > 0 ? {
            x: sumX / count,
            y: sumY / count,
            minX,
            maxX,
            minY,
            maxY
          } : null);
          return;
        }
        window.requestAnimationFrame(sample);
      };
      sample();
    });
  }

  function closeCalibration() {
    state.calibrationRun += 1;
    elements.calibrationDialog.hidden = true;
    elements.calibrationProgress.style.width = "0%";
  }

  function applyDeadZone(value, deadZone = 0.055) {
    const magnitude = Math.abs(value);
    if (magnitude <= deadZone) return 0;
    const normalized = (magnitude - deadZone) / (1 - deadZone);
    return Math.sign(value) * Math.min(normalized, 1);
  }

  function startAirLoop() {
    if (state.airFrame || !state.calibration || state.mode !== "air") return;
    state.airLastFrame = 0;
    state.airFrame = window.requestAnimationFrame(airLoop);
  }

  function airLoop(timestamp) {
    state.airFrame = 0;
    if (state.mode !== "air" || !state.calibration || !state.sensorListenersAttached) return;
    if (!state.airLastFrame) state.airLastFrame = timestamp;
    const dt = Math.min((timestamp - state.airLastFrame) / 1000, 0.05);
    state.airLastFrame = timestamp;

    if (hasRecentSensorReading()) {
      const x = applyDeadZone((state.rawAngleX - state.calibration.baseX) / state.calibration.rangeX);
      const rawY = applyDeadZone((state.rawAngleY - state.calibration.baseY) / state.calibration.rangeY);
      const y = rawY * (elements.invertYButton.getAttribute("aria-pressed") === "true" ? -1 : 1);
      const speed = Number(elements.sensitivity.value) || 9;
      if (x !== 0 || y !== 0) {
        queueMove(x * speed * dt * 60, y * speed * dt * 60);
      }
      const visualX = 50 + x * 27;
      const visualY = 50 + y * 27;
      elements.airCursor.style.left = `${visualX}%`;
      elements.airCursor.style.top = `${visualY}%`;
    }
    state.airFrame = window.requestAnimationFrame(airLoop);
  }

  function onAirpadPointerDown(event) {
    if (!state.connected) return;
    event.preventDefault();
    elements.airpad.setPointerCapture?.(event.pointerId);
    window.clearTimeout(state.airLongPressTimer);
    state.airLongPressed = false;
    state.airLongPressTimer = window.setTimeout(() => {
      state.airLongPressed = true;
      sendButton("left", "down");
      elements.airState.textContent = "拖拽中";
      haptic(16);
    }, 480);
  }

  function onAirpadPointerUp(event) {
    event.preventDefault();
    window.clearTimeout(state.airLongPressTimer);
    state.airLongPressTimer = 0;
    if (state.airLongPressed) {
      sendButton("left", "up");
      elements.airState.textContent = "轻点触控区单击 · 长按拖拽";
    } else {
      sendButton("left", "click");
      haptic(8);
    }
    state.airLongPressed = false;
  }

  function onAirpadPointerCancel() {
    window.clearTimeout(state.airLongPressTimer);
    state.airLongPressTimer = 0;
    if (state.airLongPressed) sendButton("left", "up");
    state.airLongPressed = false;
  }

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

  function appButton(app, compact) {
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
        mark.setAttribute("aria-label", "当前应用");
        button.append(mark);
      }
    }
    button.addEventListener("click", () => activateApp(app));
    return button;
  }

  function renderApps() {
    elements.recentApps.replaceChildren();
    const recent = state.apps.slice(0, 6);
    if (recent.length === 0) {
      for (let index = 0; index < 4; index += 1) {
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
    const apps = state.apps.filter((app) => !query || app.name.toLocaleLowerCase().includes(query));
    elements.allApps.replaceChildren();
    if (apps.length === 0) {
      const empty = document.createElement("div");
      empty.className = "empty-apps";
      empty.textContent = state.apps.length === 0 ? "没有可切换的应用" : "没有匹配的应用";
      elements.allApps.append(empty);
      return;
    }
    apps.forEach((app) => elements.allApps.append(appButton(app, false)));
  }

  function activateApp(app) {
    if (!state.connected) return;
    sendJSON({ t: "appAction", appId: app.id, id: Date.now() });
    closeAppsSheet();
    showToast(`正在切换到 ${app.name}`);
    haptic(9);
  }

  function openAppsSheet() {
    if (!state.connected) return;
    elements.appsSheet.hidden = false;
    elements.appSearch.value = "";
    renderAllApps();
    window.setTimeout(() => elements.closeAppsButton.focus(), 30);
  }

  function closeAppsSheet() {
    elements.appsSheet.hidden = true;
    elements.appSearch.blur();
  }

  async function requestWakeLock() {
    if (!("wakeLock" in navigator) || document.visibilityState !== "visible") return;
    try {
      state.wakeLock = await navigator.wakeLock.request("screen");
      state.wakeLock.addEventListener("release", () => {
        state.wakeLock = null;
      });
    } catch {
      state.wakeLock = null;
    }
  }

  function releaseWakeLock() {
    if (!state.wakeLock) return;
    state.wakeLock.release().catch(() => {});
    state.wakeLock = null;
  }

  function suspendForBackground() {
    state.pageSuspended = true;
    releaseAll(true);
    closeSocket(false);
    releaseWakeLock();
    stopSensors();
    setConnectionState("offline", "已暂停，返回后自动重连");
  }

  function resumeFromBackground() {
    state.pageSuspended = false;
    if (state.authenticated) return;
    connect();
  }

  function clamp(value, minimum, maximum) {
    return Math.min(Math.max(value, minimum), maximum);
  }

  function delay(milliseconds) {
    return new Promise((resolve) => window.setTimeout(resolve, milliseconds));
  }

  function bindEvents() {
    elements.pairForm.addEventListener("submit", (event) => {
      event.preventDefault();
      const code = elements.pairCode.value.trim().toUpperCase();
      if (!/^[A-Z2-9]{6}$/.test(code)) {
        elements.pairMessage.textContent = "请输入 Mac 上显示的 6 位配对码。";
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
    });

    elements.reconnectButton.addEventListener("click", () => {
      state.reconnectAttempt = 0;
      state.suppressReconnect = false;
      connect();
    });
    elements.releaseButton.addEventListener("click", () => {
      releaseAll(true);
      showToast("已释放所有按键。");
      haptic(10);
    });
    elements.appsButton.addEventListener("click", () => setMode("apps"));
    elements.showAllAppsButton.addEventListener("click", openAppsSheet);
    elements.closeAppsButton.addEventListener("click", closeAppsSheet);
    elements.appsSheet.addEventListener("click", (event) => {
      if (event.target === elements.appsSheet) closeAppsSheet();
    });
    elements.appSearch.addEventListener("input", renderAllApps);

    elements.pointerModeButton.addEventListener("click", () => setMode("pointer"));
    elements.airModeButton.addEventListener("click", () => setMode("air"));
    elements.appsModeButton.addEventListener("click", () => setMode("apps"));
    elements.touchpad.addEventListener("pointerdown", onTouchpadPointerDown);
    elements.touchpad.addEventListener("pointermove", onTouchpadPointerMove);
    elements.touchpad.addEventListener("pointerup", onTouchpadPointerEnd);
    elements.touchpad.addEventListener("pointercancel", cancelTouchGestures);
    elements.touchpad.addEventListener("contextmenu", (event) => event.preventDefault());
    elements.dragButton.addEventListener("click", toggleDrag);
    elements.leftClickButton.addEventListener("click", () => {
      sendButton("left", "click");
      haptic(8);
    });
    elements.rightClickButton.addEventListener("click", () => {
      sendButton("right", "click");
      haptic(8);
    });

    elements.airpad.addEventListener("pointerdown", onAirpadPointerDown);
    elements.airpad.addEventListener("pointerup", onAirpadPointerUp);
    elements.airpad.addEventListener("pointercancel", onAirpadPointerCancel);
    elements.airpad.addEventListener("contextmenu", (event) => event.preventDefault());
    elements.calibrateButton.addEventListener("click", runCalibration);
    elements.cancelCalibrationButton.addEventListener("click", closeCalibration);
    elements.invertYButton.addEventListener("click", () => {
      const inverted = elements.invertYButton.getAttribute("aria-pressed") !== "true";
      elements.invertYButton.setAttribute("aria-pressed", String(inverted));
      storageSet(STORAGE.invertY, String(inverted));
    });
    elements.sensitivity.addEventListener("input", () => {
      storageSet(STORAGE.sensitivity, elements.sensitivity.value);
    });

    window.addEventListener("online", () => {
      if (!state.connected && !state.pageSuspended) connect();
    });
    window.addEventListener("offline", () => {
      setConnectionState("offline", "手机网络已断开");
    });
    window.addEventListener("pagehide", () => {
      releaseAll(true);
      closeSocket(false);
    });
    document.addEventListener("visibilitychange", () => {
      if (document.visibilityState === "hidden") {
        suspendForBackground();
      } else {
        resumeFromBackground();
      }
    });
    window.addEventListener("keydown", (event) => {
      if (event.key === "Escape") {
        closeAppsSheet();
        if (!elements.calibrationDialog.hidden) closeCalibration();
      }
    });
  }

  function restorePreferences() {
    const savedSensitivity = Number(storageGet(STORAGE.sensitivity));
    if (Number.isFinite(savedSensitivity) && savedSensitivity >= 3 && savedSensitivity <= 18) {
      elements.sensitivity.value = String(savedSensitivity);
    }
    const inverted = storageGet(STORAGE.invertY) === "true";
    elements.invertYButton.setAttribute("aria-pressed", String(inverted));
  }

  function registerServiceWorker() {
    if (!("serviceWorker" in navigator) || window.location.protocol !== "https:") return;
    navigator.serviceWorker.register("/sw.js").catch(() => {});
  }

  function initialize() {
    bindEvents();
    restorePreferences();
    elements.deviceLabel.textContent = device.name;
    elements.appsButton.disabled = true;
    elements.appsModeButton.disabled = true;
    elements.releaseButton.disabled = true;
    updateDragButton();
    renderApps();
    registerServiceWorker();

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
