/* Lightweight Mihomo RESTful + WebSocket API client (127.0.0.1:9090) */
(function initMihomoApiClient() {
  const DEFAULT_BASE = "http://127.0.0.1:9090";
  const DEFAULT_TEST_URL = "https://www.gstatic.com/generate_204";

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
    }
  };
})();
