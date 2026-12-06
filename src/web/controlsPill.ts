export function initControlsPill(reducedMotionQuery: MediaQueryList): void {
  const activeBars = new WeakSet<HTMLElement>();

  const movePill = (bar: HTMLElement, item: HTMLElement, snap: boolean): void => {
    const pill = bar.querySelector<HTMLElement>('[data-controls-pill]');
    if (!pill) return;

    const left = item.offsetLeft;
    const width = item.offsetWidth;

    if (snap || reducedMotionQuery.matches) {
      pill.style.transition = 'none';
      pill.style.transform = `translate3d(${left}px, 0, 0)`;
      pill.style.width = `${width}px`;
      void pill.offsetWidth;
      pill.style.transition = '';
    } else {
      pill.style.transform = `translate3d(${left}px, 0, 0)`;
      pill.style.width = `${width}px`;
    }

    pill.style.opacity = '1';
    activeBars.add(bar);
  };

  const hidePill = (bar: HTMLElement): void => {
    const pill = bar.querySelector<HTMLElement>('[data-controls-pill]');
    if (pill) {
      pill.style.opacity = '0';
    }
    activeBars.delete(bar);
  };

  document.addEventListener('pointerover', (e: PointerEvent) => {
    if (e.pointerType === 'touch') return;
    const target = e.target instanceof Element ? e.target : null;
    const item = target?.closest<HTMLElement>('[data-controls-item]') ?? null;
    const bar = item?.closest<HTMLElement>('[data-controls-bar]') ?? null;
    if (!item || !bar) return;

    movePill(bar, item, !activeBars.has(bar));
  });

  document.addEventListener('pointerout', (e: PointerEvent) => {
    const target = e.target instanceof Element ? e.target : null;
    const bar = target?.closest<HTMLElement>('[data-controls-bar]') ?? null;
    if (!bar) return;

    const related = e.relatedTarget instanceof Node ? e.relatedTarget : null;
    if (related && bar.contains(related)) return;

    hidePill(bar);
  });

  document.addEventListener('focusin', (e: FocusEvent) => {
    const target = e.target instanceof Element ? e.target : null;
    const item = target?.closest<HTMLElement>('[data-controls-item]') ?? null;
    const bar = item?.closest<HTMLElement>('[data-controls-bar]') ?? null;
    if (!item || !bar) return;

    if (item.matches(':focus-visible')) {
      movePill(bar, item, !activeBars.has(bar));
    }
  });

  document.addEventListener('focusout', (e: FocusEvent) => {
    const target = e.target instanceof Element ? e.target : null;
    const bar = target?.closest<HTMLElement>('[data-controls-bar]') ?? null;
    if (!bar) return;

    const related = e.relatedTarget instanceof Node ? e.relatedTarget : null;
    if (related && bar.contains(related)) return;
    if (bar.matches(':hover')) return;

    hidePill(bar);
  });
}
