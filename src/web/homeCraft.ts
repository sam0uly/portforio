import type { ElmPorts, InPort } from '../types/elm';

type HomePorts = ElmPorts & { readonly homeSectionChanged?: InPort<string> };

const GLIDE_RATE = 18;
const SETTLE_EPS = 0.12;
const READING_BAND_RATIO = 0.34;
const TOP_SNAP_PX = 8;
const BOTTOM_SNAP_PX = 24;

function initContactBentoPill(reducedMotionQuery: MediaQueryList): void {
  let boundPill: HTMLElement | null = null;
  let activeItem: HTMLElement | null = null;
  let inGrid = false;
  let hasPosition = false;
  let pointerInsideGrid = false;
  let curX = 0;
  let curY = 0;
  let curW = 0;
  let curH = 0;
  let targetX = 0;
  let targetY = 0;
  let targetW = 0;
  let targetH = 0;
  let raf = 0;
  let lastTime = 0;

  const stop = (): void => {
    if (raf) {
      cancelAnimationFrame(raf);
      raf = 0;
    }
    lastTime = 0;
  };

  const resetBinding = (): void => {
    stop();
    boundPill = null;
    activeItem = null;
    inGrid = false;
    hasPosition = false;
    pointerInsideGrid = false;
  };

  const paint = (pill: HTMLElement): void => {
    pill.style.transform = `translate3d(${curX.toFixed(2)}px, ${curY.toFixed(2)}px, 0)`;
    pill.style.width = `${curW.toFixed(2)}px`;
    pill.style.height = `${curH.toFixed(2)}px`;
  };

  const hidePill = (): void => {
    inGrid = false;
    activeItem = null;
    if (boundPill) {
      boundPill.style.opacity = '0';
    }
  };

  const step = (now: number): void => {
    if (!boundPill || !boundPill.isConnected) {
      resetBinding();
      return;
    }

    if (activeItem && activeItem.isConnected) {
      targetX = activeItem.offsetLeft;
      targetY = activeItem.offsetTop;
      targetW = activeItem.offsetWidth;
      targetH = activeItem.offsetHeight;
    }

    const dt = lastTime ? Math.min(0.032, Math.max(0.001, (now - lastTime) / 1000)) : 1 / 60;
    lastTime = now;

    const alpha = 1 - Math.exp(-GLIDE_RATE * dt);
    curX += (targetX - curX) * alpha;
    curY += (targetY - curY) * alpha;
    curW += (targetW - curW) * alpha;
    curH += (targetH - curH) * alpha;

    if (
      Math.abs(targetX - curX) < SETTLE_EPS &&
      Math.abs(targetY - curY) < SETTLE_EPS &&
      Math.abs(targetW - curW) < SETTLE_EPS &&
      Math.abs(targetH - curH) < SETTLE_EPS
    ) {
      curX = targetX;
      curY = targetY;
      curW = targetW;
      curH = targetH;
      paint(boundPill);
      raf = 0;
      lastTime = 0;
      return;
    }

    paint(boundPill);
    raf = requestAnimationFrame(step);
  };

  const startLoop = (): void => {
    if (raf) return;
    lastTime = 0;
    raf = requestAnimationFrame(step);
  };

  const activateItem = (item: HTMLElement): void => {
    const grid = item.closest<HTMLElement>('[data-contact-grid]');
    const pill = grid?.querySelector<HTMLElement>('#contact-slide-pill') ?? null;
    if (!grid || !pill) return;

    if (pill !== boundPill) {
      stop();
      boundPill = pill;
      inGrid = false;
      hasPosition = false;
      activeItem = null;
      pointerInsideGrid = false;
    }

    if (inGrid && item === activeItem) return;

    const accent = item.dataset['pillAccent'] ?? 'tab';
    pill.dataset['accent'] = accent;

    const nextX = item.offsetLeft;
    const nextY = item.offsetTop;
    const nextW = item.offsetWidth;
    const nextH = item.offsetHeight;
    const shouldSnap = reducedMotionQuery.matches || !inGrid || !hasPosition;

    inGrid = true;
    hasPosition = true;
    activeItem = item;
    targetX = nextX;
    targetY = nextY;
    targetW = nextW;
    targetH = nextH;

    if (shouldSnap) {
      stop();
      curX = nextX;
      curY = nextY;
      curW = nextW;
      curH = nextH;
      paint(pill);
      pill.style.opacity = '1';
      return;
    }

    pill.style.opacity = '1';
    startLoop();
  };

  const getGridOnLeave = (target: EventTarget | null, related: EventTarget | null): HTMLElement | null => {
    if (!inGrid || !boundPill) return null;
    const grid = boundPill.closest<HTMLElement>('[data-contact-grid]');
    if (!grid || !grid.isConnected) {
      resetBinding();
      return null;
    }
    const targetNode = target instanceof Node ? target : null;
    if (!targetNode || !grid.contains(targetNode)) return null;
    const relatedNode = related instanceof Node ? related : null;
    if (relatedNode && grid.contains(relatedNode)) return null;
    return grid;
  };

  document.addEventListener('pointerover', (e: PointerEvent) => {
    if (e.pointerType === 'touch') return;
    const item = e.target instanceof Element ? e.target.closest<HTMLElement>('[data-contact-item]') : null;
    if (!item) return;
    activateItem(item);
    pointerInsideGrid = true;
  });

  document.addEventListener('pointerout', (e: PointerEvent) => {
    if (e.pointerType === 'touch') return;
    const grid = getGridOnLeave(e.target, e.relatedTarget);
    if (!grid) return;

    pointerInsideGrid = false;
    const focused = grid.querySelector<HTMLElement>('[data-contact-item]:focus-visible');
    if (focused) {
      activateItem(focused);
      return;
    }
    hidePill();
  });

  document.addEventListener('focusin', (e: FocusEvent) => {
    const item = e.target instanceof Element ? e.target.closest<HTMLElement>('[data-contact-item]') : null;
    if (!item || !item.matches(':focus-visible')) return;
    activateItem(item);
  });

  document.addEventListener('focusout', (e: FocusEvent) => {
    const grid = getGridOnLeave(e.target, e.relatedTarget);
    if (!grid) return;

    if (pointerInsideGrid) {
      const hovered = grid.querySelector<HTMLElement>('[data-contact-item]:hover');
      if (hovered) {
        activateItem(hovered);
        return;
      }
    }
    hidePill();
  });
}

function initHomeScrollSpy(ports?: HomePorts): void {
  let boundStage: HTMLElement | null = null;
  let boundMain: HTMLElement | null = null;
  let observedRoot: Node | null = null;
  let lastSectionId = '';
  let measureRaf = 0;

  const resolveActiveSection = (stageEl: HTMLElement, homeRoot: HTMLElement): string => {
    if (stageEl.clientHeight <= 0) return '';

    const sectionEls = homeRoot.querySelectorAll<HTMLElement>('[data-home-section]');
    const sections: { readonly id: string; readonly top: number }[] = [];
    for (const el of sectionEls) {
      const id = el.dataset['homeSection']?.trim() || el.id.trim();
      if (id) {
        sections.push({ id, top: el.getBoundingClientRect().top });
      }
    }

    const first = sections[0];
    const last = sections[sections.length - 1];
    if (!first || !last) return '';

    const scrollTop = stageEl.scrollTop;
    const maxScroll = Math.max(0, stageEl.scrollHeight - stageEl.clientHeight);
    if (scrollTop <= TOP_SNAP_PX) return first.id;
    if (maxScroll > TOP_SNAP_PX && scrollTop >= maxScroll - BOTTOM_SNAP_PX) return last.id;

    const bandY = stageEl.getBoundingClientRect().top + stageEl.clientHeight * READING_BAND_RATIO;
    let activeId = first.id;
    for (const section of sections) {
      if (section.top <= bandY) {
        activeId = section.id;
      } else {
        break;
      }
    }
    return activeId;
  };

  const onScroll = (): void => {
    measure();
  };

  const scheduleMeasure = (): void => {
    if (measureRaf) return;
    measureRaf = requestAnimationFrame(() => {
      measureRaf = 0;
      measure();
    });
  };

  const ro = new ResizeObserver(scheduleMeasure);
  const mo = new MutationObserver(scheduleMeasure);

  const ensureDomBindings = (): void => {
    const stageEl = document.getElementById('dither-stage');
    if (stageEl !== boundStage) {
      if (boundStage) {
        boundStage.removeEventListener('scroll', onScroll);
        ro.unobserve(boundStage);
      }
      boundStage = stageEl;
      if (boundStage) {
        boundStage.addEventListener('scroll', onScroll, { passive: true });
        ro.observe(boundStage);
      }
    }

    const mainEl = document.getElementById('main-content');
    if (mainEl !== boundMain) {
      if (boundMain) {
        ro.unobserve(boundMain);
      }
      boundMain = mainEl;
      if (boundMain) {
        ro.observe(boundMain);
      }
    }

    const nextObserveRoot: Node | null =
      boundMain && boundMain.isConnected ? boundMain : document.body;
    if (nextObserveRoot && nextObserveRoot !== observedRoot) {
      mo.disconnect();
      mo.observe(nextObserveRoot, { childList: true, subtree: true });
      observedRoot = nextObserveRoot;
    }
  };

  const measure = (): void => {
    ensureDomBindings();
    if (!boundStage || !boundStage.isConnected) {
      lastSectionId = '';
      return;
    }

    const homeRoot = boundStage.querySelector<HTMLElement>('[data-home-root]');
    if (!homeRoot) {
      lastSectionId = '';
      return;
    }

    const nextId = resolveActiveSection(boundStage, homeRoot);
    if (!nextId || nextId === lastSectionId) return;

    lastSectionId = nextId;
    ports?.homeSectionChanged?.send(nextId);
  };

  window.addEventListener('resize', scheduleMeasure, { passive: true });
  document.fonts?.ready?.then(scheduleMeasure);
  measure();
}

export function initHomeCraft(reducedMotionQuery: MediaQueryList, ports?: ElmPorts): void {
  const homePorts: HomePorts | undefined = ports;
  initContactBentoPill(reducedMotionQuery);
  initHomeScrollSpy(homePorts);
}
