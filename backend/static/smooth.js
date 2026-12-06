// Défilement fluide à la molette et sur les liens d'ancre (spec 029, FR-2907). Local, sans dépendance, rien
// d'envoyé ni de stocké. Fait glisser la vraie position de la page : animations au défilement et éléments
// collants inchangés. Tactile, clavier, barre de défilement, zoom et mouvement réduit restent natifs.
(() => {
  // Part de l'écart restant parcourue en 1/60 s : plus haut = plus vif, plus bas = plus glissé.
  const EASE = 0.1;
  const root = document.documentElement;
  const reduce = matchMedia("(prefers-reduced-motion: reduce)");
  let target = 0, current = 0, written = 0, frame = 0, last = 0;

  root.classList.add("js-smooth"); // coupe `scroll-behavior: smooth`, qui lisserait chaque pas une 2e fois
  const max = () => root.scrollHeight - innerHeight;
  const clamp = (y) => Math.max(0, Math.min(y, max()));

  const stop = () => { cancelAnimationFrame(frame); frame = 0; };
  const step = (now) => {
    // Défilement venu d'ailleurs (clavier, barre, recherche) : on le laisse faire.
    if (Math.abs(scrollY - written) > 2) return stop();
    const dt = Math.min(now - last, 64) / 1000;
    last = now;
    target = clamp(target); // hauteur de page changée en route (polices, images)
    current += (target - current) * (1 - Math.pow(1 - EASE, dt * 60));
    if (Math.abs(target - current) < 0.5) current = target;
    scrollTo(0, current);
    written = scrollY;
    frame = current === target ? 0 : requestAnimationFrame(step);
  };
  const go = (y) => {
    if (!frame) { current = written = scrollY; last = performance.now(); frame = requestAnimationFrame(step); }
    target = clamp(y);
  };

  // Élément intérieur qui peut encore défiler dans ce sens : il garde la molette.
  const inner = (node, dy) => {
    for (; node instanceof Element && node !== document.body; node = node.parentElement) {
      const { overflowY } = getComputedStyle(node);
      if ((overflowY === "auto" || overflowY === "scroll") && node.scrollHeight > node.clientHeight &&
          (dy < 0 ? node.scrollTop > 0 : node.scrollTop + node.clientHeight < node.scrollHeight)) return true;
    }
    return false;
  };

  addEventListener("wheel", (e) => {
    if (reduce.matches || e.ctrlKey || e.defaultPrevented || Math.abs(e.deltaX) > Math.abs(e.deltaY)) return;
    if (inner(e.target, e.deltaY)) return;
    e.preventDefault();
    const unit = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? innerHeight : 1;
    go((frame ? target : scrollY) + e.deltaY * unit);
  }, { passive: false });

  addEventListener("click", (e) => {
    const link = e.target instanceof Element && e.target.closest("a[href*='#']");
    if (!link || link.matches(".skip") || e.button || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    const url = new URL(link.href);
    if (url.origin !== location.origin || url.pathname !== location.pathname || !url.hash) return;
    const el = document.getElementById(decodeURIComponent(url.hash.slice(1)));
    if (!el) return;
    e.preventDefault();
    history.pushState(null, "", url.hash);
    const offset = (parseFloat(getComputedStyle(root).scrollPaddingTop) || 0) +
      (parseFloat(getComputedStyle(el).scrollMarginTop) || 0);
    const y = el.getBoundingClientRect().top + scrollY - offset;
    if (reduce.matches) scrollTo(0, clamp(y)); else go(y);
  });
})();
