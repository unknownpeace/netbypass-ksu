/* Zapret2 DPI presets, favorites, custom presets & strategy benchmark UI */
const DPI_STATUS_SVGS = {
  ok: `<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 2.5L4.5 6v5.8c0 5 3.2 9 7.5 10.2 4.3-1.2 7.5-5.2 7.5-10.2V6L12 2.5z"/><polyline points="8.7 12.2 11 14.5 15.5 9.8"/></svg>`,
  tspu: `<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="2.5"/><line x1="9" y1="4" x2="9" y2="20"/><line x1="15" y1="4" x2="15" y2="20"/><line x1="4" y1="20" x2="20" y2="4"/></svg>`,
  drop: `<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 15l-2 2a3.5 3.5 0 0 1-5-5l2-2"/><path d="M15 9l2-2a3.5 3.5 0 0 1 5 5l-2 2"/><line x1="4" y1="4" x2="20" y2="20"/></svg>`,
  dns: `<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3.6 9h16.8M3.6 15h10"/><line x1="17" y1="14" x2="17" y2="17.5"/><circle cx="17" cy="20" r="0.8" fill="currentColor" stroke="none"/></svg>`
};

function dpiIconFor(kind, label) {
  if (kind === "ok") return DPI_STATUS_SVGS.ok;
  const u = String(label || "").toUpperCase();
  if (u.includes("TMO") || u.includes("CON")) return DPI_STATUS_SVGS.drop;
  if (u.includes("DNS") || u.includes("HTTP") || u.includes("SZ")) return DPI_STATUS_SVGS.dns;
  return DPI_STATUS_SVGS.tspu;
}

function mkDpiIcoSpan(svg) {
  const s = document.createElement("span");
  s.className = "dfx-stat-ico";
  s.innerHTML = svg;
  return s;
}

const openTestedPresets = new Set();

function parseAllTested(logText) {
  if (!logText) return [];
  const byName = new Map();
  let lastIdx = 0;
  let totalCount = 0;
  for (const line of logText.split("\n")) {
    const m = line.match(/^\[(\d+)\/(\d+)\]\s+\[(\d+)\/(\d+)\s*\|\s*(\d+)ms\]\s+(.+?)\s*\|\s*(.+?)\s*$/);
    if (!m) continue;
    lastIdx = parseInt(m[1], 10);
    totalCount = parseInt(m[2], 10);
    const score = parseInt(m[3], 10);
    const max = parseInt(m[4], 10);
    const ms = parseInt(m[5], 10);
    const tokens = m[6].trim().split(/\s+/).filter(Boolean);
    const name = m[7].trim();
    byName.set(name, { score, max, ms, tokens, name, idx: lastIdx, total: totalCount });
  }
  return Array.from(byName.values()).sort((a, b) => {
    if (b.score !== a.score) return b.score - a.score;
    return a.ms - b.ms;
  });
}

function parseTokenStatus(rawVal) {
  const val = String(rawVal || "").trim();
  const isOk = val === "OK" || val.startsWith("OK(");
  let code = "";
  let ms = "";
  const mm = val.match(/^(?:OK|FAIL)\(([^:)]+)(?::(\d+ms))?\)$/);
  if (mm) {
    code = mm[1];
    ms = mm[2] || "";
  }
  if (isOk) {
    const parts = ["OK"];
    if (code) parts.push(code);
    if (ms) parts.push(ms);
    return { ok: true, kind: "ok", label: parts.join(" · ") };
  }
  let kind = "fail";
  if (code.startsWith("HTTP") || code.startsWith("DNS") || code.startsWith("SZ")) kind = "warn";
  const parts = [code || "FAIL"];
  if (ms) parts.push(ms);
  return { ok: false, kind, label: parts.join(" · ") };
}

function countTokenKinds(tokens) {
  let ok = 0;
  let warn = 0;
  let fail = 0;
  const parsed = [];
  (tokens || []).forEach((tok) => {
    const eq = tok.lastIndexOf("=");
    if (eq === -1) return;
    const dom = tok.slice(0, eq);
    const st = parseTokenStatus(tok.slice(eq + 1));
    if (st.kind === "ok") ok++;
    else if (st.kind === "warn") warn++;
    else fail++;
    parsed.push({ dom, st });
  });
  return { ok, warn, fail, total: ok + warn + fail, parsed };
}

function updateTestProgress(logText, items, isRunning) {
  const wrap = $("testProgressWrap");
  const bar = $("testProgressBar");
  const txt = $("testProgressText");
  const etaEl = $("testProgressEta");
  const duel = $("testDuelRow");
  if (!wrap || !bar || !txt || !etaEl) return;

  const hdr = (logText || "").match(/\(\w+:\s*(\d+)\s*presets/);
  const totalFromHdr = hdr ? parseInt(hdr[1], 10) : 0;
  const done = items.length;
  const total = totalFromHdr || (items[0]?.total || 0);

  if (!isRunning && done === 0) {
    wrap.hidden = true;
    return;
  }

  const pct = total > 0 ? Math.min(100, Math.round((done / total) * 100)) : 0;
  bar.setAttribute("aria-valuemax", String(total > 0 ? total : 100));
  bar.setAttribute("aria-valuenow", String(total > 0 ? done : (isRunning ? 0 : 100)));

  let totOk = 0;
  let totWarn = 0;
  let totFail = 0;
  items.forEach((it) => {
    if (!it.tokens?.length) return;
    const c = countTokenKinds(it.tokens);
    totOk += c.ok;
    totWarn += c.warn;
    totFail += c.fail;
  });
  const totChecks = totOk + totWarn + totFail;

  bar.textContent = "";
  const frag = document.createDocumentFragment();
  const denom = Math.max(total, done, 1);
  const addSeg = (cls, val) => {
    if (val <= 0) return;
    const seg = document.createElement("div");
    seg.className = "seg " + cls;
    seg.style.flex = `${val} 1 0`;
    seg.setAttribute("aria-hidden", "true");
    frag.appendChild(seg);
  };
  if (totChecks > 0) {
    const filled = Math.max(done, 1);
    const scale = filled / totChecks;
    addSeg("ok", totOk * scale);
    addSeg("warn", totWarn * scale);
    addSeg("fail", totFail * scale);
    addSeg("pend", denom - done);
    bar.setAttribute("aria-valuetext", `${done} из ${total || done}: Прошёл ${totOk}, ТСПУ ${totFail}, Сбой ${totWarn}`);
  } else {
    addSeg("ok", done);
    addSeg("pend", denom - done);
    bar.setAttribute("aria-valuetext", `${done} из ${total || done}`);
  }
  bar.appendChild(frag);

  if (isRunning && total > 0 && done < total) {
    txt.textContent = `Проверено: ${done} / ${total} (${pct}%)`;
    const avgMs = done > 0 ? items.reduce((acc, it) => acc + (it.ms || 0), 0) / done : 0;
    const remSec = avgMs > 0 ? Math.max(1, Math.round(((total - done) * avgMs) / 1000)) : 0;
    if (remSec > 0) {
      const m = Math.floor(remSec / 60);
      const s = remSec % 60;
      etaEl.textContent = m > 0 ? `~${m}м ${s}с` : `~${s}с`;
    } else {
      etaEl.textContent = "";
    }
  } else if (done > 0) {
    txt.textContent = `Готово: ${done}${total > 0 ? ` / ${total}` : ""} (100%)`;
    etaEl.textContent = items[0] ? `Лидер: ${items[0].score}/${items[0].max}` : "";
  } else {
    txt.textContent = "Запуск проверки...";
    etaEl.textContent = "";
  }

  if (duel) {
    duel.textContent = "";
    if (totChecks > 0) {
      const mkChip = (cls, text, svg) => {
        const sp = document.createElement("span");
        sp.className = "duel-chip " + cls;
        if (svg) {
          const ico = document.createElement("span");
          ico.className = "dpi-st-ico";
          ico.style.cssText = "display:inline-flex;align-items:center;";
          ico.innerHTML = svg;
          sp.appendChild(ico);
        }
        const tx = document.createElement("span");
        tx.textContent = text;
        sp.appendChild(tx);
        return sp;
      };
      duel.appendChild(mkChip("ok", `Прошёл ${totOk}`, DPI_STATUS_SVGS.ok));
      duel.appendChild(mkChip("fail", `ТСПУ ${totFail}`, DPI_STATUS_SVGS.tspu));
      if (totWarn > 0) duel.appendChild(mkChip("warn", `Сбой ${totWarn}`, DPI_STATUS_SVGS.dns));
      duel.hidden = false;
    } else {
      duel.hidden = true;
    }
  }
  wrap.hidden = false;
}

async function copyPresetBody(name) {
  const res = await ksuExec(`${ACT} preset-read '${escSh(name)}'`, 8000);
  const txt = (res.errno === 0 && res.stdout) ? res.stdout.trim() : name;
  const ok = await copyText(txt);
  showToast(ok ? `Стратегия ${name} скопирована.` : "Не удалось скопировать.", ok ? "ok" : "err");
}

function buildTestedCard(it, rank, activePreset) {
  const disp = displayPresetName(it.name);
  const label = `#${rank}: ${disp} (${it.score}/${it.max} • ${(it.ms / 1000).toFixed(1)}s)`;
  const card = document.createElement("div");
  card.className = "top3-card";

  const row = document.createElement("div");
  row.className = "top3-row";

  const titleEl = document.createElement("div");
  titleEl.className = "top3-title";
  titleEl.textContent = label;
  titleEl.title = label;

  const applyBtn = document.createElement("button");
  applyBtn.type = "button";
  const isActive = it.name === activePreset;
  applyBtn.className = "btn btn-xs " + (isActive ? "btn-ok" : "btn-primary");
  applyBtn.setAttribute("data-mutating", "1");
  applyBtn.textContent = isActive ? "Активен" : "Применить";
  applyBtn.disabled = state.busy || isActive;
  applyBtn.onclick = () => runAct(`preset '${escSh(it.name)}'`, 45000, applyBtn, "restarting");

  const favs = getFavPresets();
  const favBtn = document.createElement("button");
  favBtn.type = "button";
  favBtn.className = "btn btn-xs btn-ghost fav-btn" + (favs.has(it.name) ? " is-fav" : "");
  favBtn.textContent = favs.has(it.name) ? "★" : "☆";
  favBtn.title = favs.has(it.name) ? "Убрать из избранного" : "В избранное";
  favBtn.onclick = () => toggleFavPreset(it.name);

  const renBtn = document.createElement("button");
  renBtn.type = "button";
  renBtn.className = "btn btn-xs btn-ghost";
  renBtn.textContent = "✎";
  renBtn.title = "Переименовать (алиас)";
  renBtn.onclick = () => promptPresetAlias(it.name);

  const copyBtn = document.createElement("button");
  copyBtn.type = "button";
  copyBtn.className = "btn btn-xs btn-ghost";
  copyBtn.textContent = "Копировать";
  copyBtn.onclick = () => copyPresetBody(it.name);

  const actions = document.createElement("div");
  actions.className = "top3-actions";
  actions.appendChild(applyBtn);
  actions.appendChild(favBtn);
  actions.appendChild(renBtn);
  actions.appendChild(copyBtn);

  row.appendChild(titleEl);
  card.appendChild(row);
  card.appendChild(actions);

  if (it.tokens?.length) {
    const info = countTokenKinds(it.tokens);
    const miniBar = document.createElement("div");
    miniBar.className = "seg-bar seg-bar-sm";
    miniBar.setAttribute("role", "progressbar");
    miniBar.setAttribute("aria-valuemin", "0");
    miniBar.setAttribute("aria-valuemax", String(info.total || 1));
    miniBar.setAttribute("aria-valuenow", String(info.ok));
    miniBar.setAttribute("aria-valuetext", `${info.ok} Прошёл, ${info.fail} ТСПУ, ${info.warn} Сбой`);
    if (info.ok > 0) {
      const sOk = document.createElement("div");
      sOk.className = "seg ok";
      sOk.style.flex = `${info.ok} 1 0`;
      sOk.setAttribute("aria-hidden", "true");
      miniBar.appendChild(sOk);
    }
    if (info.warn > 0) {
      const sW = document.createElement("div");
      sW.className = "seg warn";
      sW.style.flex = `${info.warn} 1 0`;
      sW.setAttribute("aria-hidden", "true");
      miniBar.appendChild(sW);
    }
    if (info.fail > 0) {
      const sF = document.createElement("div");
      sF.className = "seg fail";
      sF.style.flex = `${info.fail} 1 0`;
      sF.setAttribute("aria-hidden", "true");
      miniBar.appendChild(sF);
    }
    card.appendChild(miniBar);

    const det = document.createElement("details");
    det.className = "mt-8";
    if (openTestedPresets.has(it.name)) det.open = true;
    det.addEventListener("toggle", () => {
      if (det.open) openTestedPresets.add(it.name);
      else openTestedPresets.delete(it.name);
    });

    const failCnt = info.warn + info.fail;
    const parsed = info.parsed.slice().sort((a, b) => {
      const ord = { fail: 0, warn: 1, ok: 2 };
      return (ord[a.st.kind] ?? 3) - (ord[b.st.kind] ?? 3);
    });

    const sum = document.createElement("summary");
    sum.className = "field-lbl top3-summary";
    const mkSumChip = (cls, text, svg) => {
      const sp = document.createElement("span");
      sp.className = "duel-chip " + cls;
      sp.style.display = "inline-flex";
      sp.style.alignItems = "center";
      sp.style.gap = "4px";
      if (svg) sp.appendChild(mkDpiIcoSpan(svg));
      sp.appendChild(document.createTextNode(text));
      return sp;
    };
    const sumPrefix = document.createElement("span");
    sumPrefix.textContent = "Детали:";
    sum.appendChild(sumPrefix);
    sum.appendChild(mkSumChip("ok", `Прошёл ${info.ok}`, DPI_STATUS_SVGS.ok));
    if (info.fail > 0 || failCnt > 0) sum.appendChild(mkSumChip("fail", `ТСПУ ${info.fail}`, DPI_STATUS_SVGS.tspu));
    if (info.warn > 0) sum.appendChild(mkSumChip("warn", `Сбой ${info.warn}`, DPI_STATUS_SVGS.dns));
    det.appendChild(sum);

    const tags = document.createElement("div");
    tags.className = "top3-tags";
    parsed.forEach(({ dom, st }) => {
      const span = document.createElement("span");
      span.className = "top3-tag " + st.kind;
      span.style.display = "inline-flex";
      span.style.alignItems = "center";
      span.style.gap = "4px";
      span.appendChild(mkDpiIcoSpan(dpiIconFor(st.kind, st.label)));
      span.appendChild(document.createTextNode(`${dom}: ${st.label}`));
      tags.appendChild(span);
    });
    det.appendChild(tags);
    card.appendChild(det);
  }
  return card;
}

let lastTop3ItemsSig = "";

function renderTop3(logText, activePreset = "") {
  const wrap = $("top3Wrap");
  const list = $("top3List");
  const allWrap = $("allTestedWrap");
  const allList = $("allTestedList");
  if (!wrap || !list) return;
  const hash = `${activePreset}|${state.busy ? 1 : 0}|${state.testing ? 1 : 0}|${logText}`;
  if (hash === lastTop3Hash) return;
  lastTop3Hash = hash;
  lastTestLogText = logText || "";

  const items = parseAllTested(logText);
  updateTestProgress(logText, items, state.testing);

  const favs = getFavPresets();
  const itemsSig = JSON.stringify([
    activePreset,
    state.busy ? 1 : 0,
    state.testing ? 1 : 0,
    items.map((it) => [
      it.name,
      displayPresetName(it.name),
      favs.has(it.name) ? 1 : 0,
      it.score,
      it.max,
      it.ms,
      it.tokens || []
    ])
  ]);
  if (itemsSig === lastTop3ItemsSig) return;
  lastTop3ItemsSig = itemsSig;

  const prevScroll = allList ? allList.scrollTop : 0;
  list.textContent = "";
  if (allList) allList.textContent = "";
  if (!items.length) {
    lastTop3Text = "";
    wrap.hidden = true;
    if (allWrap) allWrap.hidden = true;
    return;
  }

  const top3 = items.slice(0, 3);
  const rest = items.slice(3);
  $("top3Title").textContent = `Топ-${top3.length} из ${items.length} проверенных`;
  const copyLines = [`=== Top ${top3.length} ===`];
  const topFrag = document.createDocumentFragment();
  top3.forEach((it, idx) => {
    copyLines.push(`#${idx + 1}: ${it.name} (${it.score}/${it.max} • ${(it.ms / 1000).toFixed(1)}s)`);
    topFrag.appendChild(buildTestedCard(it, idx + 1, activePreset));
  });
  list.appendChild(topFrag);

  if (allWrap && allList) {
    if (rest.length) {
      $("allTestedTitle").textContent = `Остальные проверенные (${rest.length})`;
      const restFrag = document.createDocumentFragment();
      rest.forEach((it, idx) => {
        restFrag.appendChild(buildTestedCard(it, idx + 4, activePreset));
      });
      allList.appendChild(restFrag);
      allWrap.hidden = false;
      allList.scrollTop = prevScroll;
    } else {
      allWrap.hidden = true;
    }
  }

  lastTop3Text = copyLines.join("\n");
  wrap.hidden = false;
}


function renderFavPresets(allPresets, activePreset = "") {
  const wrap = $("favPresetsWrap");
  if (!wrap) return;
  const favs = Array.from(getFavPresets());
  wrap.textContent = "";
  if (!favs.length) {
    wrap.hidden = true;
    return;
  }
  const available = new Set(Array.isArray(allPresets) ? allPresets : []);
  const hdr = document.createElement("div");
  hdr.className = "field-lbl";
  hdr.textContent = `★ Избранные стратегии (${favs.length})`;
  wrap.appendChild(hdr);

  favs.forEach((name) => {
    const exists = !available.size || available.has(name);
    const disp = displayPresetName(name);
    const isActive = exists && name === activePreset;

    const item = document.createElement("div");
    item.className = "cp-item";

    const meta = document.createElement("div");
    meta.className = "fav-item-meta";
    const nm = document.createElement("span");
    nm.className = "cp-name";
    nm.textContent = disp;
    meta.appendChild(nm);

    if (!exists) {
      const sub = document.createElement("span");
      sub.className = "fav-item-sub";
      sub.textContent = "нет файла";
      meta.appendChild(sub);
    } else if (disp !== name) {
      const sub = document.createElement("span");
      sub.className = "fav-item-sub";
      sub.textContent = name;
      meta.appendChild(sub);
    }

    const btns = document.createElement("div");
    btns.className = "row-gap";

    if (exists) {
      const applyBtn = document.createElement("button");
      applyBtn.type = "button";
      applyBtn.className = "btn btn-xs " + (isActive ? "btn-ok" : "btn-primary");
      applyBtn.setAttribute("data-mutating", "1");
      applyBtn.textContent = isActive ? "Активен" : "Применить";
      applyBtn.disabled = state.busy || isActive;
      applyBtn.onclick = () => runAct(`preset '${escSh(name)}'`, 45000, applyBtn, "restarting");
      btns.appendChild(applyBtn);

      const ren = document.createElement("button");
      ren.type = "button";
      ren.className = "btn btn-xs btn-ghost";
      ren.textContent = "✎";
      ren.title = "Переименовать (алиас)";
      ren.onclick = () => promptPresetAlias(name);
      btns.appendChild(ren);
    }

    const unfav = document.createElement("button");
    unfav.type = "button";
    unfav.className = "btn btn-xs btn-ghost fav-btn is-fav";
    unfav.textContent = "★";
    unfav.title = "Убрать из избранного";
    unfav.onclick = () => toggleFavPreset(name);
    btns.appendChild(unfav);

    item.appendChild(meta);
    item.appendChild(btns);
    wrap.appendChild(item);
  });
  wrap.hidden = false;
}

function renderCustomPresets(customPresets) {
  const wrap = $("customPresetsWrap");
  if (!wrap) return;
  wrap.textContent = "";
  if (!customPresets || !customPresets.length) {
    wrap.hidden = true;
    return;
  }
  const favs = getFavPresets();
  const hdr = document.createElement("div");
  hdr.className = "field-lbl";
  hdr.textContent = `Свои стратегии (${customPresets.length})`;
  wrap.appendChild(hdr);
  customPresets.forEach((name) => {
    const item = document.createElement("div");
    item.className = "cp-item";
    const nm = document.createElement("span");
    nm.className = "cp-item-name";
    const lbl = displayPresetName(name);
    nm.textContent = favs.has(name) ? `★ ${lbl}` : lbl;
    nm.title = name;
    const btns = document.createElement("div");
    btns.className = "row-gap";

    const fav = document.createElement("button");
    fav.type = "button";
    fav.className = "btn btn-xs btn-ghost fav-btn" + (favs.has(name) ? " is-fav" : "");
    fav.textContent = favs.has(name) ? "★" : "☆";
    fav.title = favs.has(name) ? "Убрать из избранного" : "В избранное";
    fav.onclick = () => toggleFavPreset(name);

    const ren = document.createElement("button");
    ren.type = "button";
    ren.className = "btn btn-xs btn-ghost";
    ren.textContent = "✎";
    ren.title = "Переименовать (алиас)";
    ren.onclick = () => promptPresetAlias(name);

    const ed = document.createElement("button");
    ed.type = "button";
    ed.className = "btn btn-xs";
    ed.textContent = "Изм.";
    ed.onclick = async () => {
      const res = await ksuExec(`${ACT} preset-read '${escSh(name)}'`, 8000);
      openCustomPresetModal(name, res.stdout || "");
    };

    const del = document.createElement("button");
    del.type = "button";
    del.className = "btn btn-xs btn-danger";
    del.textContent = "Удал.";
    del.setAttribute("data-mutating", "1");
    del.onclick = async () => {
      const ok = await openConfirmModal({
        title: "Удалить стратегию?",
        message: `Удалить «${displayPresetName(name)}» (${name})?`,
        confirmText: "Удалить",
        cancelText: "Отмена"
      });
      if (!ok) return;
      runAct(`preset-delete '${escSh(name)}'`, 15000, del, "idle");
    };

    btns.appendChild(fav);
    btns.appendChild(ren);
    btns.appendChild(ed);
    btns.appendChild(del);
    item.appendChild(nm);
    item.appendChild(btns);
    wrap.appendChild(item);
  });
  wrap.hidden = false;
}

function openCustomPresetModal(name = "", body = "") {
  const modal = $("customPresetModal");
  if (!modal) return;
  $("cpName").value = name;
  $("cpBody").value = body;
  $("cpValStatus").textContent = "Можно вставить только --filter-... и --lua-desync=..., базовые --lua-init добавятся сами.";
  $("cpValStatus").className = "hint mt-8";
  modal.hidden = false;
}

function scheduleTestPoll() {
  if (pollTimer) clearTimeout(pollTimer);
  if (document.hidden || !state.testing) return;
  pollTimer = setTimeout(async () => {
    if (!state.testing || document.hidden) return;
    const st = await ksuExec(`${ACT} test-status`);
    if (!state.testing) return;
    if (st.errno !== 0 && !st.stdout) {
      pollErrs++;
      if (pollErrs < 4) { scheduleTestPoll(); return; }
      state.testing = false;
      pollTimer = null;
      pollErrs = 0;
      setBusy(false);
      showToast("Не удалось получить статус подбора.", "err");
      return;
    }
    pollErrs = 0;
    const lines = (st.stdout || "").split("\n");
    const runState = (lines[0] || "").trim();
    const body = lines.slice(1).join("\n");
    setOut(body || "Подбор стратегий...");

    if (runState === "RUNNING") {
      renderTop3(body, state.preset);
      const pm = body.match(/\[(\d+\/\d+)\]\s+\[/g);
      if (pm?.length) {
        const cur = pm[pm.length - 1].replace(/[\[\]\s]/g, "");
        showToast(`Подбор стратегий: ${cur}...`, "work");
      }
      scheduleTestPoll();
    } else {
      state.testing = false;
      pollTimer = null;
      setBusy(false);
      const hasErr = /\[ERR\]|\[WARN\] No tested preset/.test(body);
      showToast(hasErr ? "Подбор завершился без рабочего пресета." : "Подбор стратегий завершён.", hasErr ? "err" : "ok");
      await refresh();
    }
  }, 1500);
}

async function startBgTest(mode, btnEl, resume = false) {
  if (state.busy || state.testing) return;
  vib();
  const cats = Array.from(document.querySelectorAll(".tcat:checked")).map((c) => c.value).join(",");
  const doms = $("customDom").value.trim().split(/[\s,;]+/)
    .map((s) => s.replace(/^https?:\/\//i, "").split("/")[0].split(":")[0].replace(/[^a-zA-Z0-9.-]/g, ""))
    .filter(Boolean).join(" ");

  if (!cats && !doms) {
    showToast("Выберите категорию или введите домен.", "err");
    return;
  }

  state.testing = true;
  pollErrs = 0;
  setBusy(true, true);
  if (btnEl) btnEl.classList.add("loading");
  if (!resume) renderTop3("");

  await yieldToPaint();

  const effTo = state.net === "Wi-Fi" ? "3" : "5";
  let args = `${mode === "all" ? "--all" : "--quick"} --targets='${escSh(cats || "none")}' --timeout='${escSh(effTo)}'`;
  if (doms) args += ` --domains '${escSh(doms)}'`;
  if (resume) args += " --resume";

  const res = await ksuExec(`${ACT} test-bg ${args}`);
  if (btnEl) btnEl.classList.remove("loading");
  setOut((res.stdout + "\n" + res.stderr).trim() || "Запуск теста...");

  if (res.errno !== 0) {
    state.testing = false;
    setBusy(false);
    showToast("Не удалось запустить подбор.", "err");
    await refresh();
    return;
  }
  showToast("Тестирую стратегии обхода DPI...", "work");
  scheduleTestPoll();
}

async function stopBgTest() {
  vib();
  state.testing = false;
  if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }
  setBusy(true);
  await yieldToPaint();
  try {
    const res = await ksuExec(`${ACT} test-stop`, 50000);
    setOut(($("out").textContent || "") + "\n" + (res.stdout + "\n" + res.stderr).trim());
    showToast(res.errno === 0 ? "Подбор остановлен." : "Ошибка остановки.", res.errno === 0 ? "ok" : "err");
    await refresh();
  } finally {
    setBusy(state.testing, state.testing);
  }
}
