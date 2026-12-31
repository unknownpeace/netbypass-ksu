/* Visual enhancer for Nodes tab: live provider KPIs, health summary & protocol breakdown */
(function initNodesFX() {
  const totalEl = $("nfxTotal");
  const aliveEl = $("nfxAlive");
  const deadEl = $("nfxDead");
  const bestEl = $("nfxBest");
  const protosEl = $("nfxProtos");
  const reloadBtn = $("nfxReloadBtn");
  const goGroupsBtn = $("nfxGoGroupsBtn");
  if (!totalEl || !protosEl) return;

  async function loadStats() {
    if (!window.MihomoAPI?.getProviders) return;
    const res = await window.MihomoAPI.getProviders().catch(() => ({ ok: false }));
    if (!res.ok || !res.data?.providers) {
      totalEl.textContent = "—";
      aliveEl.textContent = "—";
      deadEl.textContent = "—";
      bestEl.textContent = "—";
      protosEl.innerHTML = "";
      const errSpan = document.createElement("span");
      errSpan.className = "hint";
      errSpan.style.color = "var(--err)";
      errSpan.textContent = `Ошибка API (${res.status || "нет связи"}) — проверьте Mihomo`;
      protosEl.appendChild(errSpan);
      return;
    }

    const nodes = [];
    for (const pv of Object.values(res.data.providers)) {
      if (pv?.name === "default") continue;
      for (const px of pv?.proxies || []) {
        if (px?.name) nodes.push(px);
      }
    }

    let alive = 0;
    let dead = 0;
    let best = null;
    const protoCounts = new Map();

    for (const px of nodes) {
      const t = String(px.type || "Other").toUpperCase();
      protoCounts.set(t, (protoCounts.get(t) || 0) + 1);
      const h = px.history || [];
      if (h.length) {
        const d = Number(h[h.length - 1].delay) || 0;
        if (d > 0) {
          alive++;
          if (best === null || d < best) best = d;
        } else {
          dead++;
        }
      }
    }

    totalEl.textContent = String(nodes.length);
    aliveEl.textContent = String(alive);
    deadEl.textContent = String(dead);
    bestEl.textContent = best !== null ? `${best}ms` : "—";

    protosEl.innerHTML = "";
    if (!nodes.length) {
      const emp = document.createElement("span");
      emp.className = "hint";
      emp.textContent = "Нет нод в провайдерах";
      protosEl.appendChild(emp);
      return;
    }
    const sorted = [...protoCounts.entries()].sort((a, b) => b[1] - a[1]);
    for (const [proto, cnt] of sorted) {
      const pill = document.createElement("span");
      pill.className = "nfx-proto-pill mono";
      pill.textContent = `${proto} · ${cnt}`;
      protosEl.appendChild(pill);
    }
  }

  if (reloadBtn) reloadBtn.addEventListener("click", () => { vib(); loadStats(); });
  if (goGroupsBtn) goGroupsBtn.addEventListener("click", () => { vib(); window.NetBypassDashboard?.openGroups?.(); });

  document.querySelectorAll('#tab-network .subtab[data-subtab="nodes"]').forEach((b) => {
    b.addEventListener("click", () => loadStats());
  });
  if (document.querySelector("#sub-nodes.active")) loadStats();
})();
