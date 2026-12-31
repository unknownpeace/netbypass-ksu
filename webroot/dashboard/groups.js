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
  let apiError = "";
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

  function isGroupNode(name) {
    return Array.isArray(proxiesMap[name]?.all);
  }

  function rawLastEntry(name) {
    const p = nodeInfoMap.get(name) || proxiesMap[name];
    const h = p?.history || [];
    if (!h.length) return null;
    const last = h[h.length - 1];
    const ts = last.time ? Date.parse(last.time) || 0 : 0;
    return { delay: Number(last.delay) || 0, ts };
  }

  // Computes effective latency for both leaf nodes and nested groups (URLTest/Fallback/Selector)
  // so a single stale/flaky child inside Auto-Best never falsely marks Auto-Best as dead,
  // and a fresh group ping is never overwritten by an older provider cache entry after tab switch.
  function effectiveEntry(name, visited) {
    if (!name || isBuiltinPolicy(name)) return null;
    const seen = visited || new Set();
    if (seen.has(name)) return null;
    seen.add(name);

    const g = proxiesMap[name];
    if (!Array.isArray(g?.all)) {
      return rawLastEntry(name);
    }

    const own = rawLastEntry(name);

    // Selector group: compare fresh own ping vs active child's ping, newest wins
    if (g.type === "Selector") {
      const child = g.now ? effectiveEntry(g.now, seen) : null;
      if (own && child) return own.ts >= child.ts ? own : child;
      return own || child;
    }

    // URLTest / Fallback / LoadBalance: prefer active node if alive, otherwise best alive child
    const nowE = g.now ? effectiveEntry(g.now, seen) : null;
    if (nowE && nowE.delay > 0) return nowE;

    let best = null;
    let sawTested = false;
    for (const child of g.all) {
      if (!child || isBuiltinPolicy(child) || seen.has(child)) continue;
      const ce = effectiveEntry(child, new Set(seen));
      if (!ce) continue;
      sawTested = true;
      if (ce.delay > 0 && (!best || ce.delay < best.delay)) best = ce;
    }
    if (best) return best;

    if (own && own.delay > 0) return own;
    return sawTested ? { delay: 0, ts: own?.ts || 0 } : own;
  }

  function effectiveDelay(name, visited) {
    const e = effectiveEntry(name, visited);
    return e ? e.delay : null;
  }

  function lastDelay(name) {
    return effectiveDelay(name);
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
    if (name === "🌍 Мир") return 0;
    if (name === "⚡ Auto-Best") return 900;
    if (name === "🛡 Фильтр") return 910;
    return 50;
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
      if (apiError) {
        h.style.color = "var(--err)";
        h.textContent = `Ошибка загрузки групп: ${apiError}`;
      } else {
        h.textContent = state.running ? "Группы не найдены" : "Запустите NetBypass, чтобы управлять группами";
      }
      listEl.appendChild(h);
      return;
    }

    const deadSet = new Set();
    for (const g of groups) {
      for (const n of g.all || []) {
        if (!isBuiltinPolicy(n) && !isGroupNode(n) && lastDelay(n) === 0) deadSet.add(n);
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
      const nowDelay = isBuiltinPolicy(g.now) ? null : effectiveDelay(g.name);
      const nowDead = nowDelay === 0 && !isBuiltinPolicy(g.now);
      const nowOk = nowDelay !== null && nowDelay > 0 && !isBuiltinPolicy(g.now);
      const card = document.createElement("div");
      card.className = `dash-group-card${nowDead ? " dead" : (nowOk ? " ok" : "")}`;
      card.dataset.groupName = g.name;
      const isOpen = openGroups.has(g.name);

      const head = document.createElement("div");
      head.className = "dash-group-head";

      const titleWrap = document.createElement("div");
      titleWrap.style.minWidth = "0";
      titleWrap.style.flex = "1 1 0";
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
          showToast("Группа направлена в REJECT — измерение пинга недоступно", "warn");
          return;
        }
        pingBtn.disabled = true;
        pingBtn.textContent = "...";
        try {
          const provOfNow = g.now ? providerOf.get(g.now) : null;
          let gd = 0;
          if (provOfNow) {
            const pr = await window.MihomoAPI.testProviderProxyDelay(provOfNow, g.now);
            gd = pr.ok && pr.data && typeof pr.data.delay === "number" ? pr.data.delay : 0;
          } else {
            const gr = await window.MihomoAPI.testProxyDelay(g.name);
            gd = gr.ok && gr.data && typeof gr.data.delay === "number" ? gr.data.delay : 0;
          }
          const nowIso = new Date().toISOString();
          if (proxiesMap[g.name]) {
            proxiesMap[g.name].history = [{ delay: gd, time: nowIso }];
          }
          if (g.now && !isBuiltinPolicy(g.now)) {
            if (isGroupNode(g.now)) {
              proxiesMap[g.now].history = [{ delay: gd, time: nowIso }];
            } else {
              const cur = nodeInfoMap.get(g.now) || { history: [] };
              cur.history = [{ delay: gd, time: nowIso }];
              nodeInfoMap.set(g.now, cur);
            }
          }
          if (gd <= 0 && (g.type === "URLTest" || g.type === "Fallback") && !isOpen) {
            showToast(`${g.name} (${g.now || "—"}): не отвечает — проверяю ноды...`, "warn");
            await pingNodes(g.all || []);
            const bestAfter = effectiveDelay(g.name);
            if (bestAfter !== null && bestAfter > 0) {
              showToast(`${g.name}: найдена живая нода (${bestAfter} мс)`, "ok");
            } else {
              showToast(`${g.name}: живых нод не найдено`, "err");
            }
          } else {
            showToast(`${g.name} (${g.now || "—"}): ${gd > 0 ? gd + " мс" : "не отвечает"}`, gd > 0 ? "ok" : "err");
            if (isOpen) await pingNodes(g.all || []);
            else render();
          }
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
          showToast("Группа направлена в REJECT — замер скорости недоступен", "warn");
          return;
        }
        spdBtn.disabled = true;
        spdBtn.textContent = "...";
        const outEl = $("speedTestResult");
        if (outEl) outEl.textContent = `Замеряю «${g.name}» (2 MB)...`;
        try {
          const data = await window.MihomoAPI.speedTest({ group: g.name, bytes: 2000000, timeoutSec: 25 });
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
            if (isBuiltinPolicy(name)) return 150000;
            const d = lastDelay(name);
            if (d !== null && d > 0) return d;
            if (d === null) return 100000;
            return 200000;
          };
          ordered.sort((a, b) => rank(a) - rank(b));
        }
        let hiddenDeadCount = 0;
        for (const nodeName of ordered) {
          const isGroup = isGroupNode(nodeName);
          const isBuiltin = isBuiltinPolicy(nodeName);
          const d = isBuiltin ? null : lastDelay(nodeName);
          const isDead = !isBuiltin && !isGroup && d === 0;
          const isActive = g.now === nodeName;
          if (hideDead && isDead && !isActive) {
            hiddenDeadCount++;
            continue;
          }
          const btn = document.createElement("button");
          btn.type = "button";
          btn.dataset.nodeName = nodeName.toLowerCase();
          btn.dataset.nodeKey = nodeName;
          if (q && !btn.dataset.nodeName.includes(q)) btn.style.display = "none";
          btn.className = `dash-node-btn${isActive ? " active" : ""}${isDead ? " dead" : ""}`;
          if (isGroup && proxiesMap[nodeName]?.now) {
            btn.title = `${nodeName} → ${proxiesMap[nodeName].now}${d !== null ? ` (${delayText(d)})` : ""}`;
          }
          const nameSpan = document.createElement("span");
          nameSpan.className = "dash-node-title";
          nameSpan.textContent = nodeName;
          const delaySpan = document.createElement("span");
          delaySpan.className = `dash-delay mono ${delayClass(d)}`;
          delaySpan.textContent = isBuiltin ? "—" : (isDead && isActive ? "нет ответа" : delayText(d));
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
                if (proxiesMap[g.name]) proxiesMap[g.name].history = [];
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

  function updateDelayBadges(updatedNames) {
    const nameSet = new Set(updatedNames || []);
    listEl.querySelectorAll(".dash-node-btn").forEach((btn) => {
      const key = btn.dataset.nodeKey;
      if (!key) return;
      if (!nameSet.has(key) && !isGroupNode(key)) return;
      const isGroup = isGroupNode(key);
      const isBuiltin = isBuiltinPolicy(key);
      const d = isBuiltin ? null : lastDelay(key);
      const isDead = !isBuiltin && !isGroup && d === 0;
      const isActive = btn.classList.contains("active");
      btn.classList.toggle("dead", isDead);
      const ds = btn.querySelector(".dash-delay");
      if (ds) {
        ds.className = `dash-delay mono ${delayClass(d)}`;
        ds.textContent = isBuiltin ? "—" : (isDead && isActive ? "нет ответа" : delayText(d));
      }
    });
    listEl.querySelectorAll(".dash-group-card").forEach((card) => {
      const gn = card.dataset.groupName;
      const g = gn ? proxiesMap[gn] : null;
      if (!g) return;
      const nowDelay = isBuiltinPolicy(g.now) ? null : effectiveDelay(g.name);
      const nowDead = nowDelay === 0 && !isBuiltinPolicy(g.now);
      const nowOk = nowDelay !== null && nowDelay > 0 && !isBuiltinPolicy(g.now);
      card.classList.toggle("dead", nowDead);
      card.classList.toggle("ok", nowOk);
      const sub = card.querySelector(".dash-group-now");
      if (sub) {
        sub.textContent = `${g.type} · ${g.now || "—"}${nowDelay !== null ? ` (${delayText(nowDelay)})` : ""}`;
        if (nowDead) {
          const warn = document.createElement("span");
          warn.className = "dash-delay err";
          warn.style.marginLeft = "6px";
          warn.textContent = "не отвечает";
          sub.appendChild(warn);
        }
      }
    });
  }

  function updatePingAllBtn() {
    if (!pingAllBtn) return;
    const n = providerOf.size;
    pingAllBtn.textContent = n ? `Пинг всех (${n})` : "Пинг всех";
  }

  async function pingNodes(names, opts = {}) {
    const unique = [...new Set(names.filter((n) => n && !["DIRECT", "REJECT", "PASS"].includes(n) && !proxiesMap[n]?.all))];
    const batch = 6;
    let done = 0;
    for (let i = 0; i < unique.length; i += batch) {
      const slice = unique.slice(i, i + batch);
      await Promise.all(slice.map(async (name) => {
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
      done += slice.length;
      if (typeof opts.onProgress === "function") opts.onProgress(done, unique.length);
      updateDelayBadges(slice);
    }
    if (!opts.skipRender && !(document.activeElement && document.activeElement.classList && document.activeElement.classList.contains("dash-node-search"))) {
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
      if (pRes.ok && pRes.data?.proxies) {
        proxiesMap = pRes.data.proxies;
        apiError = "";
      } else {
        proxiesMap = {};
        apiError = pRes.status ? `HTTP ${pRes.status}` : "нет связи с Mihomo API";
      }
      providerOf = new Map();
      nodeInfoMap = new Map();
      if (prRes.ok && prRes.data?.providers) {
        for (const [pname, pv] of Object.entries(prRes.data.providers)) {
          if (pname === "GLOBAL") continue;
          for (const px of pv.proxies || []) {
            if (!px?.name || isBuiltinPolicy(px.name) || isGroupNode(px.name)) continue;
            providerOf.set(px.name, pname);
            nodeInfoMap.set(px.name, px);
          }
        }
      }
      render();
      updatePingAllBtn();
    } finally {
      loading = false;
    }
  }

  if (reloadBtn) reloadBtn.addEventListener("click", () => { vib(); load(); });
  if (pingAllBtn) {
    pingAllBtn.addEventListener("click", async () => {
      vib();
      const targets = [...providerOf.keys()];
      if (!targets.length) {
        showToast("Нет нод для пинга", "warn");
        return;
      }
      pingAllBtn.disabled = true;
      pingAllBtn.textContent = `0/${targets.length}...`;
      try {
        await pingNodes(targets, {
          onProgress: (done, total) => { pingAllBtn.textContent = `${done}/${total}...`; }
        });
        const alive = targets.filter((n) => (lastDelay(n) || 0) > 0).length;
        showToast(`Пинг завершён: живых ${alive}/${targets.length}`, alive > 0 ? "ok" : "err");
      } finally {
        pingAllBtn.disabled = false;
        updatePingAllBtn();
      }
    });
  }

  window.DashGroups = { load, render, getGroupNames: () => Object.keys(proxiesMap) };
})();
