/* Visual enhancer for Bridge tab: SOCKS5 hero glow + 4-layer ISP Whitelist Detector */
(function initBridgeFX() {
  const heroEl = $("bfxHeroCard");
  const pillEl = $("bfxStatePill");
  const lpCard = $("lpCard");

  function sync() {
    const on = lpCard?.getAttribute("aria-checked") === "true";
    if (heroEl) heroEl.classList.toggle("bfx-on", on);
    if (pillEl) {
      pillEl.textContent = on ? "SOCKS5 · Активен" : "Выключен";
      pillEl.className = `badge mono ${on ? "badge-ok" : "badge-muted"}`;
    }
  }

  if (lpCard) {
    new MutationObserver(sync).observe(lpCard, { attributes: true, attributeFilter: ["aria-checked"] });
  }
  sync();

  // ---- 4-Layer ISP Whitelist Probe (runs isolated ISP_RAW outside tunnel) ----
  const probeCard = $("bfxProbeCard");
  const probeBtn = $("bfxProbeBtn");
  const probeGrid = $("bfxProbeGrid");
  const verdictEl = $("bfxProbeVerdict");

  function setTile(tileId, valId, text, cls) {
    const t = $(tileId);
    const v = $(valId);
    if (t) t.className = `bfx-ptile ${cls || ""}`;
    if (v) v.textContent = text;
  }

  function parseField(line, key) {
    const m = line.match(new RegExp(`${key}=([^|\\s]+)`));
    return m ? m[1] : "";
  }

  async function runProbe() {
    if (!probeBtn) return;
    vib();
    probeBtn.disabled = true;
    const origHtml = probeBtn.innerHTML;
    probeBtn.textContent = "...";
    try {
      const res = await ksuExec(`${ACT} net-probe`, 20000);
      const out = String(res.stdout || "");
      const probeLine = out.split(/\r?\n/).find((l) => l.startsWith("NET_PROBE:")) || "";
      const dnsLine = out.split(/\r?\n/).find((l) => l.startsWith("NET_DNS:")) || "";
      if (!probeLine) {
        showToast("Не удалось выполнить пробу сети", "err");
        return;
      }

      const verdict = (probeLine.match(/^NET_PROBE:\s*([A-Z0-9_]+)/) || [])[1] || "PARTIAL";
      const parts = probeLine.split("|").map((s) => s.trim());
      const desc = parts[parts.length - 1] || verdict;
      const ru = parseField(probeLine, "RU") || "000";
      const l3 = parseField(probeLine, "L3") || "000";
      const cf = parseField(probeLine, "CF") || "000";
      const doh = parseField(dnsLine, "DOH") || "000";
      const mode = parseField(probeLine, "MODE") || "CURRENT";

      const isHttpOk = (c) => /^(200|204|301|302)$/.test(c);
      setTile("bfxTileRu", "bfxValRu", ru, isHttpOk(ru) ? "ok" : "err");
      setTile("bfxTileL3", "bfxValL3", l3, isHttpOk(l3) ? "ok" : "err");
      setTile("bfxTileCf", "bfxValCf", cf, verdict === "OK" ? "ok" : (verdict === "TSPU_16KB" ? "warn" : "err"));
      setTile("bfxTileDoh", "bfxValDoh", doh, isHttpOk(doh) ? "ok" : "err");

      if (probeGrid) probeGrid.hidden = false;
      if (probeCard) {
        probeCard.className = `card bfx-probe-card state-${verdict.toLowerCase()}`;
      }
      if (verdictEl) {
        verdictEl.hidden = false;
        const labels = {
          OK: "Чистая сеть",
          WHITELIST: "БЕЛЫЕ СПИСКИ",
          TSPU_RST: "ТСПУ · RST/TLS",
          TSPU_16KB: "ТСПУ · 16 КБ",
          OFFLINE: "НЕТ СЕТИ",
          PARTIAL: "Частично"
        };
        verdictEl.textContent = `[${labels[verdict] || verdict} · ${mode}] ${desc}`;
      }
    } catch (_) {
      showToast("Ошибка проверки белых списков", "err");
    } finally {
      probeBtn.disabled = false;
      probeBtn.innerHTML = origHtml;
    }
  }

  if (probeBtn) probeBtn.addEventListener("click", runProbe);
})();
