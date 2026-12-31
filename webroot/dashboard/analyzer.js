/* Dashboard Module 3: Toggleable Traffic Analyzer (List & Schematic views) */
(function initDashAnalyzer() {
  const toggleBtn = $("dashAnToggle");
  const statusBadge = $("dashAnStatus");
  const viewSeg = $("dashAnViewSeg");
  const clientChipsEl = $("dashAnClientChips");
  const protoSel = $("dashAnProto");
  const searchEl = $("dashAnSearch");
  const listEl = $("dashAnList");
  if (!listEl || !toggleBtn) return;

  let enabled = false;
  let frozen = false;
  let groupByHost = (() => {
    try { return localStorage.getItem("nb_an_group") !== "0"; }
    catch (_) { return true; }
  })();
  let viewMode = "list"; // "list" | "flow" | "blocked"
  const freezeBtn = $("dashAnFreezeBtn");
  const groupBtn = $("dashAnGroupBtn");
  if (groupBtn) {
    groupBtn.classList.toggle("btn-accent", groupByHost);
    groupBtn.classList.toggle("btn-ghost", !groupByHost);
  }
  // Background 30s capture (works even when WebUI is minimized)
  if (freezeBtn && freezeBtn.parentElement && !document.getElementById("dashAnCapBtn")) {
    const capBtn = document.createElement("button");
    capBtn.id = "dashAnCapBtn";
    capBtn.type = "button";
    capBtn.className = "btn btn-xs btn-ghost";
    capBtn.textContent = "Запись 30 с";
    capBtn.title = "Снять фоновый лог соединений и блокировок на 30 сек (можно свернуть WebUI)";
    const showBtn = document.createElement("button");
    showBtn.id = "dashAnCapReadBtn";
    showBtn.type = "button";
    showBtn.className = "btn btn-xs btn-ghost";
    showBtn.textContent = "Отчёт";
    showBtn.title = "Показать записанный фоновый лог";
    capBtn.onclick = async () => {
      vib();
      capBtn.disabled = true;
      try {
        const r = await ksuExec(`${ACT} an-capture 30`, 8000);
        if (r.errno === 0) showToast("Фоновая запись на 30 с запущена — можно свернуть WebUI", "ok");
        else showToast("Не удалось запустить запись", "err");
      } finally {
        setTimeout(() => { capBtn.disabled = false; }, 1200);
      }
    };
    showBtn.onclick = async () => {
      vib();
      const r = await ksuExec(`${ACT} an-capture-read`, 8000);
      const lines = String(r.stdout || "").split(/\r?\n/);
      const st = (lines.shift() || "").replace("STATE=", "");
      const hits = new Map();
      let rejects = 0;
      for (const l of lines) {
        if (!l.trim()) continue;
        try {
          const obj = JSON.parse(l);
          const p = String(obj.payload || "");
          if (/REJECT|Фильтр/i.test(p)) rejects++;
          const m = p.match(/-->\s+([^:\s]+)/);
          if (m && m[1]) hits.set(m[1], (hits.get(m[1]) || 0) + 1);
        } catch (_) {}
      }
      const top = [...hits.entries()].sort((a, b) => b[1] - a[1]).slice(0, 8).map(([h, c]) => `${h} (×${c})`).join(", ");
      const msg = st === "IDLE"
        ? "Фоновая запись ещё не запускалась"
        : `[${st}] Доменов: ${hits.size}, блокировок: ${rejects}${top ? `\n${top}` : ""}`;
      showToast(msg.replace(/\n/g, " · "), st === "IDLE" ? "warn" : "ok");
    };
    freezeBtn.parentElement.appendChild(capBtn);
    freezeBtn.parentElement.appendChild(showBtn);
  }
  let filterIp = "";
  let filterProto = "";
  let searchQuery = "";
  let ws = null;
  let logsWs = null;
  let pollTimer = null;
  let wsFallbackTimer = null;
  let logsRetryTimer = null;
  let logsRetries = 0;
  let closeAllArmedUntil = 0;
  let latestConns = [];
  let blockedItems = [];
  const MAX_BLOCKED = 60;
  const blockedBadgeEl = $("dashAnBlockedBadge");
  const splitRuEl = $("dashSplitRu");
  const splitGlEl = $("dashSplitGlobal");
  const splitBkEl = $("dashSplitBlk");
  const cntRuEl = $("dashCntRu");
  const cntGlEl = $("dashCntGlobal");
  const cntBkEl = $("dashCntBlk");
  const goBlockedEl = $("dashGoBlocked");

  const isRuSvc = (key) => window.DashIcons?.isRuKey
    ? window.DashIcons.isRuKey(key)
    : ["ru", "bank", "yandex", "vk", "ozon", "wb", "avito", "gov", "carrier"].includes(key);

  function updateTrafficSplit() {
    let ru = 0;
    let gl = 0;
    let bkActive = 0;
    for (const c of latestConns) {
      if (String(c?.metadata?.type || "").toLowerCase() === "inner") continue;
      const s = window.DashIcons ? window.DashIcons.classify(c) : { key: "other" };
      if (s.key === "adblock") bkActive++;
      else if (isRuSvc(s.key)) ru++;
      else gl++;
    }
    const barTotal = ru + gl + bkActive;
    if (cntRuEl) cntRuEl.textContent = String(ru);
    if (cntGlEl) cntGlEl.textContent = String(gl);
    if (cntBkEl) cntBkEl.textContent = String(blockedItems.length);
    if (splitRuEl) splitRuEl.style.width = barTotal ? `${(ru / barTotal) * 100}%` : "0%";
    if (splitGlEl) splitGlEl.style.width = barTotal ? `${(gl / barTotal) * 100}%` : "0%";
    if (splitBkEl) splitBkEl.style.width = barTotal ? `${(bkActive / barTotal) * 100}%` : "0%";
  }

  const PROTO_SVGS = {
    quic: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="13 2 3 14 12 14 11 22 21 10 12 10 13 2"/></svg>`,
    https: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>`,
    http: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a13 13 0 0 1 0 18M12 3a13 13 0 0 0 0 18"/></svg>`,
    dns: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="6" rx="1.5"/><rect x="3" y="14" width="18" height="6" rx="1.5"/><line x1="7" y1="7" x2="7.01" y2="7"/><line x1="7" y1="17" x2="7.01" y2="17"/></svg>`,
    voice: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" aria-hidden="true"><path d="M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/></svg>`,
    wg: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2l8 4v6c0 5-3.5 9-8 10-4.5-1-8-5-8-10V6l8-4z"/></svg>`,
    ssh: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="4 17 10 11 4 5"/><line x1="12" y1="19" x2="20" y2="19"/></svg>`,
    ntp: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><polyline points="12 7 12 12 15 15"/></svg>`,
    tunnel: `<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/></svg>`
  };

  // Strict, no-guessing protocol detection using only reliable Mihomo metadata and dedicated RFC ports.
  function detectProtoBadge(net, port, meta) {
    const n = String(net || "").toUpperCase() || "TCP";
    const p = Number(port) || 0;
    const type = String(meta?.type || "").toLowerCase();
    // 1. Explicit QUIC reported directly by Mihomo core
    if (n === "QUIC") return { label: "QUIC", svg: PROTO_SVGS.quic, cls: "dash-proto-udp" };
    // 2. Mihomo internal upstream/proxy tunnel (explicit metadata.type === "Inner")
    if (type === "inner") return { label: "Tunnel", svg: PROTO_SVGS.tunnel, cls: n === "UDP" ? "dash-proto-udp" : "dash-proto-tcp" };
    // 3. Dedicated standard ports with near-100% accuracy (no guessing on 80/443/ephemeral ports)
    if (p === 53) return { label: "DNS", svg: PROTO_SVGS.dns, cls: n === "UDP" ? "dash-proto-udp" : "dash-proto-tcp" };
    if (n === "TCP" && p === 853) return { label: "DoT", svg: PROTO_SVGS.dns, cls: "dash-proto-tcp" };
    if (n === "UDP" && p === 123) return { label: "NTP", svg: PROTO_SVGS.ntp, cls: "dash-proto-udp" };
    if (n === "TCP" && p === 22) return { label: "SSH", svg: PROTO_SVGS.ssh, cls: "dash-proto-tcp" };
    // 4. Honest raw L4 transport fallback
    return { label: n, svg: "", cls: n === "UDP" ? "dash-proto-udp" : "dash-proto-tcp" };
  }

  function makeProtoPill(net, port, meta) {
    const info = detectProtoBadge(net, port, meta);
    const el = document.createElement("span");
    el.className = `dash-proto ${info.cls}`;
    el.style.display = "inline-flex";
    el.style.alignItems = "center";
    el.style.gap = "3px";
    if (info.svg) el.innerHTML = info.svg;
    el.appendChild(document.createTextNode(info.label));
    return el;
  }

  function fmtBytes(n) {
    const v = Number(n) || 0;
    if (v >= 1048576) return `${(v / 1048576).toFixed(1)} MB`;
    if (v >= 1024) return `${Math.round(v / 1024)} KB`;
    return `${v} B`;
  }

  function stopStream() {
    if (ws) { try { ws.close(); } catch (_) {} ws = null; }
    if (logsWs) { try { logsWs.close(); } catch (_) {} logsWs = null; }
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
    if (wsFallbackTimer) { clearTimeout(wsFallbackTimer); wsFallbackTimer = null; }
    if (logsRetryTimer) { clearTimeout(logsRetryTimer); logsRetryTimer = null; }
    logsRetries = 0;
  }

  function updateBlockedBadge() {
    if (!blockedBadgeEl) return;
    blockedBadgeEl.textContent = String(blockedItems.length);
    blockedBadgeEl.className = `badge mono ${blockedItems.length > 0 ? "dash-adblock-badge" : "badge-muted"}`;
  }

  function parseBlockedLog(msg) {
    const p = String(msg?.payload || "");
    if (!p) return null;
    if (!/REJECT|Фильтр|hagezi|oisd|adguard|1hosts|adblock/i.test(p)) return null;
    // Example Mihomo line: "[TCP] 198.18.0.1:51234 --> doubleclick.net:443 match RuleSet(hagezi-pro) using 🛡 Фильтр[REJECT]"
    const mHost = p.match(/-->\s*([^\s:]+)(?::(\d+))?/);
    const mSrc = p.match(/\[(TCP|UDP)\]\s+([^\s:]+)/i);
    const mRule = p.match(/match\s+([^\s]+(?:\([^)]*\))?)/i);
    const now = new Date();
    const ts = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}:${String(now.getSeconds()).padStart(2, "0")}`;
    return {
      proto: mSrc ? mSrc[1].toUpperCase() : "TCP",
      src: mSrc ? mSrc[2] : "—",
      host: mHost ? mHost[1] : p.slice(0, 60),
      port: mHost && mHost[2] ? mHost[2] : "",
      rule: mRule ? mRule[1] : "REJECT",
      ts
    };
  }

  function scheduleLogsReconnect() {
    if (!enabled || logsRetryTimer) return;
    const delay = Math.min(1000 * Math.pow(2, logsRetries), 15000);
    logsRetries++;
    logsRetryTimer = setTimeout(() => {
      logsRetryTimer = null;
      if (enabled) startLogsStream();
    }, delay);
  }

  function startLogsStream() {
    if (logsRetryTimer) { clearTimeout(logsRetryTimer); logsRetryTimer = null; }
    if (logsWs) { try { logsWs.close(); } catch (_) {} logsWs = null; }
    if (!window.MihomoAPI?.openLogsWS) return;
    try {
      logsWs = window.MihomoAPI.openLogsWS({
        level: "info",
        onMessage: (data) => {
          logsRetries = 0;
          const item = parseBlockedLog(data);
          if (!item) return;
          blockedItems.unshift(item);
          if (blockedItems.length > MAX_BLOCKED) blockedItems.length = MAX_BLOCKED;
          updateBlockedBadge();
          if (viewMode === "blocked" && !frozen) render();
        },
        onError: () => scheduleLogsReconnect(),
        onClose: () => scheduleLogsReconnect()
      });
    } catch (_) {
      scheduleLogsReconnect();
    }
  }

  function setStatus(text, cls) {
    if (!statusBadge) return;
    statusBadge.textContent = text;
    statusBadge.className = `badge ${cls || "badge-muted"} mono`;
  }

  function startStream() {
    stopStream();
    startLogsStream();
    setStatus("Старт...", "badge-muted");
    let gotWs = false;
    try {
      ws = window.MihomoAPI.openConnectionsWS({
        interval: 1000,
        onMessage: (data) => {
          gotWs = true;
          if (wsFallbackTimer) { clearTimeout(wsFallbackTimer); wsFallbackTimer = null; }
          if (frozen) return;
          latestConns = Array.isArray(data?.connections) ? data.connections : [];
          setStatus(`Live · ${latestConns.length}`, "badge-ok");
          render();
        },
        onError: () => {
          if (!gotWs && enabled) fallbackPoll();
        },
        onClose: () => {
          if (enabled && !pollTimer) fallbackPoll();
        }
      });
    } catch (_) {
      fallbackPoll();
    }
    wsFallbackTimer = setTimeout(() => {
      wsFallbackTimer = null;
      if (enabled && !gotWs && !pollTimer) fallbackPoll();
    }, 1500);
  }

  function fallbackPoll() {
    if (wsFallbackTimer) { clearTimeout(wsFallbackTimer); wsFallbackTimer = null; }
    if (ws) { try { ws.close(); } catch (_) {} ws = null; }
    const tick = async () => {
      if (!enabled || frozen) return;
      const r = await window.MihomoAPI.getConnections().catch(() => ({ ok: false }));
      if (r.ok) {
        latestConns = Array.isArray(r.data?.connections) ? r.data.connections : [];
        setStatus(`HTTP · ${latestConns.length}`, "badge-ok");
      } else {
        setStatus("API недоступен", "badge-err");
      }
      render();
    };
    tick();
    pollTimer = setInterval(tick, 2000);
  }

  function renderClientChips() {
    if (!clientChipsEl) return;
    const ips = [...new Set(latestConns.map((c) => c?.metadata?.sourceIP).filter(Boolean))].sort();
    clientChipsEl.innerHTML = "";
    const add = (label, val) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = `dash-chip-btn mono${filterIp === val ? " active" : ""}`;
      b.textContent = label;
      b.onclick = () => { filterIp = val; render(); };
      clientChipsEl.appendChild(b);
    };
    add("Все", "");
    for (const ip of ips) {
      add(ip === "198.18.0.1" ? "Смартфон" : ip, ip);
    }
  }

  function filteredConns() {
    const q = searchQuery.trim().toLowerCase();
    return latestConns.filter((c) => {
      const m = c?.metadata || {};
      if (filterIp && m.sourceIP !== filterIp) return false;
      if (filterProto) {
        const netLow = String(m.network || "").toLowerCase();
        const l7Low = detectProtoBadge(m.network, m.destinationPort, m).label.toLowerCase();
        if (netLow !== filterProto && l7Low !== filterProto) return false;
      }
      if (q) {
        const isInner = String(m.type || "").toLowerCase() === "inner";
        const svcLbl = isInner ? "туннель tunnel mihomo" : (window.DashIcons ? window.DashIcons.classify(c).label : "");
        const hay = `${m.host || ""} ${m.destinationIP || ""} ${m.sourceIP || ""} ${m.process || ""} ${c.rule || ""} ${c.rulePayload || ""} ${(c.chains || []).join(" ")} ${svcLbl}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    }).sort((a, b) => ((b.download || 0) + (b.upload || 0)) - ((a.download || 0) + (a.upload || 0)));
  }

  function sendToRule(hostOrIp) {
    if (!hostOrIp) return;
    if (typeof switchTab === "function") switchTab("network");
    if (typeof switchSubtab === "function") switchSubtab("rules");
    const domBtn = document.querySelector('#gePickerModeSeg button[data-ge-mode="domains"]');
    if (domBtn) domBtn.click();
    const inp = $("geDomainInput");
    if (inp) {
      const cur = inp.value.trim();
      inp.value = cur ? `${cur}\n${hostOrIp}` : hostOrIp;
      inp.dispatchEvent(new Event("input", { bubbles: true }));
      inp.focus();
      showToast(`Добавлено в поле правила: ${hostOrIp}`, "ok");
    }
  }

  function renderList(items) {
    if (groupByHost) {
      const byHost = new Map();
      for (const c of items) {
        const m = c?.metadata || {};
        const key = (m.host || m.destinationIP || "—").toLowerCase();
        if (!byHost.has(key)) {
          byHost.set(key, { key, sample: c, count: 0, dl: 0, ul: 0, ids: [], procs: new Set(), protos: new Map() });
        }
        const g = byHost.get(key);
        g.count++;
        g.dl += c.download || 0;
        g.ul += c.upload || 0;
        g.ids.push(c.id);
        const pn = m.process || (m.processPath ? m.processPath.split("/").pop() : "");
        if (pn) g.procs.add(pn);
        if (m.network) {
          const pInfo = detectProtoBadge(m.network, m.destinationPort, m);
          g.protos.set(pInfo.label, { net: m.network, port: m.destinationPort, meta: m });
        }
      }
      const grouped = [...byHost.values()].sort((a, b) => (b.dl + b.ul) - (a.dl + a.ul)).slice(0, 60);
      for (const g of grouped) {
        const c = g.sample;
        const m = c?.metadata || {};
        const svc = window.DashIcons ? window.DashIcons.classify(c) : { label: "Сеть", color: "#94a3b8" };
        const chains = (c.chains || []).slice().reverse().join(" → ");
        const row = document.createElement("div");
        row.className = "dash-conn-row";

        const head = document.createElement("div");
        head.className = "dash-conn-head";
        const hostEl = document.createElement("div");
        hostEl.className = "dash-conn-host mono";
        hostEl.style.display = "flex";
        hostEl.style.alignItems = "center";
        hostEl.style.gap = "6px";
        if (window.DashIcons?.makeIconSpan) hostEl.appendChild(window.DashIcons.makeIconSpan(svc));
        const hostTxt = document.createElement("span");
        hostTxt.style.overflow = "hidden";
        hostTxt.style.textOverflow = "ellipsis";
        hostTxt.textContent = `${g.key}${g.count > 1 ? ` · ×${g.count}` : ""}`;
        hostEl.appendChild(hostTxt);
        const sizeEl = document.createElement("span");
        sizeEl.className = "badge badge-muted mono";
        sizeEl.textContent = `↓${fmtBytes(g.dl)} ↑${fmtBytes(g.ul)}`;
        head.appendChild(hostEl);
        head.appendChild(sizeEl);

        const meta = document.createElement("div");
        meta.className = "dash-conn-meta mono";
        for (const pv of g.protos.values()) {
          meta.appendChild(makeProtoPill(pv.net, pv.port, pv.meta));
        }
        if (g.procs.size) {
          const pp = document.createElement("span");
          pp.className = "dash-proto dash-proto-proc";
          pp.textContent = [...g.procs].slice(0, 2).join(", ");
          meta.appendChild(pp);
        }
        const mt = document.createElement("span");
        mt.textContent = chains || "—";
        meta.appendChild(mt);

        const actions = document.createElement("div");
        actions.className = "dash-conn-actions";
        const ruleBtn = document.createElement("button");
        ruleBtn.type = "button";
        ruleBtn.className = "btn btn-xs btn-ghost";
        ruleBtn.textContent = "+ В правило";
        ruleBtn.onclick = () => { vib(); sendToRule(g.key); };
        const closeBtn = document.createElement("button");
        closeBtn.type = "button";
        closeBtn.className = "btn btn-xs btn-danger";
        closeBtn.textContent = g.count > 1 ? `Закрыть (${g.count})` : "Закрыть";
        closeBtn.onclick = async () => {
          vib();
          const res = await Promise.allSettled(g.ids.map((id) => window.MihomoAPI.closeConnection(id)));
          const closedSet = new Set();
          res.forEach((r, i) => { if (r.status === "fulfilled" && r.value?.ok !== false) closedSet.add(g.ids[i]); });
          latestConns = latestConns.filter((x) => !closedSet.has(x.id));
          showToast(`Закрыто: ${closedSet.size}`, closedSet.size === g.ids.length ? "ok" : "warn");
          render();
        };
        actions.appendChild(ruleBtn);
        actions.appendChild(closeBtn);
        row.appendChild(head);
        row.appendChild(meta);
        row.appendChild(actions);
        listEl.appendChild(row);
      }
      return;
    }
    const slice = items.slice(0, 60);
    for (const c of slice) {
      const m = c?.metadata || {};
      const host = m.host || m.destinationIP || "—";
      const svc = window.DashIcons ? window.DashIcons.classify(c) : { label: "Сеть", color: "#94a3b8" };
      const chains = (c.chains || []).slice().reverse().join(" → ");

      const row = document.createElement("div");
      row.className = "dash-conn-row";

      const head = document.createElement("div");
      head.className = "dash-conn-head";
      const hostEl = document.createElement("div");
      hostEl.className = "dash-conn-host mono";
      hostEl.style.display = "flex";
      hostEl.style.alignItems = "center";
      hostEl.style.gap = "6px";
      if (window.DashIcons?.makeIconSpan) hostEl.appendChild(window.DashIcons.makeIconSpan(svc));
      const hostTxt = document.createElement("span");
      hostTxt.style.overflow = "hidden";
      hostTxt.style.textOverflow = "ellipsis";
      hostTxt.textContent = `${host}:${m.destinationPort || ""}`;
      hostEl.appendChild(hostTxt);
      const sizeEl = document.createElement("span");
      sizeEl.className = "badge badge-muted mono";
      sizeEl.textContent = `↓${fmtBytes(c.download)} ↑${fmtBytes(c.upload)}`;
      head.appendChild(hostEl);
      head.appendChild(sizeEl);

      const meta = document.createElement("div");
      meta.className = "dash-conn-meta mono";
      meta.appendChild(makeProtoPill(m.network, m.destinationPort, m));
      const procName = m.process || (m.processPath ? m.processPath.split("/").pop() : "");
      if (procName) {
        const procPill = document.createElement("span");
        procPill.className = "dash-proto dash-proto-proc";
        procPill.textContent = procName;
        meta.appendChild(procPill);
      }
      const metaTxt = document.createElement("span");
      const isInner = String(m.type || "").toLowerCase() === "inner";
      metaTxt.textContent = `${isInner ? "Mihomo" : (m.sourceIP || "—")} · ${chains || "—"}`;
      meta.appendChild(metaTxt);

      const ruleTxt = c.rule ? `${c.rule}${c.rulePayload ? `: ${c.rulePayload}` : ""}` : "";
      const ruleRow = ruleTxt ? document.createElement("div") : null;
      if (ruleRow) {
        ruleRow.className = "dash-conn-rule mono";
        ruleRow.textContent = `Правило: ${ruleTxt}`;
      }

      const actions = document.createElement("div");
      actions.className = "dash-conn-actions";
      const ruleBtn = document.createElement("button");
      ruleBtn.type = "button";
      ruleBtn.className = "btn btn-xs btn-ghost";
      ruleBtn.textContent = "+ В правило";
      ruleBtn.onclick = () => { vib(); sendToRule(m.host || m.destinationIP || ""); };
      const closeBtn = document.createElement("button");
      closeBtn.type = "button";
      closeBtn.className = "btn btn-xs btn-danger";
      closeBtn.textContent = "Закрыть";
      closeBtn.onclick = async () => {
        vib();
        const r = await window.MihomoAPI.closeConnection(c.id).catch(() => ({ ok: false }));
        if (r?.ok !== false) {
          latestConns = latestConns.filter((x) => x.id !== c.id);
          showToast("Соединение закрыто", "ok");
        } else {
          showToast("Не удалось закрыть соединение", "err");
        }
        render();
      };
      actions.appendChild(ruleBtn);
      actions.appendChild(closeBtn);

      row.appendChild(head);
      row.appendChild(meta);
      if (ruleRow) row.appendChild(ruleRow);
      row.appendChild(actions);
      listEl.appendChild(row);
    }
    if (items.length > 60) {
      const more = document.createElement("div");
      more.className = "hint";
      more.textContent = `Показаны топ 60 из ${items.length} соединений`;
      listEl.appendChild(more);
    }
  }

  function renderFlow(items) {
    const groups = new Map();
    for (const c of items) {
      const m = c?.metadata || {};
      const isInner = String(m.type || "").toLowerCase() === "inner";
      const src = isInner ? "Mihomo" : (m.sourceIP === "198.18.0.1" ? "Смартфон" : (m.sourceIP || "—"));
      const chains = c.chains || [];
      const grp = chains.length > 1 ? chains[chains.length - 1] : (chains[0] || "—");
      const node = chains[0] || "—";
      const key = `${src}|${grp}|${node}`;
      if (!groups.has(key)) groups.set(key, { src, grp, node, count: 0, bytes: 0, svcs: new Map() });
      const g = groups.get(key);
      g.count++;
      g.bytes += (c.download || 0) + (c.upload || 0);
      if (window.DashIcons) {
        const s = isInner
          ? { key: "tunnel", label: "Туннель", svg: PROTO_SVGS.tunnel, color: "#94a3b8" }
          : window.DashIcons.classify(c);
        const cur = g.svcs.get(s.key) || { svc: s, count: 0 };
        cur.count++;
        g.svcs.set(s.key, cur);
      }
    }
    const sorted = [...groups.values()].sort((a, b) => b.bytes - a.bytes);
    for (const f of sorted) {
      const card = document.createElement("div");
      card.className = "dash-flow-card";
      const line = document.createElement("div");
      line.className = "dash-flow-line";

      const nSrc = document.createElement("span");
      nSrc.className = "dash-flow-node mono";
      nSrc.textContent = f.src;
      const a1 = document.createElement("span");
      a1.className = "dash-flow-arrow";
      a1.textContent = "→";
      const nGrp = document.createElement("span");
      nGrp.className = "dash-flow-node";
      nGrp.textContent = `${f.grp} (${f.count})`;
      const a2 = document.createElement("span");
      a2.className = "dash-flow-arrow";
      a2.textContent = "→";
      const nDst = document.createElement("span");
      nDst.className = "dash-flow-node dash-flow-dest";
      nDst.textContent = f.node;

      line.appendChild(nSrc);
      line.appendChild(a1);
      line.appendChild(nGrp);
      if (f.node !== f.grp) {
        line.appendChild(a2);
        line.appendChild(nDst);
      }
      card.appendChild(line);

      if (f.svcs.size && window.DashIcons) {
        const row = document.createElement("div");
        row.className = "dash-svc-row";
        for (const item of [...f.svcs.values()].sort((a, b) => b.count - a.count).slice(0, 6)) {
          row.appendChild(window.DashIcons.makeChip(item.svc, item.count));
        }
        card.appendChild(row);
      }
      listEl.appendChild(card);
    }
  }

  function renderBlocked() {
    const q = searchQuery.trim().toLowerCase();
    const items = blockedItems.filter((b) => {
      if (filterIp && b.src !== filterIp) return false;
      if (filterProto) {
        const netLow = b.proto.toLowerCase();
        const l7Low = detectProtoBadge(b.proto, b.port).label.toLowerCase();
        if (netLow !== filterProto && l7Low !== filterProto) return false;
      }
      if (q && !`${b.host} ${b.src} ${b.rule}`.toLowerCase().includes(q)) return false;
      return true;
    });

    const sumBar = document.createElement("div");
    sumBar.className = "dash-an-summary dash-adblock-bar";
    const left = document.createElement("span");
    left.className = "mono";
    left.style.display = "inline-flex";
    left.style.alignItems = "center";
    left.style.gap = "6px";
    const abProf = window.DashIcons?.getAdblockProfile ? window.DashIcons.getAdblockProfile() : null;
    if (abProf?.svg || window.DashIcons?.SVGS?.adblock) {
      const ico = document.createElement("span");
      ico.className = "dash-svc-ico";
      ico.style.color = abProf?.color || "#f43f5e";
      ico.innerHTML = abProf?.svg || window.DashIcons.SVGS.adblock;
      left.appendChild(ico);
    }
    left.appendChild(document.createTextNode(`Заблокировано: ${items.length}`));
    const clrBtn = document.createElement("button");
    clrBtn.type = "button";
    clrBtn.className = "btn btn-xs btn-ghost";
    clrBtn.textContent = "Очистить";
    clrBtn.onclick = () => {
      vib();
      blockedItems = [];
      updateBlockedBadge();
      render();
    };
    sumBar.appendChild(left);
    sumBar.appendChild(clrBtn);
    listEl.appendChild(sumBar);

    if (!items.length) {
      const h = document.createElement("div");
      h.className = "hint";
      h.textContent = "Пока блокировок нет — откройте сайт с рекламой/трекерами, и они появятся здесь в реальном времени.";
      listEl.appendChild(h);
      return;
    }

    for (const b of items) {
      const row = document.createElement("div");
      row.className = "dash-conn-row dash-adblock-row";

      const head = document.createElement("div");
      head.className = "dash-conn-head";
      const hostEl = document.createElement("div");
      hostEl.className = "dash-conn-host mono";
      hostEl.style.display = "flex";
      hostEl.style.alignItems = "center";
      hostEl.style.gap = "6px";
      const abRowProf = window.DashIcons?.getAdblockProfile ? window.DashIcons.getAdblockProfile() : null;
      if (abRowProf?.svg || window.DashIcons?.SVGS?.adblock) {
        const ico = document.createElement("span");
        ico.className = "dash-svc-ico";
        ico.style.color = abRowProf?.color || "#f43f5e";
        ico.innerHTML = abRowProf?.svg || window.DashIcons.SVGS.adblock;
        hostEl.appendChild(ico);
      }
      const ht = document.createElement("span");
      ht.style.overflow = "hidden";
      ht.style.textOverflow = "ellipsis";
      ht.textContent = `${b.host}${b.port ? `:${b.port}` : ""}`;
      hostEl.appendChild(ht);

      const tsEl = document.createElement("span");
      tsEl.className = "badge badge-muted mono";
      tsEl.textContent = b.ts;
      head.appendChild(hostEl);
      head.appendChild(tsEl);

      const meta = document.createElement("div");
      meta.className = "dash-conn-meta mono";
      const protoPill = document.createElement("span");
      protoPill.className = "dash-proto dash-proto-adb";
      protoPill.textContent = b.proto;
      meta.appendChild(protoPill);
      const mt = document.createElement("span");
      mt.textContent = `${b.src} · ${b.rule}`;
      meta.appendChild(mt);

      const actions = document.createElement("div");
      actions.className = "dash-conn-actions";
      const unblockBtn = document.createElement("button");
      unblockBtn.type = "button";
      unblockBtn.className = "btn btn-xs btn-accent";
      unblockBtn.textContent = "Разрешить";
      unblockBtn.onclick = async () => {
        vib();
        unblockBtn.disabled = true;
        try {
          const safeHost = String(b.host || "").replace(/[^a-zA-Z0-9._-]/g, "");
          if (!safeHost) return;
          const r = await ksuExec(`${ACT} domain-rules-add-batch '${safeHost}' 'DIRECT'`, 20000);
          if (r.errno === 0) showToast(`Разрешено (DIRECT): ${safeHost}`, "ok");
          else showToast(`Ошибка: ${(r.stderr || r.stdout || "").slice(0, 80)}`, "err");
        } catch (_) {
          showToast("Не удалось добавить правило", "err");
        } finally {
          unblockBtn.disabled = false;
        }
      };
      const allowBtn = document.createElement("button");
      allowBtn.type = "button";
      allowBtn.className = "btn btn-xs btn-ghost";
      allowBtn.textContent = "+ В правило";
      allowBtn.onclick = () => { vib(); sendToRule(b.host); };
      actions.appendChild(unblockBtn);
      actions.appendChild(allowBtn);

      row.appendChild(head);
      row.appendChild(meta);
      row.appendChild(actions);
      listEl.appendChild(row);
    }
  }

  function render() {
    if (groupBtn) groupBtn.style.display = viewMode === "list" ? "" : "none";
    renderClientChips();
    updateTrafficSplit();
    listEl.innerHTML = "";
    if (!enabled) {
      const h = document.createElement("div");
      h.className = "hint";
      h.textContent = "Анализатор выключен (0% нагрузки). Нажмите «Включить» для просмотра живых соединений и блокировок рекламы.";
      listEl.appendChild(h);
      return;
    }
    if (viewMode === "blocked") {
      renderBlocked();
      return;
    }
    const items = filteredConns();
    if (!items.length) {
      const h = document.createElement("div");
      h.className = "hint";
      h.textContent = "Подходящих активных соединений нет";
      listEl.appendChild(h);
      return;
    }
    const totDl = items.reduce((s, c) => s + (c.download || 0), 0);
    const totUl = items.reduce((s, c) => s + (c.upload || 0), 0);
    const sumBar = document.createElement("div");
    sumBar.className = "dash-an-summary";
    const sumTxt = document.createElement("span");
    sumTxt.className = "mono";
    sumTxt.textContent = `${items.length} соед. · ↓${fmtBytes(totDl)} · ↑${fmtBytes(totUl)}`;
    const closeAllBtn = document.createElement("button");
    closeAllBtn.type = "button";
    closeAllBtn.className = "btn btn-xs btn-danger";
    closeAllBtn.textContent = Date.now() < closeAllArmedUntil ? "Точно закрыть?" : "Закрыть все";
    closeAllBtn.onclick = async () => {
      vib();
      if (Date.now() >= closeAllArmedUntil) {
        closeAllArmedUntil = Date.now() + 3000;
        closeAllBtn.textContent = "Точно закрыть?";
        setTimeout(() => { if (Date.now() >= closeAllArmedUntil) render(); }, 3050);
        return;
      }
      closeAllArmedUntil = 0;
      const results = await Promise.allSettled(items.map((c) => window.MihomoAPI.closeConnection(c.id)));
      const closedIds = new Set();
      let failed = 0;
      results.forEach((r, i) => {
        if (r.status === "fulfilled" && r.value?.ok !== false) closedIds.add(items[i].id);
        else failed++;
      });
      latestConns = latestConns.filter((c) => !closedIds.has(c.id));
      showToast(failed ? `Закрыто: ${closedIds.size}, ошибок: ${failed}` : `Закрыто соединений: ${closedIds.size}`, failed ? "warn" : "ok");
      render();
    };
    sumBar.appendChild(sumTxt);
    sumBar.appendChild(closeAllBtn);
    listEl.appendChild(sumBar);
    if (viewMode === "flow") renderFlow(items);
    else renderList(items);
  }

  function setEnabled(next) {
    enabled = Boolean(next);
    if (!enabled) frozen = false;
    if (freezeBtn) { freezeBtn.textContent = frozen ? "Продолжить" : "Пауза"; freezeBtn.classList.toggle("btn-accent", frozen); freezeBtn.classList.toggle("btn-ghost", !frozen); }
    toggleBtn.setAttribute("aria-checked", enabled ? "true" : "false");
    toggleBtn.classList.toggle("on", enabled);
    if (enabled) startStream();
    else {
      stopStream();
      latestConns = [];
      blockedItems = [];
      updateBlockedBadge();
      setStatus("Выкл", "badge-muted");
    }
    render();
  }

  toggleBtn.addEventListener("click", () => { vib(); setEnabled(!enabled); });
  if (freezeBtn) {
    freezeBtn.addEventListener("click", () => {
      if (!enabled) return;
      vib();
      frozen = !frozen;
      freezeBtn.textContent = frozen ? "Продолжить" : "Пауза";
      freezeBtn.classList.toggle("btn-accent", frozen);
      freezeBtn.classList.toggle("btn-ghost", !frozen);
      setStatus(frozen ? `Пауза · ${latestConns.length}` : `Live · ${latestConns.length}`, frozen ? "badge-warn" : "badge-ok");
    });
  }
  if (groupBtn) {
    groupBtn.addEventListener("click", () => {
      vib();
      groupByHost = !groupByHost;
      try { localStorage.setItem("nb_an_group", groupByHost ? "1" : "0"); } catch (_) {}
      groupBtn.classList.toggle("btn-accent", groupByHost);
      groupBtn.classList.toggle("btn-ghost", !groupByHost);
      render();
    });
  }
  if (viewSeg) {
    viewSeg.querySelectorAll("button").forEach((b) => {
      b.addEventListener("click", () => {
        viewMode = b.dataset.dashView || "list";
        viewSeg.querySelectorAll("button").forEach((x) => x.classList.toggle("active", x === b));
        render();
      });
    });
  }
  if (protoSel) protoSel.addEventListener("change", () => { filterProto = protoSel.value; render(); });
  if (searchEl) searchEl.addEventListener("input", () => { searchQuery = searchEl.value; render(); });
  if (goBlockedEl) {
    goBlockedEl.addEventListener("click", () => {
      vib();
      viewMode = "blocked";
      if (viewSeg) viewSeg.querySelectorAll("button").forEach((x) => x.classList.toggle("active", x.dataset.dashView === "blocked"));
      render();
    });
  }

  window.DashProto = { detectProtoBadge, makeProtoPill, PROTO_SVGS };
  window.DashAnalyzer = {
    setFilterIp(ip) {
      filterIp = ip || "";
      if (typeof state === "object" && state && !state.running) {
        showToast("Сначала запустите NetBypass", "warn");
        return;
      }
      if (!enabled) setEnabled(true);
      else render();
    },
    pauseIfHidden() {
      const visible = document.visibilityState === "visible" && state.tab === "network" && state.subtab === "analyzer";
      if (enabled && !visible) {
        stopStream();
        setStatus("Пауза", "badge-muted");
      } else if (enabled && !ws && !pollTimer && visible) {
        startStream();
      }
    },
    stopStream() {
      stopStream();
      if (enabled) setStatus("Пауза", "badge-muted");
    }
  };
  render();
})();
