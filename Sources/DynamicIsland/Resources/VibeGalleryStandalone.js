(() => {
  if (window.__vibeStandaloneEnhanced) return;
  window.__vibeStandaloneEnhanced = true;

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

  // 4. 监听 DOM 变化，自动绑定分段滑块、详情景深和首屏就绪
  const onDomUpdate = () => {
    attachDomainSegmented();
    syncDetailDepth();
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

  // 6. 完整的 ESC 键分级关闭：弹出菜单/编辑器 -> 详情页（带退场动画）-> 沉浸模式 -> 关闭展柜窗口
  window.addEventListener('keydown', (event) => {
    if (event.key !== 'Escape' || event.defaultPrevented) return;
    if (!document.querySelector('.vl-standalone-page')) return;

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

    // 主网格视图下按 Esc：直接平滑关闭整个展柜弹窗
    event.preventDefault();
    event.stopImmediatePropagation();
    postNative('vibeDismiss', 'dismiss');
  }, true);
})();
