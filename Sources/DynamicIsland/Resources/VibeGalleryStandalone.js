(() => {
  if (window.__vibeStandaloneEnhanced) return;
  window.__vibeStandaloneEnhanced = true;

  // 0. 优化文件夹入场动效：拉长上升位移、拆分柔和淡入透明度曲线并消除后排卡顿堆叠
  if (typeof Element !== 'undefined' && typeof Element.prototype.animate === 'function' && !Element.prototype.__vibeMotionEnhanced) {
    const origAnimate = Element.prototype.animate;
    let waveBatch = null;

    const resolveEntryDelay = (el, baseDelay) => {
      if (el.closest('.vl-carousel')) return baseDelay;
      if (!waveBatch) {
        waveBatch = { count: 0 };
        queueMicrotask(() => {
          waveBatch = null;
        });
      }
      const idx = waveBatch.count++;
      const entryBase = 45;
      if (idx <= 7) {
        return entryBase + idx * 56;
      }
      return entryBase + 7 * 56 + Math.min(idx - 7, 8) * 34;
    };

    Element.prototype.animate = function patchedVibeAnimate(keyframes, options) {
      if (
        this instanceof HTMLElement &&
        Array.isArray(keyframes) &&
        keyframes.length === 2 &&
        options &&
        typeof options === 'object' &&
        this.closest('.vl-standalone-page [data-view-motion="enter"]') &&
        (this.matches('[data-vl-project]') || this.matches('.vl-empty-folder, .vl-carousel-empty .vl-folder'))
      ) {
        const k0 = keyframes[0];
        const k1 = keyframes[1];
        if (k0 && k1 && Number(k0.opacity) === 0 && typeof k0.translate === 'string') {
          const motionDuration = Math.max(Number(options.duration) || 980, 960);
          const baseDelay = Number(options.delay) || 0;
          const delay = resolveEntryDelay(this, baseDelay);
          const targetOpacity = k1.opacity !== undefined ? Number(k1.opacity) : 1;

          // 位移 + 微幅缩放：更长上浮距离，丝滑缓出落地
          const motionAnim = origAnimate.call(
            this,
            [
              { translate: k0.translate, scale: '0.92 0.92' },
              { translate: k1.translate ?? '0px 0px', scale: k1.scale ?? '1 1' },
            ],
            {
              ...options,
              duration: motionDuration,
              delay,
              easing: 'cubic-bezier(0.16, 1, 0.3, 1)',
              fill: 'both',
            }
          );

          // 独立透明度曲线：拉长淡入时间并采用柔和慢起渐显，避免首帧突兀弹出
          const opacityLead = 24;
          const opacityDuration = Math.max(420, Math.min(motionDuration - opacityLead, Math.round(motionDuration * 0.9)));
          const opacityAnim = origAnimate.call(
            this,
            [
              { opacity: 0 },
              { opacity: targetOpacity },
            ],
            {
              duration: opacityDuration,
              delay: delay + opacityLead,
              easing: 'cubic-bezier(0.32, 0.06, 0.22, 1)',
              fill: 'both',
            }
          );

          const origCancel = motionAnim.cancel.bind(motionAnim);
          motionAnim.cancel = () => {
            try { opacityAnim.cancel(); } catch {}
            return origCancel();
          };
          motionAnim.addEventListener('cancel', () => {
            try { opacityAnim.cancel(); } catch {}
          }, { once: true });

          return motionAnim;
        }
      }
      return origAnimate.call(this, keyframes, options);
    };
    Element.prototype.__vibeMotionEnhanced = true;
  }

  const postNative = (name, payload) => {
    try {
      window.webkit?.messageHandlers?.[name]?.postMessage(payload);
    } catch {
      // Ignore when previewed outside WKWebView.
    }
  };

  // 1. 首屏内容就绪通知，配合原生窗口弹性入场消除白屏/空框闪烁
  let readySent = false;
  const sendReady = () => {
    if (readySent) return;
    readySent = true;
    requestAnimationFrame(() => {
      postNative('vibeReady', 'ready');
    });
  };

  // 2. 为左侧「全部 / 公司 / 个人」ghost 分段控件挂载丝滑滑动白胶囊
  let trackedSeg = null;
  let segThumb = null;
  let segResizeObserver = null;
  let segAttrObserver = null;
  let segAnimated = false;

  const updateSegThumb = () => {
    if (!trackedSeg || !segThumb) return;
    const active = trackedSeg.querySelector('[data-segment-active="true"]');
    if (!(active instanceof HTMLElement)) {
      segThumb.style.opacity = '0';
      return;
    }
    const left = active.offsetLeft;
    const width = active.offsetWidth;
    if (width <= 0) return;
    segThumb.style.opacity = '1';
    segThumb.style.width = `${width}px`;
    segThumb.style.transform = `translate3d(${left}px, 0, 0)`;
    if (!segAnimated) {
      requestAnimationFrame(() => {
        segAnimated = true;
        segThumb?.classList.add('is-animated');
      });
    }
  };

  const attachDomainSegmented = () => {
    const seg = document.querySelector('.vl-standalone-page .vl-toolbar > .ui-segmented-ghost');
    if (!(seg instanceof HTMLElement)) return;
    if (seg === trackedSeg && segThumb && seg.contains(segThumb)) {
      updateSegThumb();
      return;
    }

    segResizeObserver?.disconnect();
    segAttrObserver?.disconnect();
    trackedSeg = seg;
    segAnimated = false;

    let thumb = seg.querySelector('.vl-sd-seg-thumb');
    if (!(thumb instanceof HTMLElement)) {
      thumb = document.createElement('span');
      thumb.className = 'vl-sd-seg-thumb';
      thumb.setAttribute('aria-hidden', 'true');
      seg.prepend(thumb);
    }
    segThumb = thumb;
    seg.classList.add('has-sd-thumb');

    segResizeObserver = new ResizeObserver(updateSegThumb);
    segResizeObserver.observe(seg);
    for (const child of Array.from(seg.children)) {
      if (child !== thumb) segResizeObserver.observe(child);
    }

    segAttrObserver = new MutationObserver(updateSegThumb);
    segAttrObserver.observe(seg, {
      subtree: true,
      attributes: true,
      attributeFilter: ['data-segment-active', 'aria-selected'],
    });

    updateSegThumb();
  };

  // 3. 同步详情弹窗景深状态（打开时底层网格柔和后退，关闭中立刻回弹）
  const syncDetailDepth = () => {
    const page = document.querySelector('.vl-standalone-page');
    if (!(page instanceof HTMLElement)) return;
    const layer = page.querySelector('.ui-dialog-contained-layer');
    const isDetailOpen = Boolean(layer && !layer.classList.contains('vl-detail-layer-closing'));
    page.classList.toggle('vl-sd-detail-open', isDetailOpen);
  };

  // 3b. 沉浸轮播卡片正面化（移除 rotateY 透视形变）+ 外侧柔和降透明
  const CAROUSEL_TF_RE = /translate3d\(\s*([-+eE\d.]+)(?:px)?\s*,\s*([-+eE\d.]+)(?:px)?\s*,\s*([-+eE\d.]+)(?:px)?\s*\)\s*rotateY\(\s*([-+eE\d.]+)(?:deg)?\s*\)\s*scale\(\s*([-+eE\d.]+)\s*\)/;
  let trackedCarousel = null;
  let carouselObserver = null;

  const flattenCarouselItem = (item) => {
    if (!(item instanceof HTMLElement)) return;
    const rawTf = item.style.transform;
    if (!rawTf) return;
    const match = CAROUSEL_TF_RE.exec(rawTf);
    if (!match) return;

    const x = parseFloat(match[1]);
    const y = parseFloat(match[2]);
    const scale = parseFloat(match[5]);
    if (!Number.isFinite(x) || !Number.isFinite(scale)) return;

    const zIndex = parseInt(item.style.zIndex, 10);
    const distance = Number.isFinite(zIndex) ? Math.max(0, (1000 - zIndex) / 100) : 0;

    // 取消 rotateY 压扁后稍微舒展横距，保持正面完整且卡片间留白匀称
    const spread = distance <= 1 ? 1.12 : 1.12 - Math.min(1, distance - 1) * 0.06;
    const flatX = x * spread;
    const flatY = (Number.isFinite(y) ? y : 0) * 0.35;
    item.style.transform = `translate3d(${flatX.toFixed(2)}px, ${flatY.toFixed(2)}px, 0px) scale(${scale.toFixed(4)})`;

    // 距离越远透明度越低：中心 1.0，近侧 ~0.74，最外侧 ~0.22
    const baseOpacity = parseFloat(item.style.opacity);
    if (Number.isFinite(baseOpacity)) {
      const falloff = distance <= 1
        ? (1 - 0.22 * distance * distance)
        : (0.78 * Math.exp(-1.12 * (distance - 1)));
      const nextOpacity = Math.max(0, Math.min(1, baseOpacity * falloff));
      item.style.opacity = nextOpacity.toFixed(4);
    }
  };

  const attachCarouselFlattener = () => {
    const track = document.querySelector('.vl-standalone-page .vl-carousel-track');
    if (!(track instanceof HTMLElement)) {
      if (carouselObserver) {
        carouselObserver.disconnect();
        carouselObserver = null;
        trackedCarousel = null;
      }
      return;
    }
    if (track === trackedCarousel) {
      for (const child of Array.from(track.children)) {
        flattenCarouselItem(child);
      }
      return;
    }
    carouselObserver?.disconnect();
    trackedCarousel = track;
    carouselObserver = new MutationObserver((mutations) => {
      for (const m of mutations) {
        if (m.type === 'attributes' && m.target instanceof HTMLElement && m.target.classList.contains('vl-carousel-item')) {
          flattenCarouselItem(m.target);
        } else if (m.type === 'childList') {
          for (const node of Array.from(m.addedNodes)) {
            if (node instanceof HTMLElement && node.classList.contains('vl-carousel-item')) {
              flattenCarouselItem(node);
            }
          }
        }
      }
    });
    carouselObserver.observe(track, {
      subtree: true,
      childList: true,
      attributes: true,
      attributeFilter: ['style'],
    });
    for (const child of Array.from(track.children)) {
      flattenCarouselItem(child);
    }
  };

  // 4. 监听 DOM 变化，自动绑定分段滑块、详情景深、沉浸卡片正面化与首屏就绪
  const onDomUpdate = () => {
    attachDomainSegmented();
    syncDetailDepth();
    attachCarouselFlattener();
    if (!readySent) {
      const page = document.querySelector('.vl-standalone-page .vl-page');
      if (page && (page.querySelector('.vl-card, .vl-empty, .vl-carousel, .vl-load-error') || page.querySelector('.vl-toolbar'))) {
        sendReady();
      }
    }
  };

  const rootObserver = new MutationObserver(onDomUpdate);
  const startObserving = () => {
    if (!document.body) return;
    rootObserver.observe(document.body, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: ['class'],
    });
    onDomUpdate();
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startObserving, { once: true });
  } else {
    startObserving();
  }
  window.addEventListener('load', sendReady, { once: true });
  setTimeout(sendReady, 180);

  // 5. 拖拽窗口 vs 点击空白区域关闭的防误触保护
  let pointerStart = null;
  let suppressNextBlankClick = false;

  window.addEventListener('pointerdown', (event) => {
    if (event.button !== 0) return;
    pointerStart = {
      x: event.clientX,
      y: event.clientY,
      sx: window.screenX,
      sy: window.screenY,
    };
    suppressNextBlankClick = false;
  }, true);

  window.addEventListener('pointerup', (event) => {
    if (!pointerStart) return;
    const dx = Math.abs(event.clientX - pointerStart.x);
    const dy = Math.abs(event.clientY - pointerStart.y);
    const dsx = Math.abs(window.screenX - pointerStart.sx);
    const dsy = Math.abs(window.screenY - pointerStart.sy);
    if (dx > 4 || dy > 4 || dsx > 2 || dsy > 2) {
      suppressNextBlankClick = true;
    }
    pointerStart = null;
  }, true);

  document.addEventListener('click', (event) => {
    const target = event.target;
    if (!(target instanceof Element)) return;

    // 5a. 拖拽松手后拦截空白关闭点击
    if (suppressNextBlankClick) {
      suppressNextBlankClick = false;
      const isInteractive = Boolean(
        target.closest('.ui-dialog-contained-layer, .ui-dialog, [role="dialog"], .vl-menu, .vl-editor, button, a, input, select, textarea, [role="button"], [role="menuitem"], [data-vl-project]')
      );
      if (!isInteractive) {
        event.stopPropagation();
        event.preventDefault();
        return;
      }
    }

    // 5b. 独立展柜中点击「打开说明文档」改为行内展开摘要（灵枢主壳未挂载，避免误关闭详情）
    const docBtn = target.closest('.vl-standalone-page .vl-doc-excerpt');
    if (docBtn instanceof HTMLElement) {
      event.preventDefault();
      event.stopPropagation();
      const expanded = docBtn.classList.toggle('vl-sd-expanded');
      const action = docBtn.querySelector('.vl-doc-excerpt-action');
      if (action) {
        const textNodes = Array.from(action.childNodes).filter((node) => node.nodeType === Node.TEXT_NODE);
        const label = expanded ? '收起说明' : '展开说明';
        if (textNodes.length) {
          textNodes[textNodes.length - 1].textContent = label;
        }
      }
    }
  }, true);

  // 6. 沉浸浏览：低粘性、高顺滑鼠标滚轮 & 触摸板横向双指滑动（支持快速连拨飞越 + 尾段微惯性过滤）
  let wheelAccum = 0;
  let wheelLastTime = 0;
  let wheelLastFire = 0;
  let wheelLastAbs = 0;
  let wheelPeakAbs = 0;
  let wheelDir = 0;
  let wheelInInertiaTail = false;
  let wheelStepsInGesture = 0;

  const isOverlayOpen = () => Boolean(
    document.querySelector('.vl-standalone-page .ui-dialog-contained-layer, .vl-menu, .vl-editor, dialog[open], .vibe-popover-panel, .ui-select-menu')
  );

  const stepImmersiveCarousel = (dir) => {
    const stage = document.querySelector('.vl-standalone-page .vl-carousel-stage');
    if (!(stage instanceof HTMLElement)) return false;
    const ev = new KeyboardEvent('keydown', {
      key: dir > 0 ? 'ArrowRight' : 'ArrowLeft',
      bubbles: true,
      cancelable: true,
    });
    ev.__vibeWheelForwarded = true;
    stage.dispatchEvent(ev);
    return true;
  };

  window.addEventListener('wheel', (event) => {
    if (event.ctrlKey) return;
    const carousel = document.querySelector('.vl-standalone-page .vl-carousel');
    if (!(carousel instanceof HTMLElement) || isOverlayOpen()) return;

    const target = event.target;
    if (target instanceof Element && target.closest('.vl-menu, .vibe-popover-panel, .ui-dialog-contained-layer, input, textarea, select')) {
      return;
    }

    const scale = event.deltaMode === 1 ? 36 : (event.deltaMode === 2 ? 160 : 1);
    const dx = event.deltaX * scale;
    const dy = event.deltaY * scale;
    const ax = Math.abs(dx);
    const ay = Math.abs(dy);
    if (ax < 0.5 && ay < 0.5) return;

    // 阻止 WKWebView 水平回弹或手势误触发
    event.preventDefault();

    // 横向触摸板滑动优先，也支持鼠标滚轮上下滚动切卡
    const primary = ax >= ay * 0.65 ? dx : dy;
    const absDelta = Math.abs(primary);
    const dir = primary > 0 ? 1 : -1;
    const now = performance.now();
    const dt = now - wheelLastTime;

    if (dt > 130 || (wheelDir !== 0 && dir !== wheelDir && absDelta > 4)) {
      wheelAccum = 0;
      wheelPeakAbs = 0;
      wheelLastAbs = 0;
      wheelDir = dir;
      wheelInInertiaTail = false;
      wheelStepsInGesture = 0;
    }

    if (wheelInInertiaTail) {
      if (absDelta > wheelLastAbs + 8 && absDelta >= 14) {
        wheelInInertiaTail = false;
        wheelPeakAbs = absDelta;
        wheelAccum = 0;
      } else {
        wheelLastAbs = absDelta;
        wheelLastTime = now;
        return;
      }
    }

    if (
      wheelStepsInGesture > 0 &&
      absDelta < 10 &&
      absDelta <= wheelLastAbs + 1 &&
      wheelPeakAbs >= 12
    ) {
      wheelInInertiaTail = true;
      wheelLastAbs = absDelta;
      wheelLastTime = now;
      return;
    }

    wheelLastTime = now;
    wheelLastAbs = absDelta;
    wheelPeakAbs = Math.max(wheelPeakAbs, absDelta);
    wheelDir = dir;
    wheelAccum += primary;

    const stepThreshold = wheelStepsInGesture === 0 ? 26 : 54;
    const minInterval = absDelta >= 28 ? 55 : 78;
    if (Math.abs(wheelAccum) >= stepThreshold && now - wheelLastFire >= minInterval) {
      const stepDir = wheelAccum > 0 ? 1 : -1;
      stepImmersiveCarousel(stepDir);
      wheelAccum -= stepDir * stepThreshold;
      const maxCarry = stepThreshold * 0.65;
      if (Math.abs(wheelAccum) > maxCarry) {
        wheelAccum = Math.sign(wheelAccum) * maxCarry;
      }
      wheelLastFire = now;
      wheelStepsInGesture += 1;
    }
  }, { passive: false });

  // 7. 完整的键盘导航与 ESC 分级关闭：沉浸模式方向键兜底 + 菜单/详情/沉浸/关闭窗口
  window.addEventListener('keydown', (event) => {
    if (event.defaultPrevented) return;
    if (!document.querySelector('.vl-standalone-page')) return;

    // 沉浸模式下即使焦点落在工具栏，左右方向键仍可顺滑切卡
    if ((event.key === 'ArrowLeft' || event.key === 'ArrowRight') && !event.__vibeWheelForwarded) {
      const carousel = document.querySelector('.vl-standalone-page .vl-carousel');
      if (carousel && !isOverlayOpen()) {
        const target = event.target;
        const inInput = target instanceof HTMLElement && Boolean(target.closest('input, textarea, select, [contenteditable]'));
        if (!inInput && !(target instanceof Node && carousel.contains(target))) {
          event.preventDefault();
          event.stopImmediatePropagation();
          stepImmersiveCarousel(event.key === 'ArrowRight' ? 1 : -1);
          return;
        }
      }
    }

    if (event.key !== 'Escape') return;

    // 有下拉菜单、标签筛选、编辑器或原生 dialog 时，交由原有逻辑处理
    if (document.querySelector('.vl-menu, .vl-editor, dialog[open], .vibe-popover-panel, .ui-select-menu')) {
      return;
    }

    // 详情页打开时：优先点击关闭按钮以播放完整退场动画
    const detailLayer = document.querySelector('.vl-standalone-page .ui-dialog-contained-layer');
    if (detailLayer) {
      if (!detailLayer.classList.contains('vl-detail-layer-closing')) {
        const closeBtn = detailLayer.querySelector('.vl-detail-close-button');
        if (closeBtn instanceof HTMLElement) {
          event.preventDefault();
          event.stopImmediatePropagation();
          closeBtn.click();
        }
      }
      return;
    }

    // 沉浸轮播视图交由 VibeCarousel 自己退回网格
    if (document.querySelector('.vl-standalone-page .vl-carousel')) {
      return;
    }

    // 主网格视图下按 Esc：显式关闭展柜弹窗
    event.preventDefault();
    event.stopImmediatePropagation();
    postNative('vibeDismiss', 'escape');
  }, true);
})();
