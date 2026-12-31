/* Lightweight Mihomo RESTful + WebSocket API client (127.0.0.1:9090) */
(function initMihomoApiClient() {
  const DEFAULT_BASE = "http://127.0.0.1:9090";
  const DEFAULT_TEST_URL = "https://www.gstatic.com/generate_204";
  let _speedTestInFlight = false;

  function baseUrl() {
    return (typeof MH_API === "string" && MH_API) ? MH_API.replace(/\/+$/, "") : DEFAULT_BASE;
  }

  function makeHeaders(secret, extra) {
    const h = Object.assign({}, extra || {});
    if (secret) h.Authorization = `Bearer ${secret}`;
    return h;
  }

  async function req(path, { method = "GET", body, secret = "", timeoutMs = 4000 } = {}) {
    const ctrl = new AbortController();
    const tid = setTimeout(() => ctrl.abort(), timeoutMs);
    try {
      const opts = {
        method,
        headers: makeHeaders(secret, body !== undefined ? { "Content-Type": "application/json" } : null),
        signal: ctrl.signal
      };
      if (body !== undefined) opts.body = JSON.stringify(body);
      const res = await fetch(`${baseUrl()}${path}`, opts);
      const text = await res.text();
      let data = null;
      if (text) {
        try { data = JSON.parse(text); } catch (_) { data = text; }
      }
      return { ok: res.ok, status: res.status, data };
    } finally {
      clearTimeout(tid);
    }
  }

  window.MihomoAPI = {
    getVersion: (secret) => req("/version", { secret, timeoutMs: 2000 }),
    getProxies: (secret) => req("/proxies", { secret, timeoutMs: 3000 }),
    getProviders: (secret) => req("/providers/proxies", { secret, timeoutMs: 3000 }),
    selectProxy: (group, name, secret) =>
      req(`/proxies/${encodeURIComponent(group)}`, { method: "PUT", body: { name }, secret, timeoutMs: 3000 }),
    testProxyDelay: (name, { url = DEFAULT_TEST_URL, timeout = 5000, secret = "" } = {}) =>
      req(`/proxies/${encodeURIComponent(name)}/delay?url=${encodeURIComponent(url)}&timeout=${timeout}`, { secret, timeoutMs: timeout + 1500 }),
    testProviderProxyDelay: (provider, name, { url = DEFAULT_TEST_URL, timeout = 5000, secret = "" } = {}) =>
      req(`/providers/proxies/${encodeURIComponent(provider)}/${encodeURIComponent(name)}/healthcheck?url=${encodeURIComponent(url)}&timeout=${timeout}`, { secret, timeoutMs: timeout + 1500 }),
    getConnections: (secret) => req("/connections", { secret, timeoutMs: 3000 }),
    closeConnection: (id, secret) => req(`/connections/${encodeURIComponent(id)}`, { method: "DELETE", secret, timeoutMs: 3000 }),
    closeAllConnections: (secret) => req("/connections", { method: "DELETE", secret, timeoutMs: 3000 }),
    getRules: (secret) => req("/rules", { secret, timeoutMs: 3000 }),
    patchRules: (payload, secret) => req("/rules", { method: "PATCH", body: payload, secret, timeoutMs: 3000 }),
    openConnectionsWS({ interval = 1000, secret = "", onMessage, onError, onClose } = {}) {
      const wsBase = baseUrl().replace(/^http/i, "ws");
      const q = new URLSearchParams({ interval: String(interval) });
      if (secret) q.set("token", secret);
      const ws = new WebSocket(`${wsBase}/connections?${q.toString()}`);
      ws.onmessage = (ev) => {
        if (!onMessage) return;
        try { onMessage(JSON.parse(ev.data)); } catch (_) {}
      };
      if (onError) ws.onerror = onError;
      if (onClose) ws.onclose = onClose;
      return ws;
    },
    openLogsWS({ level = "info", secret = "", onMessage, onError, onClose } = {}) {
      const wsBase = baseUrl().replace(/^http/i, "ws");
      const q = new URLSearchParams({ level: String(level) });
      if (secret) q.set("token", secret);
      const ws = new WebSocket(`${wsBase}/logs?${q.toString()}`);
      ws.onmessage = (ev) => {
        if (!onMessage) return;
        try { onMessage(JSON.parse(ev.data)); } catch (_) {}
      };
      if (onError) ws.onerror = onError;
      if (onClose) ws.onclose = onClose;
      return ws;
    },
    async speedTest({ bytes = 5000000, timeoutSec = 25, group = "" } = {}) {
      if (_speedTestInFlight) {
        return { ok: false, error: "Замер скорости уже выполняется" };
      }
      _speedTestInFlight = true;
      const reqBytes = Math.max(500000, Math.min(25000000, Number(bytes) || 5000000));
      const tSec = Math.max(5, Math.min(45, Number(timeoutSec) || 25));
      const targetGroup = String(group || "").trim();
      const esc = (s) => String(s).replace(/'/g, "'\\''");
      let activeRoute = "";
      let addedRule = false;
      const modDir = "/data/adb/modules/netbypass_ksu";
      const act = `${modDir}/action.sh`;
      const drFile = "/data/adb/netbypass_ksu/domain_rules.conf";
      try {
        try {
          const pr = await req("/proxies", { timeoutMs: 3000 });
          if (pr.ok && pr.data?.proxies) {
            const lookup = targetGroup || "🌍 Мир";
            activeRoute = pr.data.proxies[lookup]?.now || "";
          }
        } catch (_) {}
        if (targetGroup && activeRoute === "REJECT") {
          return { ok: false, group: targetGroup, activeRoute, error: "Группа настроена на REJECT" };
        }

        if (targetGroup) {
          const chk = await ksuExec(`grep -qE '^[^#]*\\|proof\\.ovh\\.net\\|' '${drFile}' 2>/dev/null && echo YES || echo NO`, 5000);
          if (!String(chk.stdout || "").includes("YES")) {
            const add = await ksuExec(`/system/bin/sh '${act}' domain-rules-add-batch proof.ovh.net '${esc(targetGroup)}'`, 20000);
            if (add.errno !== 0 && !String(add.stdout || "").includes("[OK]")) {
              return { ok: false, activeRoute, error: `Не удалось направить тест через «${targetGroup}»` };
            }
            addedRule = true;
            await new Promise((r) => setTimeout(r, 500));
          }
        }

        const allCandidates = [
          {
            source: "proof.ovh.net",
            cmd: (cb) => `"$cb" -sSL -A "curl/8.12.1" -H "Range: bytes=0-${reqBytes - 1}" -o /dev/null -w '%{http_code} %{size_download} %{time_starttransfer} %{time_total}' --connect-timeout 6 --max-time ${tSec} 'https://proof.ovh.net/files/100Mb.dat'`
          },
          {
            source: "speed.cloudflare.com/__down",
            cmd: (cb) => `"$cb" -sSL -A "curl/8.12.1" -H "Referer: https://speed.cloudflare.com/" -o /dev/null -w '%{http_code} %{size_download} %{time_starttransfer} %{time_total}' --connect-timeout 6 --max-time ${tSec} 'https://speed.cloudflare.com/__down?bytes=${reqBytes}'`
          },
          {
            source: "speed.hetzner.de",
            cmd: (cb) => `"$cb" -sSL -A "curl/8.12.1" -H "Range: bytes=0-${reqBytes - 1}" -o /dev/null -w '%{http_code} %{size_download} %{time_starttransfer} %{time_total}' --connect-timeout 6 --max-time ${tSec} 'https://speed.hetzner.de/100MB.bin'`
          }
        ];
        const candidates = targetGroup ? [allCandidates[0]] : allCandidates;

        let lastErr = "Нет ответа от серверов замера";
        for (const c of candidates) {
          const sh = `cb='${modDir}/bin/curl'; [ -x "$cb" ] || cb="$(command -v curl 2>/dev/null)"; [ -n "$cb" ] || { echo "NO_CURL"; exit 1; }; ${c.cmd("$cb")}`;
          for (let attempt = 0; attempt < 2; attempt++) {
            const res = await ksuExec(sh, (tSec + 8) * 1000);
            const out = String(res.stdout || "").trim();
            if (out.includes("NO_CURL")) {
              return { ok: false, activeRoute, error: "curl не найден в модуле" };
            }
            const parts = out.split(/\s+/);
            const code = Number(parts[0]) || 0;
            const size = Number(parts[1]) || 0;
            const ttfb = Number(parts[2]) || 0;
            const total = Number(parts[3]) || 0;
            if ((code === 200 || code === 206) && size >= Math.min(Math.floor(reqBytes * 0.5), 100000) && total > 0.05) {
              return {
                ok: true,
                source: c.source,
                activeRoute,
                httpStatus: code,
                bytes: size,
                ttfbMs: Math.round(ttfb * 1000),
                durationSec: Number(total.toFixed(2)),
                mbps: Number(((size * 8) / (total * 1e6)).toFixed(1)),
                mBytesPerSec: Number((size / (total * 1e6)).toFixed(2))
              };
            }
            const errText = String(res.stderr || "").trim();
            lastErr = code ? `HTTP ${code} (${size} B)` : (errText || "Timeout");
            const isTransient = res.errno === 35 || /curl:\s*\(35\)|unexpected eof/i.test(errText);
            if (attempt === 0 && isTransient) {
              await new Promise((r) => setTimeout(r, 300));
              continue;
            }
            break;
          }
        }
        return { ok: false, activeRoute, error: lastErr };
      } finally {
        if (addedRule) {
          try { await ksuExec(`/system/bin/sh '${act}' domain-rules-del proof.ovh.net`, 20000); } catch (_) {}
        }
        _speedTestInFlight = false;
      }
    }
  };
})();
