/* Active Tethering / Hotspot / USB Clients Card */
(function initTetherCard() {
  const card = $("tetherCard");
  const metaEl = $("tetherMeta");
  const trafEl = $("tetherTraffic");
  const listEl = $("tetherClients");
  if (!card || !listEl) return;

  function fmtBytes(n) {
    const v = Number(n) || 0;
    if (v >= 1073741824) return `${(v / 1073741824).toFixed(2)} GB`;
    if (v >= 1048576) return `${(v / 1048576).toFixed(1)} MB`;
    if (v >= 1024) return `${Math.round(v / 1024)} KB`;
    return `${v} B`;
  }

  function ifaceLabel(name) {
    if (/^(rndis|ncm|usb|eth)/.test(name)) return `USB (${name})`;
    if (/^bt-pan/.test(name)) return `BT (${name})`;
    return `Wi-Fi (${name})`;
  }

  let tetherInFlight = false;

  async function pollTether() {
    if (tetherInFlight) return;
    tetherInFlight = true;
    try {
      const res = await ksuExec(`${ACT} tether-info`, 6000);
      const lines = String(res.stdout || "").split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
      if (res.errno && res.errno !== 0) {
      card.hidden = false;
      if (metaEl) metaEl.textContent = "Ошибка";
      if (trafEl) trafEl.textContent = "—";
      listEl.innerHTML = "";
      const errDiv = document.createElement("div");
      errDiv.className = "hint";
      errDiv.style.color = "var(--err)";
      errDiv.textContent = `Ошибка tether-info: ${(res.stderr || `errno ${res.errno}`).trim()}`;
      listEl.appendChild(errDiv);
      return;
    }
    const active = lines.includes("ACTIVE=1");
      card.hidden = !active;
      if (!active) return;

      const ifaces = [];
      const clients = [];
      const mhConns = new Map();
      let mhApi = false;
      let tx = 0;
      let rx = 0;
      for (const l of lines) {
        if (l.startsWith("IFACE=")) {
          const [name, addr] = l.slice(6).split("|");
          if (name) ifaces.push(`${ifaceLabel(name)} · ${addr || ""}`);
        } else if (l.startsWith("CLIENT=")) {
          const [iface, ip, mac, st] = l.slice(7).split("|");
          if (ip) clients.push({ iface, ip, mac: mac || "-", st: st || "" });
        } else if (l.startsWith("TRAFFIC=")) {
          const [t, r] = l.slice(8).split("|");
          tx = Number(t) || 0;
          rx = Number(r) || 0;
        } else if (l === "MH_API=1") {
          mhApi = true;
        } else if (l.startsWith("MH_CONN=")) {
          const [ip, cnt] = l.slice(8).split("|");
          if (ip) mhConns.set(ip, Number(cnt) || 0);
        }
      }
      if (metaEl) metaEl.textContent = ifaces.join("  |  ") || "—";
      if (trafEl) trafEl.textContent = `↑ ${fmtBytes(tx)} · ↓ ${fmtBytes(rx)}`;
      listEl.innerHTML = "";
      if (!clients.length) {
        const h = document.createElement("div");
        h.className = "hint";
        h.textContent = "Нет подключённых клиентов";
        listEl.appendChild(h);
        return;
      }
      for (const c of clients) {
        const row = document.createElement("div");
        row.className = "tether-client";
        const left = document.createElement("div");
        left.style.minWidth = "0";
        const ip = document.createElement("div");
        ip.className = "tether-client-ip mono";
        ip.textContent = c.ip;
        const mac = document.createElement("div");
        mac.className = "tether-client-mac mono";
        mac.textContent = `${ifaceLabel(c.iface)} · ${c.mac}`;
        left.appendChild(ip);
        left.appendChild(mac);
        const right = document.createElement("div");
        right.className = "row-gap";
        const badge = document.createElement("span");
        const reachable = c.st === "REACHABLE";
        const conns = mhConns.get(c.ip) || 0;
        if (mhApi) {
          if (conns > 0) {
            badge.className = "badge badge-ok";
            badge.textContent = `онлайн · ${conns}`;
            badge.title = `Активных соединений в Mihomo: ${conns} (${c.st || "—"})`;
          } else if (reachable) {
            badge.className = "badge badge-muted";
            badge.textContent = "в сети · 0";
            badge.title = "Клиент REACHABLE по Wi-Fi/USB, но активных соединений в Mihomo нет";
          } else {
            badge.className = "badge badge-muted";
            badge.textContent = `${(c.st || "idle").toLowerCase()} · 0`;
            badge.title = "Нет активных соединений в Mihomo";
          }
        } else {
          badge.className = reachable ? "badge badge-ok" : "badge badge-muted";
          badge.textContent = reachable ? "онлайн" : (c.st || "idle").toLowerCase();
        }
        const zbBtn = document.createElement("button");
        zbBtn.type = "button";
        zbBtn.className = "btn btn-xs btn-ghost";
        zbBtn.textContent = "Анализ";
        zbBtn.title = "Открыть анализатор трафика для этого клиента";
        zbBtn.onclick = async () => {
          vib();
          if (window.NetBypassDashboard?.openAnalyzer) {
            window.NetBypassDashboard.openAnalyzer(c.ip);
          } else {
            await copyText(c.ip);
            showToast(`IP ${c.ip} скопирован — вставь в Connections`, "ok");
            await ksuExec(`${ACT} open-ui`, 15000);
          }
        };
        if (!mhApi) badge.title = "Mihomo API недоступен — число соединений не показано";
        right.appendChild(badge);
        right.appendChild(zbBtn);
        row.appendChild(left);
        row.appendChild(right);
        listEl.appendChild(row);
      }
    } finally {
      tetherInFlight = false;
    }
  }

  let tetherTimer = null;
  function stopTetherPoll() {
    if (tetherTimer) { clearInterval(tetherTimer); tetherTimer = null; }
  }
  function startTetherPoll() {
    stopTetherPoll();
    tetherTimer = setInterval(() => {
      if (document.visibilityState === "visible" && state.tab === "overview") pollTether();
    }, 3000);
  }

  pollTether();
  startTetherPoll();
  const rBtn = $("refreshBtn");
  if (rBtn) rBtn.addEventListener("click", () => pollTether());
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) stopTetherPoll();
    else if (state.tab === "overview") { pollTether(); startTetherPoll(); }
  });
  window.addEventListener("pagehide", stopTetherPoll);
})();
