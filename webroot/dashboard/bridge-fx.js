/* Visual enhancer for Bridge tab: syncs hero card glow & status pill with lpCard toggle */
(function initBridgeFX() {
  const heroEl = $("bfxHeroCard");
  const pillEl = $("bfxStatePill");
  const lpCard = $("lpCard");
  if (!heroEl && !pillEl) return;

  function sync() {
    const on = lpCard?.getAttribute("aria-checked") === "true";
    if (heroEl) heroEl.classList.toggle("bfx-on", on);
    if (pillEl) {
      pillEl.textContent = on ? "SOCKS5 · Активен" : "Выключен";
      pillEl.className = `badge mono ${on ? "badge-ok" : "badge-muted"}`;
    }
  }

  if (lpCard) {
    new MutationObserver(sync).observe(lpCard, { attributes: true, attributeFilter: ["aria-checked"] });
  }
  sync();
})();
