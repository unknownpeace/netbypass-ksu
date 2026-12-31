/* Dashboard Module 2: Clients (click a client card to expand its active services & hosts) */
(function initDashClients() {
  const listEl = $("dashClientsList");
  const reloadBtn = $("dashClientsReloadBtn");
  if (!listEl) return;

  let loading = false;
  const expandedIps = new Set(["198.18.0.1"]);
  const ALIAS_KEY = "nb_client_aliases";

  function loadAliases() {
    try { return JSON.parse(localStorage.getItem(ALIAS_KEY) || "{}") || {}; }
    catch (_) { return {}; }
  }
  function saveAliases(map) {
    try { localStorage.setItem(ALIAS_KEY, JSON.stringify(map)); } catch (_) {}
  }
  function aliasKeyFor(cl) {
    const mac = String(cl?.mac || "").toUpperCase();
    if (mac && mac !== "TUN" && mac !== "-" && mac.includes(":")) return mac;
    return cl?.ip || "";
  }
  function getAlias(cl, map) {
    const mac = String(cl?.mac || "").toUpperCase();
    if (mac && mac !== "TUN" && mac !== "-" && map[mac]) return map[mac];
    return map[cl?.ip] || "";
  }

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

  function openAliasModal(cl, currentAlias, onSave) {
    const old = document.getElementById("dashClientAliasModal");
    if (old) old.remove();

    const backdrop = document.createElement("div");
    backdrop.id = "dashClientAliasModal";
    backdrop.className = "modal-backdrop";
    backdrop.style.zIndex = "70";
    backdrop.style.alignItems = "flex-start";
    backdrop.style.paddingTop = "88px";

    const box = document.createElement("div");
    box.className = "modal-sheet";
    box.style.maxWidth = "340px";

    const head = document.createElement("div");
    head.style.cssText = "font-size:15px;font-weight:700;margin-bottom:4px;";
    head.textContent = "Название устройства";

    const sub = document.createElement("div");
    sub.className = "hint mono";
    sub.style.cssText = "margin:0 0 12px 0;font-size:11.5px;";
    sub.textContent = `${cl.ip} · ${cl.mac}`;

    const inp = document.createElement("input");
    inp.type = "text";
    inp.className = "input";
    inp.maxLength = 32;
    inp.placeholder = "Например: Ноут, PS5, ТВ...";
    inp.value = currentAlias || "";
    inp.autocomplete = "off";
    inp.spellcheck = false;

    const btnRow = document.createElement("div");
    btnRow.style.cssText = "display:flex;gap:8px;justify-content:flex-end;margin-top:12px;";

    const close = () => {
      document.removeEventListener("keydown", onKey);
      backdrop.remove();
    };
    const submit = () => {
      const val = inp.value.trim().slice(0, 32);
      close();
      onSave(val);
    };
    const onKey = (ev) => {
      if (ev.key === "Escape") close();
      else if (ev.key === "Enter") submit();
    };

    const cancelBtn = document.createElement("button");
    cancelBtn.type = "button";
    cancelBtn.className = "btn btn-sm btn-ghost";
    cancelBtn.textContent = "Отмена";
    cancelBtn.onclick = close;

    if (currentAlias) {
      const clrBtn = document.createElement("button");
      clrBtn.type = "button";
      clrBtn.className = "btn btn-sm btn-danger";
      clrBtn.style.marginRight = "auto";
      clrBtn.textContent = "Сброс";
      clrBtn.onclick = () => { close(); onSave(""); };
      btnRow.appendChild(clrBtn);
    }

    const saveBtn = document.createElement("button");
    saveBtn.type = "button";
    saveBtn.className = "btn btn-sm btn-primary";
    saveBtn.textContent = "Сохранить";
    saveBtn.onclick = submit;

    btnRow.appendChild(cancelBtn);
    btnRow.appendChild(saveBtn);
    box.appendChild(head);
    box.appendChild(sub);
    box.appendChild(inp);
    box.appendChild(btnRow);
    backdrop.appendChild(box);
    backdrop.onclick = (ev) => { if (ev.target === backdrop) close(); };
    document.addEventListener("keydown", onKey);
    document.body.appendChild(backdrop);
    setTimeout(() => { inp.focus(); inp.select(); }, 20);
  }

  async function closeClientSessions(ip) {
    const res = await window.MihomoAPI.getConnections().catch(() => ({ ok: false }));
    if (!res.ok) { showToast("Mihomo API недоступен", "err"); return; }
    const targets = (res.data?.connections || []).filter((c) => c?.metadata?.sourceIP === ip);
    if (!targets.length) { showToast("Активных сессий нет", "ok"); return; }
    const results = await Promise.allSettled(targets.map((c) => window.MihomoAPI.closeConnection(c.id)));
    let closed = 0, failed = 0;
    for (const r of results) {
      if (r.status === "fulfilled" && r.value?.ok !== false) closed++;
      else failed++;
    }
    if (failed > 0 && closed === 0) showToast(`Не удалось закрыть сессии (${failed})`, "err");
    else if (failed > 0) showToast(`Сброшено: ${closed}, ошибок: ${failed}`, "warn");
    else showToast(`Сброшено сессий: ${closed}`, "ok");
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
        const aliases = loadAliases();
        const customAlias = getAlias(cl, aliases);
        const title = document.createElement("div");
        title.className = "tether-client-ip mono";
        title.textContent = `${isOpen ? "▾" : "▸"} ${customAlias || (cl.ip === "198.18.0.1" ? devInfo.label : cl.ip)}`;
        const sub = document.createElement("div");
        sub.className = "tether-client-mac mono";
        sub.textContent = `${customAlias ? cl.ip : (cl.ip === "198.18.0.1" ? "198.18.0.1" : devInfo.label)} · ${ifaceLabel(cl.iface)} · ${cl.mac}`;
        textWrap.appendChild(title);
        textWrap.appendChild(sub);
        left.appendChild(textWrap);

        const rightWrap = document.createElement("div");
        rightWrap.className = "row-gap";
        rightWrap.style.flexShrink = "0";
        const aliasBtn = document.createElement("button");
        aliasBtn.type = "button";
        aliasBtn.className = "btn btn-xs btn-ghost";
        aliasBtn.textContent = "✎";
        aliasBtn.title = "Переименовать устройство (по MAC, с запасом по IP)";
        aliasBtn.onclick = (ev) => {
          ev.stopPropagation();
          vib();
          const key = aliasKeyFor(cl);
          if (!key) return;
          openAliasModal(cl, customAlias, (trimmed) => {
            const map = loadAliases();
            if (trimmed) map[key] = trimmed;
            else delete map[key];
            saveAliases(map);
            showToast(trimmed ? `Сохранено: ${trimmed}` : "Название сброшено", "ok");
            load();
          });
        };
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
        rightWrap.appendChild(aliasBtn);
        rightWrap.appendChild(badge);

        top.appendChild(left);
        top.appendChild(rightWrap);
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

          // Compact L7 protocol summary strip (reuses DashProto from analyzer.js)
          if (window.DashProto?.detectProtoBadge) {
            const pMap = new Map();
            for (const c of clConns) {
              const info = window.DashProto.detectProtoBadge(c?.metadata?.network, c?.metadata?.destinationPort, c?.metadata);
              const cur = pMap.get(info.label) || { info, count: 0 };
              cur.count++;
              pMap.set(info.label, cur);
            }
            const pTop = [...pMap.values()].sort((a, b) => b.count - a.count).slice(0, 4);
            if (pTop.length) {
              const pRow = document.createElement("div");
              pRow.className = "dash-svc-row";
              for (const item of pTop) {
                const pill = document.createElement("span");
                pill.className = `dash-proto ${item.info.cls}`;
                pill.style.display = "inline-flex";
                pill.style.alignItems = "center";
                pill.style.gap = "3px";
                if (item.info.svg) pill.innerHTML = item.info.svg;
                pill.appendChild(document.createTextNode(`${item.info.label} ×${item.count}`));
                pRow.appendChild(pill);
              }
              card.appendChild(pRow);
            }
          }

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
        let armed = false;
        let armTimer = null;
        resetBtn.onclick = async (ev) => {
          ev.stopPropagation();
          vib();
          if (!armed) {
            armed = true;
            resetBtn.textContent = "Точно сбросить?";
            clearTimeout(armTimer);
            armTimer = setTimeout(() => { armed = false; resetBtn.textContent = "Сбросить сессии"; }, 3500);
            return;
          }
          clearTimeout(armTimer);
          armed = false;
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
