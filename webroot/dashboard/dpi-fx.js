/* Visual enhancer for DPI tab: custom SVG packet-flow diagram, live engine pills & SVG category chips */
(function initDpiFX() {
  const heroEl = $("dfxHeroCard");
  const flowEl = $("dfxFlow");
  const statePillEl = $("dfxStatePill");
  const voicePillEl = $("dfxVoicePill");
  const quicPillEl = $("dfxQuicPill");
  const netPillEl = $("dfxNetPill");
  if (!heroEl && !flowEl) return;

  const CHIP_SVGS = {
    yt: window.DashIcons?.SVGS?.youtube || "",
    dc: window.DashIcons?.SVGS?.discord || "",
    cf: window.DashIcons?.SVGS?.cloudflare || "",
    he: `<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><rect x="3" y="4" width="18" height="6" rx="1.5"/><rect x="3" y="14" width="18" height="6" rx="1.5"/><circle cx="7" cy="7" r="1" fill="currentColor" stroke="none"/><circle cx="7" cy="17" r="1" fill="currentColor" stroke="none"/></svg>`,
    aws: `<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z"/></svg>`,
    do: `<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="8"/><path d="M12 4v16M4 12h16"/></svg>`,
    cdn: `<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="13 2 3 14 12 14 11 22 21 10 12 10 13 2"/></svg>`,
    other: `<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><ellipse cx="12" cy="5" rx="8" ry="3"/><path d="M4 5v14c0 1.66 3.58 3 8 3s8-1.34 8-3V5"/><path d="M4 12c0 1.66 3.58 3 8 3s8-1.34 8-3"/></svg>`
  };

  // Enhance existing .tcat chips with crisp inline SVGs (zero changes to checkbox values/behavior)
  document.querySelectorAll("#sub-dpi label.chip").forEach((lbl) => {
    const inp = lbl.querySelector("input.tcat");
    const span = lbl.querySelector("span");
    if (!inp || !span || span.dataset.dfxIcon) return;
    const svg = CHIP_SVGS[inp.value];
    if (!svg) return;
    span.dataset.dfxIcon = "1";
    const ico = document.createElement("span");
    ico.className = "dfx-chip-ico";
    ico.innerHTML = svg;
    span.prepend(ico);
  });

  function syncHero() {
    const z2On = $("z2EnabledCard")?.getAttribute("aria-checked") !== "false";
    const voiceOn = $("voiceUdpCard")?.getAttribute("aria-checked") === "true";
    const quicOn = $("quicBlockCard")?.getAttribute("aria-checked") === "true";
    const netTxt = ($("netBadge")?.textContent || "—").trim();

    if (heroEl) heroEl.classList.toggle("dfx-off", !z2On);
    if (statePillEl) {
      statePillEl.textContent = z2On ? "NFQUEUE 200 · Активен" : "Zapret2 выкл";
      statePillEl.className = `badge mono ${z2On ? "badge-ok" : "badge-muted"}`;
    }
    if (netPillEl) netPillEl.textContent = netTxt && netTxt !== "—" ? netTxt : "Сеть";
    if (voicePillEl) {
      voicePillEl.textContent = voiceOn ? "Voice UDP: Вкл" : "Voice UDP: 443";
      voicePillEl.className = `dfx-mini-pill mono${voiceOn ? " on" : ""}`;
    }
    if (quicPillEl) {
      quicPillEl.textContent = quicOn ? "QUIC: Блок" : "QUIC: Пропуск";
      quicPillEl.className = `dfx-mini-pill mono${quicOn ? " warn" : ""}`;
    }
  }

  // Keep hero pills in sync with toggles & network badge
  const obs = new MutationObserver(syncHero);
  ["z2EnabledCard", "voiceUdpCard", "quicBlockCard", "netBadge"].forEach((id) => {
    const el = $(id);
    if (el) obs.observe(el, { attributes: true, childList: true, subtree: true, characterData: true });
  });
  syncHero();
  document.querySelectorAll('#tab-network .subtab[data-subtab="dpi"]').forEach((b) => {
    b.addEventListener("click", () => setTimeout(syncHero, 50));
  });
})();
