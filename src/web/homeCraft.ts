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

export function initHomeCraft(ports?: ElmPorts): void {
  const homePorts: HomePorts | undefined = ports;
  initHomeScrollSpy(homePorts);
}
