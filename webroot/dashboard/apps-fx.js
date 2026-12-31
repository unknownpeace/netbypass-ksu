/* Visual enhancer for Apps tab: mode flow diagram, quick RU banks bypass preset & Rules shortcut */
(function initAppsFX() {
  const heroEl = $("afxHeroCard");
  const pillEl = $("afxStatePill");
  const targetNodeEl = $("afxTargetNode");
  const ruBanksBtn = $("afxRuBanksBtn");
  const goRulesBtn = $("afxGoRulesBtn");
  if (!heroEl && !ruBanksBtn) return;

  const RU_BANK_RE = /^(ru\.sberbank|ru\.nspk\.|com\.idamob\.tinkoff|ru\.tbank|ru\.alfabank|ru\.vtb|ru\.gazprombank|ru\.sovcombank|ru\.psbank|ru\.raiffeisen|ru\.gosuslugi|ru\.fns\.|ru\.ozon\.fintech|ru\.open\.|ru\.rosselkhoz|com\.bifit|ru\.mkb|ru\.uralsib|ru\.rosbank|ru\.pochtabank|ru\.mts\.bank)/i;

  function sync() {
    const mode = state?.afDraftMode || "off";
    const cnt = state?.afDraftSet ? state.afDraftSet.size : 0;
    heroEl?.classList.remove("afx-exclude", "afx-include");
    if (mode === "exclude") heroEl?.classList.add("afx-exclude");
    if (mode === "include") heroEl?.classList.add("afx-include");

    if (pillEl) {
      if (mode === "exclude") {
        pillEl.textContent = `В обход · ${cnt}`;
        pillEl.className = "badge badge-warn mono";
      } else if (mode === "include") {
        pillEl.textContent = `Только · ${cnt}`;
        pillEl.className = "badge badge-ok mono";
      } else {
        pillEl.textContent = "Все через TUN";
        pillEl.className = "badge badge-muted mono";
      }
    }
    if (targetNodeEl) {
      const span = targetNodeEl.querySelector("span");
      if (span) {
        span.textContent = mode === "exclude" ? "DIRECT (мимо)" : (mode === "include" ? "Только выбранные" : "MetaTun");
      }
    }
  }

  if (ruBanksBtn) {
    ruBanksBtn.addEventListener("click", async () => {
      vib();
      if (!state.afAppsLoaded && typeof loadInstalledApps === "function") {
        ruBanksBtn.disabled = true;
        try {
          await loadInstalledApps(false);
        } finally {
          ruBanksBtn.disabled = false;
        }
      }
      const list = Array.isArray(state.afApps) ? state.afApps : [];
      const found = list.filter((a) => RU_BANK_RE.test(a?.pkg || ""));
      if (!found.length) {
        showToast("Банковские приложения РФ не найдены", "warn");
        return;
      }
      state.afDraftMode = "exclude";
      for (const a of found) state.afDraftSet.add(a.pkg);
      if (typeof syncAfControls === "function") syncAfControls();
      sync();
      showToast(`Отмечено в обход: ${found.length} (нажмите «Применить»)`, "ok");
    });
  }

  if (goRulesBtn) {
    goRulesBtn.addEventListener("click", () => {
      vib();
      if (typeof switchSubtab === "function") switchSubtab("rules");
      const appsModeBtn = document.querySelector('#gePickerModeSeg button[data-ge-mode="apps"]');
      if (appsModeBtn) appsModeBtn.click();
    });
  }

  const modeSeg = $("afModeSeg");
  if (modeSeg) {
    modeSeg.addEventListener("click", () => setTimeout(sync, 20));
  }
  const cntBadge = $("afCountBadge");
  if (cntBadge) {
    new MutationObserver(sync).observe(cntBadge, { childList: true, characterData: true, subtree: true });
  }
  document.querySelectorAll('#tab-network .subtab[data-subtab="apps"]').forEach((b) => {
    b.addEventListener("click", () => setTimeout(sync, 50));
  });
  sync();
})();
