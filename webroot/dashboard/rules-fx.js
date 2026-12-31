/* Visual enhancer for Rules tab: Priority pipeline, Quick SVG tag chips & Live compiled Mihomo rules viewer */
(function initRulesFX() {
  const pipeEl = $("rulesPipeline");
  const quickTagsEl = $("rulesQuickTags");
  const liveBtn = $("rulesLiveToggleBtn");
  const liveCountEl = $("rulesLiveCount");
  const liveWrapEl = $("rulesLiveWrap");
  const liveSearchEl = $("rulesLiveSearch");
  const liveListEl = $("rulesLiveList");
  if (!pipeEl && !quickTagsEl && !liveWrapEl) return;

  const PIPELINE = [
    { step: "1", label: "Private", sub: "DIRECT", cls: "ok", mode: null },
    { step: "2", label: "AdBlock", sub: (window.DashIcons?.getAdblockProfile?.().short || "hagezi"), cls: "warn", mode: null },
    { step: "3", label: "Домены", sub: "CIDR", cls: "accent", mode: "domains" },
    { step: "4", label: "Приложения", sub: "PROCESS", cls: "accent", mode: "apps" },
    { step: "5", label: "Теги .mrs", sub: "RULE-SET", cls: "accent", mode: "tags" },
    { step: "6", label: "Остальное", sub: "MATCH", cls: "muted", mode: null }
  ];

  if (pipeEl) {
    pipeEl.innerHTML = "";
    PIPELINE.forEach((p, i) => {
      const node = document.createElement("button");
      node.type = "button";
      node.dataset.rfxStep = p.step;
      node.className = `rfx-step rfx-${p.cls}${p.mode ? " clickable" : ""}`;
      const num = document.createElement("span");
      num.className = "rfx-step-num mono";
      num.textContent = p.step;
      const body = document.createElement("span");
      body.className = "rfx-step-body";
      const lbl = document.createElement("span");
      lbl.className = "rfx-step-lbl";
      lbl.textContent = p.label;
      const sub = document.createElement("span");
      sub.className = "rfx-step-sub mono";
      sub.textContent = p.sub;
      body.appendChild(lbl);
      body.appendChild(sub);
      node.appendChild(num);
      node.appendChild(body);
      if (p.mode) {
        node.title = `Переключить на добавление: ${p.label}`;
        node.onclick = () => {
          vib();
          const btn = document.querySelector(`#gePickerModeSeg button[data-ge-mode="${p.mode}"]`);
          if (btn) btn.click();
        };
      } else {
        node.disabled = true;
      }
      pipeEl.appendChild(node);
      if (i < PIPELINE.length - 1) {
        const arr = document.createElement("span");
        arr.className = "rfx-arrow";
        arr.textContent = "›";
        pipeEl.appendChild(arr);
      }
    });
  }

  // Curated quick chips verified against real geosite tags in geo_tags.cache
  const QUICK = [
    // Global & messengers
    { key: "telegram", label: "Telegram", query: "telegram" },
    { key: "whatsapp", label: "WhatsApp", query: "whatsapp" },
    { key: "youtube", label: "YouTube", query: "youtube" },
    { key: "ai", label: "AI", query: "category-ai" },
    { key: "google", label: "Google", query: "google" },
    { key: "playstore", label: "Google Play", query: "google-play" },
    { key: "instagram", label: "Instagram", query: "instagram" },
    { key: "facebook", label: "Facebook", query: "facebook" },
    { key: "threads", label: "Threads", query: "threads" },
    { key: "x", label: "X", query: "twitter" },
    { key: "tiktok", label: "TikTok", query: "tiktok" },
    { key: "discord", label: "Discord", query: "discord" },
    { key: "reddit", label: "Reddit", query: "reddit" },
    { key: "spotify", label: "Spotify", query: "spotify" },
    { key: "netflix", label: "Netflix", query: "netflix" },
    { key: "twitch", label: "Twitch", query: "twitch" },
    { key: "pixiv", label: "Pixiv", query: "pixiv" },
    { key: "habr", label: "Habr", query: "habr" },
    { key: "github", label: "GitHub", query: "github" },
    { key: "proton", label: "Proton", query: "protonmail" },
    { key: "pornhub", label: "Pornhub", query: "pornhub" },
    { key: "adult18", label: "18+", query: "category-porn" },
    // Games
    { key: "roblox", label: "Roblox", query: "roblox" },
    { key: "steam", label: "Steam", query: "steam" },
    { key: "bluearchive", label: "Blue Archive", query: "bluearchive" },
    { key: "genshin", label: "HoYoverse", query: "hoyoverse" },
    { key: "wuwa", label: "Kuro Games", query: "kurogames" },
    { key: "brawlstars", label: "Supercell", query: "supercell" },
    { key: "epicgames", label: "Epic Games", query: "epicgames" },
    { key: "battlenet", label: "Battle.net", query: "blizzard" },
    { key: "playstation", label: "PlayStation", query: "playstation" },
    { key: "xbox", label: "Xbox", query: "xbox" },
    { key: "nintendo", label: "Nintendo", query: "nintendo" },
    // Russia quick presets
    { key: "ru", label: "РФ", query: "category-ru" },
    { key: "bank", label: "Банки РФ", query: "category-bank-ru" },
    { key: "gov", label: "Госуслуги", query: "category-gov-ru" },
    { key: "sber", label: "Сбер", query: "sberbank" },
    { key: "yandex", label: "Яндекс", query: "yandex" },
    { key: "vk", label: "VK", query: "vk" },
    { key: "rutube", label: "Rutube", query: "rutube" },
    { key: "kinopoisk", label: "Кинопоиск", query: "kinopoisk" },
    { key: "ozon", label: "Ozon", query: "ozon" },
    { key: "wb", label: "WB", query: "wildberries" },
    { key: "avito", label: "Avito", query: "avito" },
    { key: "2gis", label: "2ГИС", query: "2gis" }
  ];

  if (quickTagsEl) {
    quickTagsEl.innerHTML = "";
    quickTagsEl.style.maxHeight = "128px";
    quickTagsEl.style.overflowY = "auto";
    const icons = window.DashIcons?.SERVICES || [];
    for (const q of QUICK) {
      const svc = icons.find((s) => s.key === q.key) || { color: q.key === "adult18" ? "#f43f5e" : "#94a3b8", svg: window.DashIcons?.SVGS?.[q.key] || window.DashIcons?.SVGS?.globe || "" };
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "rfx-quick-chip";
      btn.style.borderColor = `${svc.color}38`;
      if (window.DashIcons?.makeIconSpan) btn.appendChild(window.DashIcons.makeIconSpan(svc));
      const t = document.createElement("span");
      t.textContent = q.label;
      btn.appendChild(t);
      btn.onclick = () => {
        vib();
        const tagModeBtn = document.querySelector('#gePickerModeSeg button[data-ge-mode="tags"]');
        if (tagModeBtn) tagModeBtn.click();
        const inp = $("geoSearchInput");
        if (inp) {
          inp.value = q.query;
          inp.dispatchEvent(new Event("input", { bubbles: true }));
          inp.focus();
        }
      };
      quickTagsEl.appendChild(btn);
    }
  }

  let liveOpen = false;
  let cachedRules = [];
  let liveError = "";

  function ruleTypeClass(type) {
    const t = String(type || "").toUpperCase();
    if (t.includes("PROCESS")) return "rfx-rt-proc";
    if (t.includes("DOMAIN")) return "rfx-rt-dom";
    if (t.includes("IP-CIDR") || t.includes("GEOIP")) return "rfx-rt-ip";
    if (t.includes("RULE-SET")) return "rfx-rt-set";
    return "rfx-rt-other";
  }

  function renderLiveRules() {
    if (!liveListEl) return;
    const q = (liveSearchEl?.value || "").trim().toLowerCase();
    const list = cachedRules.filter((r) => {
      if (!q) return true;
      return `${r.type || ""} ${r.payload || ""} ${r.proxy || ""}`.toLowerCase().includes(q);
    });
    liveListEl.innerHTML = "";
    if (!list.length) {
      const h = document.createElement("div");
      h.className = "hint";
      if (liveError) {
        h.style.color = "var(--err)";
        h.textContent = `Ошибка загрузки правил: ${liveError}`;
      } else if (cachedRules.length) {
        h.textContent = "Совпадений нет";
      } else {
        h.textContent = "Нет активных правил";
      }
      liveListEl.appendChild(h);
      return;
    }
    const max = 80;
    for (const r of list.slice(0, max)) {
      const row = document.createElement("div");
      row.className = "rfx-rule-row";
      const pill = document.createElement("span");
      pill.className = `rfx-rt-pill mono ${ruleTypeClass(r.type)}`;
      pill.textContent = r.type || "RULE";
      const payload = document.createElement("span");
      payload.className = "rfx-rule-payload mono";
      payload.textContent = r.payload || "all";
      const target = document.createElement("span");
      target.className = "rfx-rule-target";
      target.textContent = r.proxy || "—";
      row.appendChild(pill);
      row.appendChild(payload);
      row.appendChild(target);
      liveListEl.appendChild(row);
    }
    if (list.length > max) {
      const more = document.createElement("div");
      more.className = "hint";
      more.textContent = `Показаны первые ${max} из ${list.length} правил`;
      liveListEl.appendChild(more);
    }
  }

  async function loadLiveRules() {
    if (!window.MihomoAPI?.getRules) return;
    const res = await window.MihomoAPI.getRules().catch((err) => ({
      ok: false,
      error: err?.name === "AbortError" ? "таймаут API" : "нет связи с Mihomo API"
    }));
    if (res.ok && Array.isArray(res.data?.rules)) {
      cachedRules = res.data.rules;
      liveError = "";
      if (liveCountEl) liveCountEl.textContent = String(cachedRules.length);
    } else {
      cachedRules = [];
      liveError = res.error || (res.status ? `HTTP ${res.status}` : "некорректный ответ API");
      if (liveCountEl) liveCountEl.textContent = "!";
    }
    if (liveOpen) renderLiveRules();
  }

  if (liveBtn && liveWrapEl) {
    liveBtn.addEventListener("click", async () => {
      vib();
      liveOpen = !liveOpen;
      liveWrapEl.hidden = !liveOpen;
      liveBtn.textContent = liveOpen ? "Скрыть" : "Показать";
      if (liveOpen) await loadLiveRules();
    });
  }
  if (liveSearchEl) liveSearchEl.addEventListener("input", renderLiveRules);

  // Lazy-load count only when user opens Rules subtab
  document.querySelectorAll('#tab-network .subtab[data-subtab="rules"]').forEach((b) => {
    b.addEventListener("click", () => { loadLiveRules(); });
  });
  if (document.querySelector("#sub-rules.active")) loadLiveRules();
})();
