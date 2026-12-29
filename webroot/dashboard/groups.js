/* Dashboard Module 1: Proxy Groups & Nodes (read-only on load, manual switch only) */
(function initDashGroups() {
  const listEl = $("dashGroupsList");
  const countEl = $("dashGroupsCount");
  const reloadBtn = $("dashGroupsReloadBtn");
  const pingAllBtn = $("dashGroupsPingBtn");
  if (!listEl) return;

  let proxiesMap = {};
  let providerOf = new Map();
  let nodeInfoMap = new Map();
  let loading = false;
  const openGroups = new Set();
  const groupSearch = new Map();
  let hideDead = false;
  let sortByPing = false;
  try {
    hideDead = localStorage.getItem("nb_groups_hide_dead") === "1";
    sortByPing = localStorage.getItem("nb_groups_sort_ping") === "1";
  } catch (_) {}

  function isBuiltinPolicy(name) {
    return ["DIRECT", "REJECT", "PASS"].includes(name);
  }

  function lastDelay(name) {
    const p = nodeInfoMap.get(name) || proxiesMap[name];
    const h = p?.history || [];
    if (!h.length) return null;
    return Number(h[h.length - 1].delay) || 0;
  }

  function delayClass(d) {
    if (d === null) return "";
    if (d <= 0) return "err";
    if (d < 200) return "ok";
    if (d < 450) return "warn";
    return "err";
  }

  function delayText(d) {
    if (d === null) return "—";
    if (d <= 0) return "×";
    return `${d}ms`;
  }

  function groupOrder(name) {
    const prio = ["🌍 Мир", "Игры", "Связь", "Мультимедиа", "Свобода нейросетям", "Россия", "⚡ Auto-Best"];
    const i = prio.indexOf(name);
    return i === -1 ? 100 : i;
  }

  function render() {
    const groups = Object.values(proxiesMap)
      .filter((p) => p && ["Selector", "URLTest", "Fallback", "LoadBalance"].includes(p.type) && !p.hidden && p.name !== "GLOBAL")
      .sort((a, b) => groupOrder(a.name) - groupOrder(b.name) || a.name.localeCompare(b.name));

    if (countEl) countEl.textContent = String(groups.length);
    listEl.innerHTML = "";
    if (!groups.length) {
      const h = document.createElement("div");
      h.className = "hint";
      h.textContent = state.running ? "Группы не найдены" : "Запустите NetBypass, чтобы управлять группами";
      listEl.appendChild(h);
      return;
    }

    const deadSet = new Set();
    for (const g of groups) {
      for (const n of g.all || []) {
        if (!isBuiltinPolicy(n) && lastDelay(n) === 0) deadSet.add(n);
      }
    }
    const tools = document.createElement("div");
    tools.className = "dash-groups-tools";
    const hideBtn = document.createElement("button");
    hideBtn.type = "button";
    hideBtn.className = `btn btn-xs ${hideDead ? "btn-accent" : "btn-ghost"}`;
    hideBtn.textContent = deadSet.size ? `Скрыть × (${deadSet.size})` : "Скрыть ×";
    hideBtn.title = "Скрывать не отвечающие неактивные ноды (активная выбранная всегда видна; Пинг продолжает проверять и скрытые)";
    hideBtn.onclick = () => {
      vib();
      hideDead = !hideDead;
      try { localStorage.setItem("nb_groups_hide_dead", hideDead ? "1" : "0"); } catch (_) {}
      render();
    };
    const sortBtn = document.createElement("button");
    sortBtn.type = "button";
    sortBtn.className = `btn btn-xs ${sortByPing ? "btn-accent" : "btn-ghost"}`;
    sortBtn.textContent = "По пингу";
    sortBtn.title = "Сортировать ноды: живые по задержке → не проверенные → не отвечающие";
    sortBtn.onclick = () => {
      vib();
      sortByPing = !sortByPing;
      try { localStorage.setItem("nb_groups_sort_ping", sortByPing ? "1" : "0"); } catch (_) {}
      render();
    };
    const topBtn = document.createElement("button");
    topBtn.type = "button";
    topBtn.className = "btn btn-xs btn-ghost";
    topBtn.textContent = "Топ-3";
    topBtn.title = "Пропинговать раскрытую группу (или «🌍 Мир») и показать 3 самые быстрые живые ноды";
    topBtn.onclick = async () => {
      vib();
      const target = groups.find((g) => openGroups.has(g.name) && g.type === "Selector")
        || groups.find((g) => g.name === "🌍 Мир")
        || groups[0];
      if (!target) return;
      topBtn.disabled = true;
      topBtn.textContent = "...";
      const outEl = $("speedTestResult");
      if (outEl) outEl.textContent = `Ищу самые быстрые ноды в «${target.name}»...`;
      try {
        await pingNodes(target.all || []);
        const ranked = (target.all || [])
          .filter((n) => !isBuiltinPolicy(n) && !proxiesMap[n]?.all)
          .map((n) => ({ name: n, d: lastDelay(n) }))
          .filter((x) => x.d !== null && x.d > 0)
          .sort((a, b) => a.d - b.d)
          .slice(0, 3);
        if (!ranked.length) {
          if (outEl) outEl.textContent = `В «${target.name}» нет живых нод`;
          showToast(`В «${target.name}» нет живых нод`, "err");
        } else {
          const msg = `Топ-3 (${target.name}): ` + ranked.map((x, i) => `${i + 1}) ${x.name} (${x.d}ms)`).join(" · ");
          if (outEl) outEl.textContent = msg;
          showToast(`Лучшая: ${ranked[0].name} (${ranked[0].d}ms)`, "ok");
          sortByPing = true;
          try { localStorage.setItem("nb_groups_sort_ping", "1"); } catch (_) {}
          openGroups.add(target.name);
        }
        render();
      } finally {
        topBtn.disabled = false;
        topBtn.textContent = "Топ-3";
      }
    };
    tools.appendChild(hideBtn);
    tools.appendChild(sortBtn);
    tools.appendChild(topBtn);
    listEl.appendChild(tools);

    for (const g of groups) {
      const nowDelay = lastDelay(g.now);
      const nowDead = nowDelay === 0 && !isBuiltinPolicy(g.now);
      const card = document.createElement("div");
      card.className = `dash-group-card${nowDead ? " dead" : ""}`;
      const isOpen = openGroups.has(g.name);

      const head = document.createElement("div");
      head.className = "dash-group-head";

      const titleWrap = document.createElement("div");
      titleWrap.style.minWidth = "0";
      titleWrap.style.cursor = "pointer";
      titleWrap.onclick = () => {
        if (openGroups.has(g.name)) openGroups.delete(g.name);
        else openGroups.add(g.name);
        render();
      };
      const title = document.createElement("div");
      title.className = "dash-group-name";
      title.textContent = `${isOpen ? "▾" : "▸"} ${g.name}`;
      const nowSub = document.createElement("div");
      nowSub.className = "dash-group-now mono";
      nowSub.textContent = `${g.type} · ${g.now || "—"}${nowDelay !== null ? ` (${delayText(nowDelay)})` : ""}`;
      if (nowDead) {
        const warn = document.createElement("span");
        warn.className = "dash-delay err";
        warn.style.marginLeft = "6px";
        warn.textContent = "не отвечает";
        nowSub.appendChild(warn);
      }
      titleWrap.appendChild(title);
      titleWrap.appendChild(nowSub);

      const actions = document.createElement("div");
      actions.className = "dash-group-actions";

      const pingBtn = document.createElement("button");
      pingBtn.type = "button";
      pingBtn.className = "btn btn-xs btn-ghost";
      pingBtn.textContent = "Пинг";
      pingBtn.onclick = async () => {
        vib();
        if (g.now === "REJECT") {
          showToast("Ты что, поехавший? Какой смысл мерить REJECT?", "warn");
          return;
        }
        pingBtn.disabled = true;
        pingBtn.textContent = "...";
        try {
          const gr = await window.MihomoAPI.testProxyDelay(g.name);
          const gd = gr.ok && gr.data && typeof gr.data.delay === "number" ? gr.data.delay : 0;
          if (proxiesMap[g.name]) {
            proxiesMap[g.name].history = [{ delay: gd, time: new Date().toISOString() }];
          }
          if (g.now && !["DIRECT", "REJECT", "PASS"].includes(g.now)) {
            const cur = nodeInfoMap.get(g.now) || { history: [] };
            cur.history = [{ delay: gd, time: new Date().toISOString() }];
            nodeInfoMap.set(g.now, cur);
          }
          showToast(`${g.name} (${g.now || "—"}): ${gd > 0 ? gd + " мс" : "не отвечает"}`, gd > 0 ? "ok" : "err");
          if (isOpen) await pingNodes(g.all || []);
          else render();
        } catch (_) {
          showToast(`Ошибка пинга ${g.name}`, "err");
        } finally {
          pingBtn.disabled = false;
          pingBtn.textContent = "Пинг";
        }
      };

      const spdBtn = document.createElement("button");
      spdBtn.type = "button";
      spdBtn.className = "btn btn-xs btn-ghost";
      spdBtn.textContent = "Скорость";
      spdBtn.title = `Замерить скорость через ${g.name}`;
      spdBtn.onclick = async () => {
        vib();
        if (g.now === "REJECT") {
          showToast("Ты что, поехавший? Какой смысл мерить REJECT?", "warn");
          return;
        }
        spdBtn.disabled = true;
        spdBtn.textContent = "...";
        const outEl = $("speedTestResult");
        if (outEl) outEl.textContent = `Замеряю «${g.name}» (2 MB)...`;
        try {
          const req = JSON.stringify({
            jsonrpc: "2.0",
            id: 1,
            method: "tools/call",
            params: { name: "nb_speed_test", arguments: { group: g.name, bytes: 2000000, timeoutSec: 25 } }
          }).replace(/'/g, "'\\''");
          const res = await ksuExec(`printf '%s\\n' '${req}' | /data/adb/modules/netbypass_ksu/bin/netbypass-mcp`, 45000);
          const line = String(res.stdout || "").split(/\r?\n/).find((l) => l.trim().startsWith("{"));
          if (!line) throw new Error("netbypass-mcp не вернул ответ");
          const rpc = JSON.parse(line);
          const data = JSON.parse(rpc?.result?.content?.[0]?.text || "{}");
          if (!data.ok) throw new Error(data.error || `HTTP ${data.httpStatus || "ERR"}`);
          const msg = `${g.name} (${data.activeRoute || "—"}): ${data.mbps} Мбит/с (${data.mBytesPerSec} МБ/с) · TTFB ${data.ttfbMs} мс · ${data.source}`;
          if (outEl) outEl.textContent = msg;
          showToast(`${g.name}: ${data.mbps} Мбит/с`, "ok");
        } catch (err) {
          if (outEl) outEl.textContent = `Ошибка замера «${g.name}»: ${err?.message || err}`;
          showToast(`Ошибка замера ${g.name}`, "err");
        } finally {
          spdBtn.disabled = false;
          spdBtn.textContent = "Скорость";
        }
      };

      const rulesBtn = document.createElement("button");
      rulesBtn.type = "button";
      rulesBtn.className = "btn btn-xs btn-ghost";
      rulesBtn.textContent = "Правила →";
      rulesBtn.title = "Открыть правила этой группы";
      rulesBtn.onclick = () => {
        vib();
        if (typeof switchTab === "function") switchTab("network");
        if (typeof switchSubtab === "function") switchSubtab("rules");
        const chip = Array.from(document.querySelectorAll("#geGroupChips button")).find((b) => b.textContent.trim().includes(g.name));
        if (chip) chip.click();
      };

      actions.appendChild(pingBtn);
      actions.appendChild(spdBtn);
      actions.appendChild(rulesBtn);
      head.appendChild(titleWrap);
      head.appendChild(actions);
      card.appendChild(head);

      if (isOpen && Array.isArray(g.all) && g.all.length) {
        const q = (groupSearch.get(g.name) || "").trim().toLowerCase();
        if (g.all.length > 8) {
          const inp = document.createElement("input");
          inp.type = "search";
          inp.className = "input dash-node-search";
          inp.placeholder = `Поиск ноды (${g.all.length})...`;
          inp.value = groupSearch.get(g.name) || "";
          inp.oninput = () => {
            groupSearch.set(g.name, inp.value);
            const curGrid = card.querySelector(".dash-nodes-grid");
            if (!curGrid) return;
            const needle = inp.value.trim().toLowerCase();
            curGrid.querySelectorAll(".dash-node-btn").forEach((nb) => {
              nb.style.display = !needle || (nb.dataset.nodeName || "").includes(needle) ? "" : "none";
            });
          };
          card.appendChild(inp);
        }
        const grid = document.createElement("div");
        grid.className = "dash-nodes-grid";
        let ordered = [...g.all];
        if (sortByPing) {
          const rank = (name) => {
            const d = lastDelay(name);
            if (d !== null && d > 0) return d;
            if (d === null) return 100000;
            return 200000;
          };
          ordered.sort((a, b) => rank(a) - rank(b));
        }
        let hiddenDeadCount = 0;
        for (const nodeName of ordered) {
          const d = lastDelay(nodeName);
          const isDead = d === 0 && !isBuiltinPolicy(nodeName);
          const isActive = g.now === nodeName;
          if (hideDead && isDead && !isActive) {
            hiddenDeadCount++;
            continue;
          }
          const btn = document.createElement("button");
          btn.type = "button";
          btn.dataset.nodeName = nodeName.toLowerCase();
          if (q && !btn.dataset.nodeName.includes(q)) btn.style.display = "none";
          btn.className = `dash-node-btn${isActive ? " active" : ""}${isDead ? " dead" : ""}`;
          const nameSpan = document.createElement("span");
          nameSpan.className = "dash-node-title";
          nameSpan.textContent = nodeName;
          const delaySpan = document.createElement("span");
          delaySpan.className = `dash-delay mono ${delayClass(isBuiltinPolicy(nodeName) && d === 0 ? null : d)}`;
          delaySpan.textContent = isDead && isActive ? "нет ответа" : delayText(d);
          btn.appendChild(nameSpan);
          btn.appendChild(delaySpan);
          btn.disabled = g.type !== "Selector";
          btn.onclick = async () => {
            if (g.now === nodeName || g.type !== "Selector") return;
            vib();
            btn.disabled = true;
            try {
              const r = await window.MihomoAPI.selectProxy(g.name, nodeName);
              if (r.ok) {
                g.now = nodeName;
                showToast(`${g.name} → ${nodeName}`, "ok");
                render();
              } else {
                showToast(`Не удалось переключить (${r.status})`, "err");
              }
            } catch (_) {
              showToast("Ошибка Mihomo API", "err");
            } finally {
              btn.disabled = false;
            }
          };
          grid.appendChild(btn);
        }
        card.appendChild(grid);
        if (hiddenDeadCount > 0) {
          const hn = document.createElement("div");
          hn.className = "hint";
          hn.style.cssText = "margin:6px 0 0 0;font-size:11px;";
          hn.textContent = `Скрыто не отвечающих: ${hiddenDeadCount} (кнопка «Пинг» всё равно их проверяет)`;
          card.appendChild(hn);
        }
      }

      listEl.appendChild(card);
    }
  }

  async function pingNodes(names) {
    const unique = [...new Set(names.filter((n) => n && !["DIRECT", "REJECT", "PASS"].includes(n) && !proxiesMap[n]?.all))];
    const batch = 6;
    for (let i = 0; i < unique.length; i += batch) {
      await Promise.all(unique.slice(i, i + batch).map(async (name) => {
        try {
          const prov = providerOf.get(name);
          const res = prov
            ? await window.MihomoAPI.testProviderProxyDelay(prov, name)
            : await window.MihomoAPI.testProxyDelay(name);
          const delay = res.ok && res.data && typeof res.data.delay === "number" ? res.data.delay : 0;
          const cur = nodeInfoMap.get(name) || { history: [] };
          cur.history = [{ delay, time: new Date().toISOString() }];
          nodeInfoMap.set(name, cur);
        } catch (_) {
          nodeInfoMap.set(name, { history: [{ delay: 0 }] });
        }
      }));
      render();
    }
  }

  async function load() {
    if (loading) return;
    loading = true;
    try {
      const [pRes, prRes] = await Promise.all([
        window.MihomoAPI.getProxies().catch(() => ({ ok: false })),
        window.MihomoAPI.getProviders().catch(() => ({ ok: false }))
      ]);
      if (pRes.ok && pRes.data?.proxies) proxiesMap = pRes.data.proxies;
      else proxiesMap = {};
      providerOf = new Map();
      nodeInfoMap = new Map();
      if (prRes.ok && prRes.data?.providers) {
        for (const [pname, pv] of Object.entries(prRes.data.providers)) {
          for (const px of pv.proxies || []) {
            if (!px?.name) continue;
            providerOf.set(px.name, pname);
            nodeInfoMap.set(px.name, px);
          }
        }
      }
      render();
    } finally {
      loading = false;
    }
  }

  if (reloadBtn) reloadBtn.addEventListener("click", () => { vib(); load(); });
  if (pingAllBtn) {
    pingAllBtn.addEventListener("click", async () => {
      vib();
      pingAllBtn.disabled = true;
      await pingNodes([...providerOf.keys()]);
      pingAllBtn.disabled = false;
    });
  }

  window.DashGroups = { load, render, getGroupNames: () => Object.keys(proxiesMap) };
})();
