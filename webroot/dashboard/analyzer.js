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
  let viewMode = "list"; // "list" | "flow"
  let filterIp = "";
  let filterProto = "";
  let searchQuery = "";
  let ws = null;
  let pollTimer = null;
  let latestConns = [];

  function fmtBytes(n) {
    const v = Number(n) || 0;
    if (v >= 1048576) return `${(v / 1048576).toFixed(1)} MB`;
    if (v >= 1024) return `${Math.round(v / 1024)} KB`;
    return `${v} B`;
  }

  function stopStream() {
    if (ws) { try { ws.close(); } catch (_) {} ws = null; }
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
  }

  function setStatus(text, cls) {
    if (!statusBadge) return;
    statusBadge.textContent = text;
    statusBadge.className = `badge ${cls || "badge-muted"} mono`;
  }

  function startStream() {
    stopStream();
    setStatus("Подключение...", "badge-muted");
    let gotWs = false;
    try {
      ws = window.MihomoAPI.openConnectionsWS({
        interval: 1000,
        onMessage: (data) => {
          gotWs = true;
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
    setTimeout(() => {
      if (enabled && !gotWs && !pollTimer) fallbackPoll();
    }, 1500);
  }

  function fallbackPoll() {
    if (ws) { try { ws.close(); } catch (_) {} ws = null; }
    const tick = async () => {
      if (!enabled) return;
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
      if (filterProto && String(m.network || "").toLowerCase() !== filterProto) return false;
      if (q) {
        const hay = `${m.host || ""} ${m.destinationIP || ""} ${m.sourceIP || ""} ${(c.chains || []).join(" ")}`.toLowerCase();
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
      const net = String(m.network || "").toUpperCase();
      const protoPill = document.createElement("span");
      protoPill.className = `dash-proto ${net === "UDP" ? "dash-proto-udp" : "dash-proto-tcp"}`;
      protoPill.textContent = net || "TCP";
      meta.appendChild(protoPill);
      const metaTxt = document.createElement("span");
      metaTxt.textContent = `${m.sourceIP || "—"} · ${chains || "—"}`;
      meta.appendChild(metaTxt);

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
        await window.MihomoAPI.closeConnection(c.id).catch(() => {});
        latestConns = latestConns.filter((x) => x.id !== c.id);
        render();
      };
      actions.appendChild(ruleBtn);
      actions.appendChild(closeBtn);

      row.appendChild(head);
      row.appendChild(meta);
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
      const src = m.sourceIP === "198.18.0.1" ? "Смартфон" : (m.sourceIP || "—");
      const chains = c.chains || [];
      const grp = chains.length > 1 ? chains[chains.length - 1] : (chains[0] || "—");
      const node = chains[0] || "—";
      const key = `${src}|${grp}|${node}`;
      if (!groups.has(key)) groups.set(key, { src, grp, node, count: 0, bytes: 0, svcs: new Map() });
      const g = groups.get(key);
      g.count++;
      g.bytes += (c.download || 0) + (c.upload || 0);
      if (window.DashIcons) {
        const s = window.DashIcons.classify(c);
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

  function render() {
    renderClientChips();
    listEl.innerHTML = "";
    if (!enabled) {
      const h = document.createElement("div");
      h.className = "hint";
      h.textContent = "Анализатор выключен (0% нагрузки). Нажмите «Включить» для просмотра живых соединений.";
      listEl.appendChild(h);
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
    closeAllBtn.textContent = "Закрыть все";
    closeAllBtn.onclick = async () => {
      vib();
      await Promise.all(items.map((c) => window.MihomoAPI.closeConnection(c.id).catch(() => {})));
      const closedIds = new Set(items.map((c) => c.id));
      latestConns = latestConns.filter((c) => !closedIds.has(c.id));
      showToast(`Закрыто соединений: ${items.length}`, "ok");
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
    toggleBtn.setAttribute("aria-checked", enabled ? "true" : "false");
    toggleBtn.classList.toggle("on", enabled);
    if (enabled) startStream();
    else {
      stopStream();
      latestConns = [];
      setStatus("Выкл", "badge-muted");
    }
    render();
  }

  toggleBtn.addEventListener("click", () => { vib(); setEnabled(!enabled); });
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

  window.DashAnalyzer = {
    setFilterIp(ip) {
      filterIp = ip || "";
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
