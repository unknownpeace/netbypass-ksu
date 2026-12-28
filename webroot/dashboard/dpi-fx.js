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

  // Replace clunky native Android <select> popups for #wifiPreset & #mobPreset with a searchable OLED modal.
  function openPresetPicker(sel, titleText) {
    const old = document.getElementById("dfxPresetModal");
    if (old) old.remove();
    const opts = Array.from(sel.options || []).map((o) => ({ value: o.value, label: o.textContent || o.value, badge: o.dataset.badge || "" }));
    if (!opts.length) return;

    const backdrop = document.createElement("div");
    backdrop.id = "dfxPresetModal";
    backdrop.style.cssText = "position:fixed;inset:0;z-index:9999;background:rgba(4,4,10,0.88);display:flex;align-items:flex-start;justify-content:center;padding:48px 14px 18px;overflow:hidden;";

    const box = document.createElement("div");
    box.className = "card";
    box.style.cssText = "width:100%;max-width:380px;max-height:76vh;display:flex;flex-direction:column;margin:0;border-color:var(--border-hi);background:#12111d;";

    const head = document.createElement("div");
    head.style.cssText = "display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:10px;";
    const ttl = document.createElement("div");
    ttl.style.cssText = "font-size:15px;font-weight:700;";
    ttl.textContent = titleText;
    const closeBtn = document.createElement("button");
    closeBtn.type = "button";
    closeBtn.className = "btn btn-xs btn-ghost";
    closeBtn.textContent = "✕";
    head.appendChild(ttl);
    head.appendChild(closeBtn);

    const showSearch = opts.length > 8;
    const inp = document.createElement("input");
    inp.type = "search";
    inp.className = "input";
    inp.placeholder = `Поиск (${opts.length})...`;
    inp.autocomplete = "off";
    inp.spellcheck = false;
    inp.style.marginBottom = "10px";

    const list = document.createElement("div");
    list.style.cssText = "overflow-y:auto;overscroll-behavior:contain;display:flex;flex-direction:column;gap:6px;padding-right:2px;flex:1;min-height:120px;";

    const close = () => {
      document.removeEventListener("keydown", onKey);
      backdrop.remove();
    };
    const onKey = (ev) => { if (ev.key === "Escape") close(); };
    closeBtn.onclick = close;
    backdrop.onclick = (ev) => { if (ev.target === backdrop) close(); };
    document.addEventListener("keydown", onKey);

    function renderItems(q) {
      const needle = (q || "").trim().toLowerCase();
      list.innerHTML = "";
      const filtered = opts.filter((o) => !needle || o.label.toLowerCase().includes(needle) || o.value.toLowerCase().includes(needle));
      if (!filtered.length) {
        const empty = document.createElement("div");
        empty.className = "hint";
        empty.textContent = "Ничего не найдено";
        list.appendChild(empty);
        return;
      }
      const frag = document.createDocumentFragment();
      for (const o of filtered) {
        const isSel = o.value === sel.value;
        const btn = document.createElement("button");
        btn.type = "button";
        btn.className = `btn btn-sm ${isSel ? "btn-primary" : "btn-ghost"}`;
        btn.style.cssText = "justify-content:space-between;text-align:left;width:100%;padding:9px 11px;height:auto;line-height:1.25;white-space:normal;word-break:break-word;transition:none;";
        const lbl = document.createElement("span");
        lbl.textContent = o.label;
        lbl.style.cssText = "flex:1 1 auto;min-width:0;";
        btn.appendChild(lbl);
        if (o.badge || isSel) {
          const right = document.createElement("span");
          right.style.cssText = "display:inline-flex;align-items:center;gap:6px;flex-shrink:0;margin-left:8px;";
          if (o.badge) {
            const bdg = document.createElement("span");
            bdg.textContent = o.badge;
            bdg.style.cssText = isSel
              ? "font-size:10px;font-weight:700;padding:2px 6px;border-radius:999px;background:rgba(255,255,255,0.18);color:#fff;border:1px solid rgba(255,255,255,0.32);white-space:nowrap;"
              : "font-size:10px;font-weight:700;padding:2px 6px;border-radius:999px;background:rgba(34,197,94,0.16);color:#4ade80;border:1px solid rgba(34,197,94,0.38);white-space:nowrap;";
            right.appendChild(bdg);
          }
          if (isSel) {
            const chk = document.createElement("span");
            chk.textContent = "✓";
            chk.style.cssText = "font-weight:700;";
            right.appendChild(chk);
          }
          btn.appendChild(right);
        }
        btn.onclick = () => {
          sel.value = o.value;
          sel.dispatchEvent(new Event("change", { bubbles: true }));
          if (typeof vib === "function") vib();
          close();
        };
        frag.appendChild(btn);
      }
      list.appendChild(frag);
    }

    inp.oninput = () => renderItems(inp.value);
    renderItems("");

    box.appendChild(head);
    if (showSearch) box.appendChild(inp);
    box.appendChild(list);
    backdrop.appendChild(box);
    document.body.appendChild(backdrop);
    setTimeout(() => {
      const active = list.querySelector(".btn-primary");
      if (active) active.scrollIntoView({ block: "center" });
    }, 20);
  }

  function attachPresetPicker(id, titleText) {
    const sel = $(id);
    if (!sel || sel.dataset.dfxPicker) return;
    sel.dataset.dfxPicker = "1";
    const intercept = (ev) => {
      ev.preventDefault();
      ev.stopPropagation();
      sel.blur();
      if (typeof vib === "function") vib();
      openPresetPicker(sel, titleText);
    };
    sel.addEventListener("mousedown", intercept);
    sel.addEventListener("click", intercept);
    sel.addEventListener("keydown", (ev) => {
      if (ev.key === "Enter" || ev.key === " " || ev.key === "ArrowDown") intercept(ev);
    });
  }

  attachPresetPicker("wifiPreset", "Стратегия для Wi-Fi");
  attachPresetPicker("mobPreset", "Стратегия для LTE / 5G");
  attachPresetPicker("dashAnProto", "Протокол");
  attachPresetPicker("subUa", "User-Agent подписки");
  attachPresetPicker("proxyDohPreset", "DNS для зарубежного трафика");
  attachPresetPicker("directDohPreset", "DNS для DIRECT");
  attachPresetPicker("adblockListSel", "Список блокировки рекламы");
  attachPresetPicker("cgTypeSel", "Тип группы");
})();
