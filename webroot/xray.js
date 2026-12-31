/* Xray JSON outbound converter (buildless classic script, zero DOM deps) */
window.convertXrayJsonToUris = function convertXrayJsonToUris(rawText) {
  let data;
  try { data = JSON.parse(rawText); } catch (_) { return null; }
  const outbounds = Array.isArray(data?.outbounds) ? data.outbounds : (Array.isArray(data) ? data : null);
  if (!outbounds) return null;
  const encodeB64 = (str) => {
    if (typeof toBase64 === "function") return toBase64(str);
    const bytes = new TextEncoder().encode(String(str));
    let bin = "";
    for (let i = 0; i < bytes.length; i += 0x8000) {
      bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
    }
    return btoa(bin);
  };

  const uris = [];
  outbounds.forEach((ob, idx) => {
    const proto = String(ob?.protocol || "").toLowerCase();
    if (!proto || proto === "freedom" || proto === "blackhole" || proto === "dns") return;
    const tag = ob.tag || `node_${idx}`;
    const ss = ob.streamSettings || {};
    const net = String(ss.network || "tcp").toLowerCase();
    const sec = String(ss.security || "none").toLowerCase();

    const addTlsParams = (q) => {
      q.set("type", net);
      if (sec === "tls") {
        q.set("security", "tls");
        const ts = ss.tlsSettings || {};
        if (ts.serverName) q.set("sni", ts.serverName);
        if (ts.fingerprint) q.set("fp", ts.fingerprint);
        if (Array.isArray(ts.alpn) && ts.alpn.length) q.set("alpn", ts.alpn.join(","));
        if (ts.allowInsecure) q.set("allowInsecure", "1");
      } else if (sec === "reality") {
        q.set("security", "reality");
        const rs = ss.realitySettings || {};
        if (rs.serverName) q.set("sni", rs.serverName);
        if (rs.fingerprint) q.set("fp", rs.fingerprint);
        if (rs.publicKey) q.set("pbk", rs.publicKey);
        if (rs.shortId) q.set("sid", rs.shortId);
        if (rs.spiderX) q.set("spx", rs.spiderX);
      }
      if (net === "ws") {
        const ws = ss.wsSettings || {};
        if (ws.path) q.set("path", ws.path);
        const h = ws.headers?.Host || ws.headers?.host;
        if (h) q.set("host", h);
      } else if (net === "grpc") {
        const gr = ss.grpcSettings || {};
        if (gr.serviceName) q.set("serviceName", gr.serviceName);
      } else if (net === "xhttp") {
        const xh = ss.xhttpSettings || {};
        if (xh.mode) q.set("mode", xh.mode);
        if (xh.path) q.set("path", xh.path);
        if (xh.host) q.set("host", xh.host);
      }
    };

    if (proto === "vless") {
      const v = ob.settings?.vnext?.[0];
      const u = v?.users?.[0];
      if (!v?.address || !v?.port || !u?.id) return;
      const q = new URLSearchParams();
      q.set("encryption", u.encryption || "none");
      if (u.flow) q.set("flow", u.flow);
      addTlsParams(q);
      const hostFmt = v.address.includes(":") ? `[${v.address}]` : v.address;
      uris.push(`vless://${encodeURIComponent(u.id)}@${hostFmt}:${v.port}?${q.toString()}#${encodeURIComponent(tag)}`);
    } else if (proto === "trojan") {
      const srv = ob.settings?.servers?.[0];
      if (!srv?.address || !srv?.port || !srv?.password) return;
      const q = new URLSearchParams();
      addTlsParams(q);
      const hostFmt = srv.address.includes(":") ? `[${srv.address}]` : srv.address;
      uris.push(`trojan://${encodeURIComponent(srv.password)}@${hostFmt}:${srv.port}?${q.toString()}#${encodeURIComponent(tag)}`);
    } else if (proto === "shadowsocks") {
      const srv = ob.settings?.servers?.[0];
      if (!srv?.address || !srv?.port || !srv?.method || !srv?.password) return;
      const cred = encodeB64(`${srv.method}:${srv.password}`).replace(/=+$/, "");
      const hostFmt = srv.address.includes(":") ? `[${srv.address}]` : srv.address;
      uris.push(`ss://${cred}@${hostFmt}:${srv.port}#${encodeURIComponent(tag)}`);
    } else if (proto === "vmess") {
      const v = ob.settings?.vnext?.[0];
      const u = v?.users?.[0];
      if (!v?.address || !v?.port || !u?.id) return;
      const ts = ss.tlsSettings || {};
      const ws = ss.wsSettings || {};
      const obj = {
        v: "2", ps: tag, add: v.address, port: String(v.port), id: u.id,
        aid: String(u.alterId || 0), net: net, type: "none",
        host: ws.headers?.Host || ts.serverName || "", path: ws.path || "",
        tls: sec === "tls" ? "tls" : "", sni: ts.serverName || ""
      };
      uris.push("vmess://" + encodeB64(JSON.stringify(obj)));
    }
  });
  return uris;
};
