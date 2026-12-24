import type { ElmPorts, InPort } from '../types/elm';

type HomePorts = ElmPorts & { readonly homeSectionChanged?: InPort<string> };

const READING_BAND_RATIO = 0.34;
const TOP_SNAP_PX = 8;
const BOTTOM_SNAP_PX = 24;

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

function initHeroMorphLayout(): void {
  const margin = 8;
  const alphaThreshold = 24;

  type Mask = {
    readonly pixels: Uint8Array;
    readonly width: number;
    readonly height: number;
  };

  type Point = { readonly x: number; readonly y: number };

  let frame = 0;
  let lastPointer: Point | null = null;
  const masks = new Map<HTMLElement, Mask>();
  const modelHits = new Set<HTMLElement>();
  const hovered = new Set<HTMLElement>();
  const focused = new Set<HTMLElement>();

  const roots = (): HTMLElement[] => Array.from(document.querySelectorAll<HTMLElement>('.hero-morph'));
  const canvasFor = (root: HTMLElement): HTMLCanvasElement | null => root.querySelector('canvas');
  const triggerForRoot = (root: HTMLElement): HTMLElement | null => {
    const name = root.dataset.morph;
    return name ? document.querySelector<HTMLElement>(`[data-morph-trigger="${name}"]`) : null;
  };

  const pointInRect = (point: Point, rect: DOMRect): boolean =>
    rect.width > 0 &&
    rect.height > 0 &&
    point.x >= rect.left &&
    point.x <= rect.right &&
    point.y >= rect.top &&
    point.y <= rect.bottom;

  const rootForTarget = (target: EventTarget | null): HTMLElement | null => {
    if (!(target instanceof Element)) return null;
    const direct = target.closest<HTMLElement>('.hero-morph');
    if (direct) return direct;
    const trigger = target.closest<HTMLElement>('[data-morph-trigger]');
    const name = trigger?.dataset.morphTrigger;
    return name ? document.querySelector<HTMLElement>(`.hero-morph-${name}`) : null;
  };

  const dispatchHover = (root: HTMLElement, pointerHit: boolean): void => {
    const next = pointerHit || focused.has(root);
    if (next === hovered.has(root)) return;
    if (next) hovered.add(root);
    else hovered.delete(root);
    root.dispatchEvent(new CustomEvent('hero-morph-hover', { detail: { hovered: next } }));
  };

  const setModelHit = (root: HTMLElement, next: boolean): void => {
    if (next === modelHits.has(root)) return;
    if (next) modelHits.add(root);
    else modelHits.delete(root);
    if (!next) root.dispatchEvent(new CustomEvent('hero-morph-pointer-leave'));
  };

  const readMask = (root: HTMLElement): void => {
    const canvas = canvasFor(root);
    if (!canvas) return;
    const gl = canvas.getContext('webgl');
    if (!gl || gl.isContextLost() || canvas.width === 0 || canvas.height === 0) return;
    const pixels = new Uint8Array(canvas.width * canvas.height * 4);
    try {
      gl.readPixels(0, 0, canvas.width, canvas.height, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
      masks.set(root, { pixels, width: canvas.width, height: canvas.height });
    } catch {
      masks.delete(root);
    }
  };

  const alphaHit = (root: HTMLElement, pointer: Point): boolean => {
    const canvas = canvasFor(root);
    const mask = masks.get(root);
    if (!canvas || !mask) return false;
    const rect = canvas.getBoundingClientRect();
    if (!pointInRect(pointer, rect)) return false;
    if (Number(getComputedStyle(canvas).opacity) <= 0.08) return false;
    const x = Math.max(0, Math.min(mask.width - 1, Math.floor(((pointer.x - rect.left) / rect.width) * mask.width)));
    const y = Math.max(
      0,
      Math.min(mask.height - 1, Math.floor((1 - (pointer.y - rect.top) / rect.height) * mask.height)),
    );
    return (mask.pixels[(y * mask.width + x) * 4 + 3] ?? 0) > alphaThreshold;
  };

  const wordHit = (root: HTMLElement, pointer: Point): boolean => {
    const trigger = triggerForRoot(root);
    if (trigger) return pointInRect(pointer, trigger.getBoundingClientRect());
    const word = root.querySelector<HTMLElement>('.hero-morph-word');
    if (!word || Number(getComputedStyle(word).opacity) <= 0.08) return false;
    return pointInRect(pointer, word.getBoundingClientRect());
  };

  const currentPointerHit = (root: HTMLElement): boolean =>
    lastPointer ? alphaHit(root, lastPointer) || wordHit(root, lastPointer) : false;

  const emitPointer = (root: HTMLElement, pointer: Point): void => {
    const canvas = canvasFor(root);
    if (!canvas) return;
    const rect = canvas.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    root.dispatchEvent(
      new CustomEvent('hero-morph-pointer', {
        detail: {
          x: (pointer.x - rect.left) / rect.width,
          y: (pointer.y - rect.top) / rect.height,
        },
      }),
    );
  };

  const updateHits = (emit = false): void => {
    if (!lastPointer) return;
    const pointer = lastPointer;
    roots().forEach((root) => {
      const modelHit = alphaHit(root, pointer);
      setModelHit(root, modelHit);
      dispatchHover(root, modelHit || wordHit(root, pointer));
      if (emit && modelHit) emitPointer(root, pointer);
    });
  };

  const position = (root: HTMLElement, progress: number): void => {
    const canvas = canvasFor(root);
    const stage = document.getElementById('dither-stage');
    if (!canvas || !stage) return;
    const rootRect = root.getBoundingClientRect();
    const stageRect = stage.getBoundingClientRect();
    const width = canvas.offsetWidth;
    const rootCenter = rootRect.left + rootRect.width / 2;
    const baseLeft = rootCenter - width / 2;
    const centeredLeft = baseLeft + (root.dataset.morph === "softy" ? 52 : 0);
    const minLeft = stageRect.left + margin;
    const maxLeft = Math.max(minLeft, stageRect.right - width - margin);
    const nextLeft = Math.min(Math.max(centeredLeft, minLeft), maxLeft);
    root.style.setProperty('--morph-shift-x', `${(nextLeft - baseLeft) * progress}px`);
  };

  const positionAll = (): boolean => {
    let animating = false;
    roots().forEach((root) => {
      const progress = Number(root.dataset.morphProgress ?? 0);
      const state = root.dataset.morphState;
      position(root, progress);
      if (state === 'active' || state === 'returning') {
        animating = true;
        readMask(root);
      } else if (state === 'loading') {
        animating = true;
      } else {
        masks.delete(root);
        setModelHit(root, false);
      }
    });
    return animating;
  };

  const schedule = (): void => {
    if (frame) return;
    frame = requestAnimationFrame(() => {
      frame = 0;
      if (positionAll()) schedule();
    });
  };

  const clearHits = (): void => {
    lastPointer = null;
    roots().forEach((root) => {
      setModelHit(root, false);
      dispatchHover(root, false);
    });
  };

  const revalidate = (): void => {
    updateHits();
    schedule();
  };

  document.addEventListener(
    'pointermove',
    (event) => {
      if (event.pointerType === 'touch') return;
      lastPointer = { x: event.clientX, y: event.clientY };
      updateHits(true);
      schedule();
    },
    { passive: true },
  );
  document.addEventListener('mouseleave', clearHits);
  window.addEventListener('blur', clearHits);
  document.addEventListener('focusin', (event) => {
    const root = rootForTarget(event.target);
    if (!root) return;
    focused.add(root);
    dispatchHover(root, currentPointerHit(root));
    schedule();
  });
  document.addEventListener('focusout', (event) => {
    const root = rootForTarget(event.target);
    if (!root || (event.relatedTarget && rootForTarget(event.relatedTarget) === root)) return;
    focused.delete(root);
    dispatchHover(root, currentPointerHit(root));
  });
  document.addEventListener('scroll', revalidate, true);
  window.addEventListener('resize', revalidate, { passive: true });
  document.fonts?.ready?.then(schedule);
  schedule();
}

function initWebGLContextReaper(): void {
  const pending = new Set<HTMLCanvasElement>();
  let scheduled = false;

  const collectCanvases = (node: Node): void => {
    if (node instanceof HTMLCanvasElement) {
      pending.add(node);
    } else if (node instanceof Element) {
      if (node.tagName === 'GRAINIENT-BG') return;
      for (const canvas of node.querySelectorAll('canvas')) {
        pending.add(canvas);
      }
    }
  };

  const flush = (): void => {
    scheduled = false;
    for (const canvas of pending) {
      if (canvas.isConnected) continue;
      if (canvas.parentElement?.tagName === 'GRAINIENT-BG') continue;
      try {
        const gl = canvas.getContext('webgl');
        if (gl && !gl.isContextLost()) {
          gl.getExtension('WEBGL_lose_context')?.loseContext();
        }
      } catch {
        // Ignore canvases that do not hold a WebGL context
      }
    }
    pending.clear();
  };

  const observer = new MutationObserver((records) => {
    for (const record of records) {
      for (const node of record.removedNodes) {
        collectCanvases(node);
      }
    }
    if (pending.size > 0 && !scheduled) {
      scheduled = true;
      queueMicrotask(flush);
    }
  });

  observer.observe(document.body, { childList: true, subtree: true });
}

export function initHomeCraft(ports?: ElmPorts): void {
  const homePorts: HomePorts | undefined = ports;
  initWebGLContextReaper();
  initHomeScrollSpy(homePorts);
  initHeroMorphLayout();
}
