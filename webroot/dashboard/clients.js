/* Dashboard Module 2: Clients (click a client card to expand its active services & hosts) */
(function initDashClients() {
  const listEl = $("dashClientsList");
  const reloadBtn = $("dashClientsReloadBtn");
  if (!listEl) return;

  let loading = false;
  const expandedIps = new Set(["198.18.0.1"]);

  function ifaceLabel(name) {
    if (!name) return "Локально";
    if (/^(rndis|ncm|usb|eth)/.test(name)) return `USB (${name})`;
    if (/^bt-pan/.test(name)) return `BT (${name})`;
    return `Wi-Fi (${name})`;
  }

  function fmtBytes(n) {
    const v = Number(n) || 0;
    if (v >= 1048576) return `${(v / 1048576).toFixed(1)} MB`;
    if (v >= 1024) return `${Math.round(v / 1024)} KB`;
    return `${v} B`;
  }

  async function closeClientSessions(ip) {
    const res = await window.MihomoAPI.getConnections().catch(() => ({ ok: false }));
    if (!res.ok) { showToast("Mihomo API недоступен", "err"); return; }
    const targets = (res.data?.connections || []).filter((c) => c?.metadata?.sourceIP === ip);
    if (!targets.length) { showToast("Активных сессий нет", "ok"); return; }
    await Promise.all(targets.map((c) => window.MihomoAPI.closeConnection(c.id).catch(() => {})));
    showToast(`Сброшено сессий: ${targets.length}`, "ok");
    load();
  }

  async function load() {
    if (loading) return;
    loading = true;
    try {
      const [tRes, cRes] = await Promise.all([
        ksuExec(`${ACT} tether-info`, 6000).catch(() => ({ stdout: "" })),
        window.MihomoAPI.getConnections().catch(() => ({ ok: false }))
      ]);

      const lines = String(tRes.stdout || "").split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
      const tethered = [];
      for (const l of lines) {
        if (l.startsWith("CLIENT=")) {
          const [iface, ip, mac, st] = l.slice(7).split("|");
          if (ip) tethered.push({ iface, ip, mac: mac || "-", st: st || "", label: ip });
        }
      }

      const conns = cRes.ok && Array.isArray(cRes.data?.connections) ? cRes.data.connections : [];
      const byIp = new Map();
      for (const c of conns) {
        const ip = c?.metadata?.sourceIP || "";
        if (!ip) continue;
        if (!byIp.has(ip)) byIp.set(ip, []);
        byIp.get(ip).push(c);
      }

      const allClients = [
        { iface: "", ip: "198.18.0.1", mac: "TUN", st: state.running ? "REACHABLE" : "OFF", label: "Этот смартфон (198.18.0.1)" },
        ...tethered
      ];

      listEl.innerHTML = "";
      for (const cl of allClients) {
        const clConns = byIp.get(cl.ip) || [];
        const isOpen = expandedIps.has(cl.ip);
        const card = document.createElement("div");
        card.className = "dash-client-card";

        const top = document.createElement("div");
        top.className = "dash-client-top";
        top.style.cursor = "pointer";
        top.onclick = () => {
          if (expandedIps.has(cl.ip)) expandedIps.delete(cl.ip);
          else expandedIps.add(cl.ip);
          load();
        };

        const devInfo = window.DashDevice
          ? window.DashDevice.detect(cl, clConns)
          : { kind: "device", label: cl.label, color: "#94a3b8", svg: "" };

        const left = document.createElement("div");
        left.className = "dash-client-left";
        if (window.DashDevice) left.appendChild(window.DashDevice.makeDeviceBadge(devInfo));
        const textWrap = document.createElement("div");
        textWrap.style.minWidth = "0";
        const title = document.createElement("div");
        title.className = "tether-client-ip mono";
        title.textContent = `${isOpen ? "▾" : "▸"} ${cl.ip === "198.18.0.1" ? devInfo.label : cl.ip}`;
        const sub = document.createElement("div");
        sub.className = "tether-client-mac mono";
        sub.textContent = `${cl.ip === "198.18.0.1" ? "198.18.0.1" : devInfo.label} · ${ifaceLabel(cl.iface)} · ${cl.mac}`;
        textWrap.appendChild(title);
        textWrap.appendChild(sub);
        left.appendChild(textWrap);

        const badge = document.createElement("span");
        if (clConns.length > 0) {
          badge.className = "badge badge-ok";
          badge.textContent = `онлайн · ${clConns.length}`;
        } else if (cl.st === "REACHABLE") {
          badge.className = "badge badge-muted";
          badge.textContent = "в сети · 0";
        } else {
          badge.className = "badge badge-muted";
          badge.textContent = (cl.st || "idle").toLowerCase();
        }

        top.appendChild(left);
        top.appendChild(badge);
        card.appendChild(top);

        // Compact service icon strip (always visible if active)
        if (clConns.length && window.DashIcons) {
          const svcMap = new Map();
          for (const c of clConns) {
            const s = window.DashIcons.classify(c);
            const cur = svcMap.get(s.key) || { svc: s, count: 0, bytes: 0, hosts: new Set() };
            cur.count++;
            cur.bytes += (c.download || 0) + (c.upload || 0);
            const h = c?.metadata?.host || c?.metadata?.destinationIP;
            if (h) cur.hosts.add(h);
            svcMap.set(s.key, cur);
          }
          const topSvcs = [...svcMap.values()].sort((a, b) => b.count - a.count || b.bytes - a.bytes);
          const svcRow = document.createElement("div");
          svcRow.className = "dash-svc-row";
          for (const item of topSvcs.slice(0, 5)) {
            svcRow.appendChild(window.DashIcons.makeChip(item.svc, item.count));
          }
          card.appendChild(svcRow);

          // Expanded per-service breakdown when client card is clicked
          if (isOpen) {
            const detail = document.createElement("div");
            detail.className = "dash-client-detail";
            for (const item of topSvcs) {
              const row = document.createElement("div");
              row.className = "dash-svc-detail-row";
              const l = document.createElement("div");
              l.className = "dash-svc-detail-left";
              l.appendChild(window.DashIcons.makeIconSpan(item.svc));
              const nameWrap = document.createElement("div");
              nameWrap.style.minWidth = "0";
              const nm = document.createElement("div");
              nm.className = "dash-svc-detail-name";
              nm.textContent = item.svc.label;
              const hs = document.createElement("div");
              hs.className = "dash-svc-detail-hosts mono";
              hs.textContent = [...item.hosts].slice(0, 2).join(", ") || "—";
              nameWrap.appendChild(nm);
              nameWrap.appendChild(hs);
              l.appendChild(nameWrap);

              const r = document.createElement("div");
              r.className = "dash-svc-detail-stat mono";
              r.textContent = `${item.count} · ${fmtBytes(item.bytes)}`;

              row.appendChild(l);
              row.appendChild(r);
              detail.appendChild(row);
            }
            card.appendChild(detail);
          }
        } else if (isOpen) {
          const empty = document.createElement("div");
          empty.className = "hint mt-8";
          empty.textContent = "Активных соединений в Mihomo сейчас нет";
          card.appendChild(empty);
        }

        const btns = document.createElement("div");
        btns.className = "dash-conn-actions";
        const anBtn = document.createElement("button");
        anBtn.type = "button";
        anBtn.className = "btn btn-xs btn-primary";
        anBtn.textContent = "Анализ";
        anBtn.onclick = () => {
          vib();
          window.NetBypassDashboard?.openAnalyzer(cl.ip);
        };
        const resetBtn = document.createElement("button");
        resetBtn.type = "button";
        resetBtn.className = "btn btn-xs btn-danger";
        resetBtn.textContent = "Сбросить сессии";
        resetBtn.disabled = clConns.length === 0;
        resetBtn.onclick = async () => {
          vib();
          await closeClientSessions(cl.ip);
        };
        btns.appendChild(anBtn);
        btns.appendChild(resetBtn);
        card.appendChild(btns);

        listEl.appendChild(card);
      }
    } finally {
      loading = false;
    }
  }

  let liveTimer = null;
  function stopLive() {
    if (liveTimer) { clearInterval(liveTimer); liveTimer = null; }
  }
  function startLive() {
    stopLive();
    liveTimer = setInterval(() => {
      if (document.visibilityState === "visible" && state.tab === "network" && state.subtab === "clients") {
        load();
      } else {
        stopLive();
      }
    }, 2500);
  }

  if (reloadBtn) reloadBtn.addEventListener("click", () => { vib(); load(); });
  window.DashClients = {
    load() { load(); startLive(); },
    stopLive
  };
})();
