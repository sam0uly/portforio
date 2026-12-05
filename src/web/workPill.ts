const GLIDE_RATE = 18;
const SETTLE_EPS = 0.12;

export function initWorkPill(reducedMotionQuery: MediaQueryList): void {
  let boundPill: HTMLElement | null = null;
  let activeItem: HTMLElement | null = null;
  let inList = false;
  let hasPosition = false;
  let curY = 0;
  let curH = 0;
  let targetY = 0;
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
    inList = false;
    hasPosition = false;
  };

  const paint = (pill: HTMLElement): void => {
    pill.style.transform = `translate3d(0, ${curY.toFixed(2)}px, 0)`;
    pill.style.height = `${curH.toFixed(2)}px`;
  };

  const step = (now: number): void => {
    if (!boundPill || !boundPill.isConnected) {
      resetBinding();
      return;
    }

    if (activeItem && activeItem.isConnected && activeItem.dataset['open'] !== 'true') {
      targetY = activeItem.offsetTop;
      targetH = activeItem.offsetHeight;
    }

    const dt = lastTime ? Math.min(0.032, Math.max(0.001, (now - lastTime) / 1000)) : 1 / 60;
    lastTime = now;

    const alpha = 1 - Math.exp(-GLIDE_RATE * dt);
    curY += (targetY - curY) * alpha;
    curH += (targetH - curH) * alpha;

    if (Math.abs(targetY - curY) < SETTLE_EPS && Math.abs(targetH - curH) < SETTLE_EPS) {
      curY = targetY;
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

  document.addEventListener('pointerover', (e: PointerEvent) => {
    if (e.pointerType === 'touch') return;
    const item = e.target instanceof Element ? e.target.closest<HTMLElement>('[data-work-item]') : null;
    const list = item?.closest<HTMLElement>('[data-work-list]') ?? null;
    const pill = list?.querySelector<HTMLElement>('#work-slide-pill') ?? null;
    if (!item || !list || !pill) return;

    if (pill !== boundPill) {
      stop();
      boundPill = pill;
      inList = false;
      hasPosition = false;
      activeItem = null;
    }

    if (inList && item === activeItem) return;

    if (item.dataset['open'] === 'true') {
      inList = true;
      activeItem = null;
      pill.style.opacity = '0';
      return;
    }

    const nextTop = item.offsetTop;
    const nextHeight = item.offsetHeight;
    const shouldSnap = reducedMotionQuery.matches || !inList || !hasPosition;

    inList = true;
    hasPosition = true;
    activeItem = item;
    targetY = nextTop;
    targetH = nextHeight;

    if (shouldSnap) {
      stop();
      curY = nextTop;
      curH = nextHeight;
      paint(pill);
      pill.style.opacity = '1';
      return;
    }

    pill.style.opacity = '1';
    startLoop();
  });

  document.addEventListener('pointerout', (e: PointerEvent) => {
    if (!inList || !boundPill) return;
    const list = boundPill.closest<HTMLElement>('[data-work-list]');
    if (!list || !list.isConnected) {
      resetBinding();
      return;
    }

    const target = e.target instanceof Node ? e.target : null;
    if (!target || !list.contains(target)) return;

    const related = e.relatedTarget instanceof Node ? e.relatedTarget : null;
    if (related && list.contains(related)) return;

    inList = false;
    activeItem = null;
    boundPill.style.opacity = '0';
  });

  document.addEventListener('click', (e: MouseEvent) => {
    const target = e.target instanceof Element ? e.target : null;
    if (!target || target.closest('a')) return;

    const item = target.closest<HTMLElement>('[data-work-item]');
    if (!item) return;

    const list = item.closest<HTMLElement>('[data-work-list]');
    const pill = list?.querySelector<HTMLElement>('#work-slide-pill') ?? null;
    if (!pill) return;

    activeItem = null;
    pill.style.opacity = '0';
  });
}
