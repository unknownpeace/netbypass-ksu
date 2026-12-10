"use strict";

const ACT = "/system/bin/sh /data/adb/modules/netbypass_ksu/action.sh";
const MH_API = "http://127.0.0.1:9090";

const state = {
  busy: false,
  testing: false,
  phase: "idle", // idle | starting | stopping | restarting | error
  curMode: "none",
  curWd: 1,
  curAutoNet: 1,
  bootMode: "none",
  netType: "—",
  activePreset: "—",
  wifiPreset: "",
  mobPreset: "",
  dnsPort: "10553",
  mhRssKb: 0,
  z2RssKb: 0,
  mhPid: "-",
  z2Pid: "-",
  subUrl: "",
  localProxyEnabled: 0,
  localProxyAddr: "127.0.0.1:1080",
  localProxyPkg: "",
  localProxyUser: "",
  localProxyPass: "",
  nodesCnt: 0,
  modVer: "...",
  testLog: "",
  logsText: "",
  diagText: "",
  lastCheckTime: null,
  errCount: 0,
  activeTab: "overview",
  timeline: [],
  snapshots: [],
  aiHistory: [],
  nodesLoaded: false
};

let cbSeq = 0;
let pollTimer = null;
let updTimer = null;
let pollErrs = 0;
let lastOutText = "";
let lastTop3Hash = "";
let lastTop3Text = "";
let lastMsgKey = "";

const $ = (id) => document.getElementById(id);
const haptic = () => { try { navigator.vibrate?.(8); } catch (_) {} };
const escSh = (s) => String(s).replace(/'/g, "'\\''");

function toBase64(str) {
  const bytes = new TextEncoder().encode(str);
  let bin = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(bin);
}

function nowTime() {
  return new Date().toLocaleTimeString("ru-RU", { hour12: false });
}

function addEvent(text, level = "info") {
  state.timeline.unshift({ ts: nowTime(), text, level });
  if (state.timeline.length > 50) state.timeline.length = 50;
  if (level === "err") state.errCount++;
  $("hlErrs").textContent = String(state.errCount);
  renderTimeline();
}

function renderTimeline() {
  const box = $("timelineList");
  if (!box) return;
  box.textContent = "";
  if (!state.timeline.length) {
    const empty = document.createElement("div");
    empty.className = "empty-state";
    empty.textContent = "События появятся после операций или обновления состояния.";
    box.appendChild(empty);
    return;
  }
  const frag = document.createDocumentFragment();
  state.timeline.forEach((ev) => {
    const item = document.createElement("div");
    item.className = `tl-item ${ev.level}`;
    const dot = document.createElement("span");
    dot.className = "tl-dot";
    const body = document.createElement("div");
    const tm = document.createElement("div");
    tm.className = "tl-time";
    tm.textContent = ev.ts;
    const msg = document.createElement("div");
    msg.textContent = ev.text;
    body.appendChild(tm);
    body.appendChild(msg);
    item.appendChild(dot);
    item.appendChild(body);
    frag.appendChild(item);
  });
  box.appendChild(frag);
}

function setOut(text) {
  const t = String(text || "");
  if (t === lastOutText) return;
  lastOutText = t;
  const out = $("out");
  if (!out) return;
  const atBottom = (out.scrollHeight - out.clientHeight - out.scrollTop) < 32;
  out.textContent = t;
  if (atBottom) out.scrollTop = out.scrollHeight;
}

function showMsg(text, type = "") {
  const key = `${type}|${text}`;
  if (key === lastMsgKey) return;
  lastMsgKey = key;
  const el = $("msg");
  if (!el) return;
  if (!text) {
    el.className = "banner";
    el.textContent = "";
    return;
  }
  el.textContent = text;
  el.className = "banner show" + (type ? ` ${type}` : "");
}

function setBusy(isBusy, allowStopTest = false) {
  state.busy = isBusy;
  document.querySelectorAll('[data-mutating="1"]').forEach((b) => {
    b.disabled = isBusy;
  });
  const stopTestBtn = $("stopTestBtn");
  if (stopTestBtn) stopTestBtn.disabled = !(state.testing || allowStopTest);
  [$("wdCard"), $("autoNetCard")].forEach((el) => {
    if (el) el.setAttribute("aria-disabled", isBusy ? "true" : "false");
  });
  if (!isBusy) updateMihomoButtons();
}

function updateMihomoButtons() {
  const mhOn = state.curMode === "running";
  if ($("openUiBtn")) $("openUiBtn").disabled = state.busy || !mhOn;
  if ($("reloadSubBtn")) $("reloadSubBtn").disabled = state.busy || !mhOn;
}

function renderEngineBadge() {
  const badge = $("stateBadge");
  const txt = $("stateText");
  if (!badge || !txt) return;
  let cls = "state-unknown";
  let label = "Неизвестно";

  if (state.phase === "starting") { cls = "state-starting"; label = "Запуск"; }
  else if (state.phase === "stopping") { cls = "state-stopping"; label = "Остановка"; }
  else if (state.phase === "restarting") { cls = "state-restarting"; label = "Перезапуск"; }
  else if (state.phase === "error") { cls = "state-error"; label = "Ошибка"; }
  else if (state.curMode === "running") {
    const hasWarn = !state.curWd || (!state.subUrl && state.nodesCnt === 0);
    if (hasWarn) { cls = "state-warning"; label = "Внимание"; }
    else { cls = "state-online"; label = "Активен"; }
  } else if (state.curMode === "none") {
    cls = "state-offline";
    label = "Остановлен";
  }

  badge.className = `state-pill ${cls}`;
  txt.textContent = label;
}

function ksuExec(cmd, timeoutMs = 30000) {
  return new Promise((resolve) => {
    if (typeof ksu !== "object" || ksu === null || typeof ksu.exec !== "function") {
      resolve({ errno: 1, stdout: "", stderr: "API WebUI (KernelSU / APatch / MMRL) недоступно." });
      return;
    }
    const cb = "cb_" + (++cbSeq);
    let done = false;
    const timer = setTimeout(() => {
      if (done) return;
      done = true;
      delete window[cb];
      resolve({ errno: 124, stdout: "", stderr: `[ERR] Таймаут (${Math.round(timeoutMs / 1000)}с)` });
    }, timeoutMs);
    window[cb] = (errno, stdout, stderr) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      delete window[cb];
      resolve({ errno: Number(errno ?? 1), stdout: stdout || "", stderr: stderr || "" });
    };
    try { ksu.exec(cmd, "{}", cb); }
    catch (e) {
      if (done) return;
      done = true;
      clearTimeout(timer);
      delete window[cb];
      resolve({ errno: 1, stdout: "", stderr: String(e && e.message ? e.message : e) });
    }
  });
}

function fillSelect(id, list, selected) {
  const sel = $(id);
  if (!sel) return;
  const hash = list.join("\n");
  if (sel.dataset.hash !== hash) {
    sel.textContent = "";
    const frag = document.createDocumentFragment();
    list.forEach((name) => {
      const opt = document.createElement("option");
      opt.value = name;
      opt.textContent = name;
      frag.appendChild(opt);
    });
    sel.appendChild(frag);
    sel.dataset.hash = hash;
  }
  if (selected && sel.value !== selected) sel.value = selected;
}

function takeSnapshot(label) {
  state.snapshots.unshift({
    ts: nowTime(),
    label,
    mode: state.curMode,
    preset: state.activePreset,
    ramMb: state.mhRssKb + state.z2RssKb > 0 ? ((state.mhRssKb + state.z2RssKb) / 1024).toFixed(1) : "0"
  });
  if (state.snapshots.length > 10) state.snapshots.length = 10;
  renderAiCompare();
}

async function refresh() {
  const st = await ksuExec(`${ACT} ui-state`);
  if (st.errno !== 0 && !st.stdout) {
    state.phase = "error";
    renderEngineBadge();
    $("stMain").textContent = "Ошибка";
    addEvent(`Ошибка чтения ui-state: ${st.stderr || "errno=" + st.errno}`, "err");
    return;
  }

  const raw = st.stdout || "";
  const preSplit = raw.split("\n===PRESETS===\n");
  const headLines = (preSplit[0] || "").split("\n");
  const kv = {};
  headLines.forEach((l) => {
    const idx = l.indexOf("=");
    if (idx > 0) kv[l.slice(0, idx)] = l.slice(idx + 1).trim();
  });

  const afterPre = preSplit[1] || "";
  let prePart = "", testLog = "";
  if (afterPre.startsWith("===TESTLOG===\n")) {
    testLog = afterPre.slice("===TESTLOG===\n".length).trim();
  } else {
    const restSplit = afterPre.split("\n===TESTLOG===\n");
    prePart = restSplit[0] || "";
    testLog = (restSplit[1] || "").trim();
  }
  const items = prePart.split("\n").map((s) => s.trim()).filter(Boolean).sort();

  const txt = kv.STATUS || "";
  const netM = txt.match(/Net:\s*([^|]+)/);
  const preM = txt.match(/Preset:\s*([^|]+)/);
  const verM = txt.match(/Ver:\s*(\S+)/);
  const bootM = txt.match(/Boot:\s*(\S+)/);
  const pidM = txt.match(/MH=(\S+)\s+Z2=(\S+)/);

  state.netType = netM ? netM[1].trim() : "—";
  state.activePreset = preM ? preM[1].trim() : "—";
  state.bootMode = bootM ? bootM[1].trim() : "none";
  state.mhPid = pidM ? pidM[1] : "-";
  state.z2Pid = pidM ? pidM[2] : "-";
  state.curMode = txt.startsWith("RUNNING") ? "running" : "none";
  if (state.phase === "error") state.phase = "idle";

  if (verM) {
    state.modVer = verM[1];
    $("modVer").textContent = verM[1];
    document.title = `NetBypass ${verM[1]}`;
  }

  const netBadge = $("netBadge");
  if (netBadge) {
    if (state.netType === "Wi-Fi") { netBadge.textContent = "Wi-Fi"; netBadge.className = "net-pill wifi"; }
    else if (state.netType === "Mobile") { netBadge.textContent = "LTE"; netBadge.className = "net-pill lte"; }
    else { netBadge.textContent = state.netType || "Ручной"; netBadge.className = "net-pill"; }
  }

  state.mhRssKb = parseInt(kv.MH_RSS_KB || "0", 10);
  state.z2RssKb = parseInt(kv.Z2_RSS_KB || "0", 10);
  state.dnsPort = kv.DNS_PORT || "10553";
  state.subUrl = kv.SUB || "";
  state.localProxyEnabled = parseInt(kv.LOCAL_PROXY_ENABLED || "0", 10) ? 1 : 0;
  state.localProxyAddr = kv.LOCAL_PROXY_ADDR || "127.0.0.1:1080";
  state.localProxyPkg = kv.LOCAL_PROXY_PKG || "";
  state.localProxyUser = kv.LOCAL_PROXY_USER || "";
  state.localProxyPass = kv.LOCAL_PROXY_PASS || "";
  state.nodesCnt = parseInt(kv.NODES_CNT || "0", 10);
  state.curWd = kv.WATCHDOG !== undefined ? parseInt(kv.WATCHDOG, 10) : 1;
  state.curAutoNet = kv.AUTO_NET !== undefined ? parseInt(kv.AUTO_NET, 10) : 1;
  state.wifiPreset = kv.WIFI_PRESET || "";
  state.mobPreset = kv.MOBILE_PRESET || "";
  state.testLog = testLog;
  state.lastCheckTime = nowTime();

  renderEngineBadge();
  const isRun = state.curMode === "running";
  $("stMain").textContent = isRun ? "Запущен" : "Остановлен";
  $("stMh").textContent = isRun && state.mhPid !== "-" ? `PID ${state.mhPid}` : (isRun ? "Активен" : "Выкл");
  $("stZ2").textContent = isRun && state.z2Pid !== "-" ? `PID ${state.z2Pid}` : (isRun ? "Активен" : "Выкл");
  $("stTun").textContent = isRun ? "MetaTun UP" : "Выкл";
  $("stWd").textContent = state.curWd ? "Вкл" : "Выкл";
  $("stBoot").textContent = state.bootMode === "none" ? "Выкл" : "Авто";

  $("ovNet").textContent = state.netType;
  $("ovProfile").textContent = state.curAutoNet ? `Авто (${state.netType})` : "Ручной";
  $("ovPreset").textContent = state.activePreset;
  $("ovDns").textContent = `${state.dnsPort} (Fake-IP)`;
  $("ovLastCheck").textContent = state.lastCheckTime;
  $("hlCheck").textContent = state.lastCheckTime;

  const totalKb = state.mhRssKb + state.z2RssKb;
  $("hlRam").textContent = totalKb > 0 ? `${(totalKb / 1024).toFixed(1)} MB` : "Недоступно";
  $("monMhRam").textContent = state.mhRssKb > 0 ? `${(state.mhRssKb / 1024).toFixed(1)} MB` : "Недоступно";
  $("monZ2Ram").textContent = state.z2RssKb > 0 ? `${(state.z2RssKb / 1024).toFixed(1)} MB` : "Недоступно";

  $("wdCard").setAttribute("aria-checked", state.curWd ? "true" : "false");
  $("wdLbl").textContent = state.curWd ? "Включён" : "Выключен";
  $("autoNetCard").setAttribute("aria-checked", state.curAutoNet ? "true" : "false");
  $("autoNetLbl").textContent = state.curAutoNet ? "Авто (Wi-Fi/LTE)" : "Ручной";

  $("boot_none").classList.toggle("active", state.bootMode === "none");
  $("boot_auto").classList.toggle("active", state.bootMode !== "none");

  const nBadge = $("nodesCntBadge");
  if (nBadge) nBadge.textContent = state.nodesCnt ? `(${state.nodesCnt})` : "";
  const subInput = $("subUrl");
  if (subInput && document.activeElement !== subInput && !subInput.dataset.dirty) {
    subInput.value = state.subUrl;
  }
  const lpCard = $("lpCard");
  if (lpCard && !lpCard.dataset.dirty) {
    lpCard.setAttribute("aria-checked", state.localProxyEnabled ? "true" : "false");
    $("lpLbl").textContent = state.localProxyEnabled ? `Включён (${state.localProxyAddr})` : "Выключен (прямой выход нод)";
  }
  const lpAddrEl = $("lpAddr");
  if (lpAddrEl && document.activeElement !== lpAddrEl && !lpAddrEl.dataset.dirty) {
    lpAddrEl.value = state.localProxyAddr;
  }
  const lpPkgEl = $("lpPkg");
  if (lpPkgEl && document.activeElement !== lpPkgEl && !lpPkgEl.dataset.dirty) {
    lpPkgEl.value = state.localProxyPkg;
  }
  const lpUserEl = $("lpUser");
  if (lpUserEl && document.activeElement !== lpUserEl && !lpUserEl.dataset.dirty) {
    lpUserEl.value = state.localProxyUser;
  }
  const lpPassEl = $("lpPass");
  if (lpPassEl && document.activeElement !== lpPassEl && !lpPassEl.dataset.dirty) {
    lpPassEl.value = state.localProxyPass;
  }

  fillSelect("wifiPreset", items, state.wifiPreset);
  fillSelect("mobPreset", items, state.mobPreset);
  updateMihomoButtons();

  if (kv.TEST_STATE === "RUNNING") {
    renderTop3("");
    if (!state.testing) {
      state.testing = true;
      setBusy(true, true);
      setOut(testLog || "Тест выполняется...");
      scheduleTestPoll();
    }
  } else {
    renderTop3(testLog, state.activePreset);
  }

  if (state.activeTab === "monitor" && isRun) pollMihomoLocalApi();
}

async function pollMihomoLocalApi() {
  if (state.curMode !== "running") {
    $("monApi").textContent = "Остановлен";
    $("monConns").textContent = "Недоступно";
    return;
  }
  try {
    const ctrl = new AbortController();
    const tid = setTimeout(() => ctrl.abort(), 1500);
    const [memRes, connRes] = await Promise.all([
      fetch(`${MH_API}/memory`, { signal: ctrl.signal }).catch(() => null),
      fetch(`${MH_API}/connections`, { signal: ctrl.signal }).catch(() => null)
    ]);
    clearTimeout(tid);
    if (memRes && memRes.ok) {
      const m = await memRes.json();
      $("monApi").textContent = m.inuse ? `OK (${(m.inuse / 1048576).toFixed(1)} MB)` : "OK";
    } else {
      $("monApi").textContent = "Недоступно";
    }
    if (connRes && connRes.ok) {
      const c = await connRes.json();
      const cnt = Array.isArray(c.connections) ? c.connections.length : 0;
      $("monConns").textContent = String(cnt);
    } else {
      $("monConns").textContent = "Недоступно";
    }
  } catch (_) {
    $("monApi").textContent = "Недоступно";
    $("monConns").textContent = "Недоступно";
  }
}

function getActionLabel(arg) {
  if (arg === "start") return "Запускаю NetBypass (Mihomo + Zapret2)...";
  if (arg === "stop") return "Останавливаю службы и очищаю правила...";
  if (arg === "reload-sub") return "Обновляю узлы подписки...";
  if (arg === "open-ui") return "Открываю панель Zashboard...";
  if (arg === "diag") return "Выполняю полную диагностику...";
  if (arg.startsWith("sub")) return "Применяю подписку Mihomo...";
  if (arg.startsWith("preset-save")) return "Проверяю стратегию (--dry-run)...";
  if (arg.startsWith("preset") || arg.startsWith("netpreset")) return "Перезагружаю стратегию Zapret2...";
  return `Выполняется: ${arg}...`;
}

async function runAct(arg, timeoutMs = 45000, btnEl = null, phase = "restarting") {
  if (state.busy) return false;
  haptic();
  takeSnapshot(`До: ${arg.split(" ")[0]}`);
  state.phase = phase;
  renderEngineBadge();
  setBusy(true);
  if (btnEl) btnEl.classList.add("loading");
  const statusTxt = getActionLabel(arg);
  showMsg(statusTxt, "work");
  setOut(statusTxt);
  let ok = false;
  try {
    const res = await ksuExec(`${ACT} ${arg}`, timeoutMs);
    ok = res.errno === 0;
    const outTxt = (res.stdout + "\n" + res.stderr).trim() || "Готово.";
    setOut(outTxt);
    const lines = outTxt.split("\n").filter(Boolean);
    const summary = (arg === "diag" && lines[0]) ? lines[0] : (lines[lines.length - 1] || outTxt);
    if (arg === "diag") {
      state.diagText = outTxt;
      renderDiagSummary(outTxt);
    }
    state.phase = ok ? "idle" : "error";
    showMsg(summary, ok ? "ok" : "err");
    addEvent(`${arg.split(" ")[0]}: ${summary}`, ok ? "ok" : "err");
    await refresh();
    takeSnapshot(`После: ${arg.split(" ")[0]}`);
  } finally {
    if (btnEl) btnEl.classList.remove("loading");
    setBusy(state.testing, state.testing);
  }
  return ok;
}

function renderDiagSummary(text) {
  const box = $("diagSummary");
  if (!box) return;
  box.textContent = "";
  const lines = text.split("\n");
  const errs = lines.filter((l) => /\[ERR\]|error|fatal|failed|Permission denied/i.test(l));
  const warns = lines.filter((l) => /\[WARN\]|warn/i.test(l));
  const hasRule5000 = /5000:/.test(text);
  const hasMangle = /ZAPRET2_POST|NFQUEUE/.test(text);

  const mkCard = (cls, title, desc) => {
    const c = document.createElement("div");
    c.className = `ai-card ${cls}`;
    const t = document.createElement("div");
    t.className = "ai-title";
    t.textContent = title;
    const d = document.createElement("div");
    d.className = "ai-desc";
    d.textContent = desc;
    c.appendChild(t);
    c.appendChild(d);
    return c;
  };

  box.appendChild(mkCard(
    errs.length ? "err" : "ok",
    errs.length ? `Критические ошибки: ${errs.length}` : "Критических ошибок не найдено",
    errs.length ? errs.slice(0, 3).join(" | ") : "Основные компоненты не сообщили об ошибках."
  ));
  if (warns.length) {
    box.appendChild(mkCard("warn", `Предупреждения: ${warns.length}`, warns.slice(0, 3).join(" | ")));
  }
  box.appendChild(mkCard(
    hasRule5000 && hasMangle ? "ok" : "warn",
    "Маршрутизация и NFQUEUE",
    `ip rule 5000: ${hasRule5000 ? "OK" : "Не найдено"} • ZAPRET2_POST: ${hasMangle ? "OK" : "Не найдено"}`
  ));
}

function parseTop3(logText) {
  if (!logText) return [];
  const marker = "=== Top 3 ===";
  const idx = logText.lastIndexOf(marker);
  if (idx === -1) return [];
  const lines = logText.slice(idx + marker.length).split("\n").slice(1);
  const res = [];
  for (const line of lines) {
    const m = line.match(/^\s*\[(\d+)\/(\d+)\s*\|\s*(\d+)ms\]\s+(.+?)\s*$/);
    if (!m) { if (line.trim() === "") continue; break; }
    const score = parseInt(m[1], 10), max = parseInt(m[2], 10), ms = parseInt(m[3], 10), name = m[4];
    if (score > 0) res.push({ score, max, ms, name });
    if (res.length >= 3) break;
  }
  return res;
}

function parsePresetDetails(logText) {
  const map = {};
  if (!logText) return map;
  for (const line of logText.split("\n")) {
    const m = line.match(/^\[\d+\/\d+\]\s+\[\d+\/\d+\s*\|\s*\d+ms\]\s+(.+?)\s*\|\s*(.+?)\s*$/);
    if (m) map[m[2].trim()] = m[1].trim().split(/\s+/);
  }
  return map;
}

function renderTop3(logText, activePreset = "") {
  const wrap = $("top3Wrap");
  const list = $("top3List");
  if (!wrap || !list) return;
  const hash = `${activePreset}|${logText}`;
  if (hash === lastTop3Hash) return;
  lastTop3Hash = hash;

  const items = parseTop3(logText);
  const detailsMap = parsePresetDetails(logText);
  list.textContent = "";
  if (!items.length) { lastTop3Text = ""; wrap.style.display = "none"; return; }

  $("top3Title").textContent = `Топ-${items.length} (нажмите для применения):`;
  const copyLines = [`=== Top ${items.length} ===`];
  const frag = document.createDocumentFragment();
  items.forEach((it, i) => {
    const sec = (it.ms / 1000).toFixed(1) + "s";
    const label = `#${i + 1}: ${it.name} (${it.score}/${it.max} • ${sec})`;
    copyLines.push(label);
    const card = document.createElement("div");
    card.className = "top3-card";
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "btn btn-block btn-sm" + (it.name === activePreset ? " btn-ok" : "");
    btn.setAttribute("data-mutating", "1");
    btn.textContent = label;
    btn.disabled = state.busy;
    btn.onclick = () => runAct(`preset '${escSh(it.name)}'`, 45000, btn, "restarting");
    card.appendChild(btn);
    const tokens = detailsMap[it.name];
    if (tokens && tokens.length) {
      const det = document.createElement("details");
      det.className = "mt-8";
      const sum = document.createElement("summary");
      sum.className = "muted-note";
      sum.textContent = "Детали по доменам";
      det.appendChild(sum);
      const tags = document.createElement("div");
      tags.className = "top3-tags";
      tokens.forEach((tok) => {
        const eq = tok.lastIndexOf("=");
        if (eq === -1) return;
        const span = document.createElement("span");
        const st = tok.slice(eq + 1);
        span.className = "top3-tag " + (st === "OK" ? "ok" : "fail");
        span.textContent = `${tok.slice(0, eq)}: ${st}`;
        tags.appendChild(span);
      });
      det.appendChild(tags);
      card.appendChild(det);
    }
    frag.appendChild(card);
  });
  list.appendChild(frag);
  lastTop3Text = copyLines.join("\n");
  wrap.style.display = "block";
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
      state.testing = false; pollTimer = null; pollErrs = 0;
      setBusy(false);
      showMsg("Не удалось получить статус подбора.", "err");
      return;
    }
    pollErrs = 0;
    const lines = (st.stdout || "").split("\n");
    const runState = (lines[0] || "").trim();
    const body = lines.slice(1).join("\n");
    setOut(body || "Подбор стратегий...");
    if (runState === "RUNNING") {
      const pm = body.match(/\[(\d+\/\d+)\]\s+\[/g);
      if (pm && pm.length) {
        const lastP = pm[pm.length - 1].replace(/[\[\]\s]/g, "");
        showMsg(`Идёт подбор стратегий: ${lastP}...`, "work");
      }
      scheduleTestPoll();
    } else {
      state.testing = false; pollTimer = null;
      setBusy(false);
      const hasErr = /\[ERR\]|\[WARN\] No tested preset/.test(body);
      showMsg(hasErr ? "Подбор завершился с ошибкой или без рабочего пресета." : "Подбор стратегий завершён.", hasErr ? "err" : "ok");
      addEvent("Подбор стратегий завершён", hasErr ? "warn" : "ok");
      await refresh();
    }
  }, 1500);
}

async function startBgTest(mode, btnEl) {
  if (state.busy || state.testing) return;
  haptic();
  const cats = Array.from(document.querySelectorAll(".tcat:checked")).map((c) => c.value).join(",");
  const raw = $("customDom").value.trim();
  const doms = raw.split(/[\s,;]+/).map((s) => s.replace(/^https?:\/\//i, "").split("/")[0].split(":")[0].replace(/[^a-zA-Z0-9.-]/g, "")).filter(Boolean).join(" ");
  if (!cats && !doms) {
    showMsg("Выберите хотя бы одну категорию или введите домен.", "err");
    return;
  }
  state.testing = true; pollErrs = 0;
  setBusy(true, true);
  if (btnEl) btnEl.classList.add("loading");
  renderTop3("");
  let args = mode === "all" ? "--all --auto" : "--quick --auto";
  const tSec = $("testTimeout")?.value || "3";
  args += ` --targets='${escSh(cats || "none")}' --timeout='${escSh(tSec)}'`;
  if (doms) args += ` --domains '${escSh(doms)}'`;
  const res = await ksuExec(`${ACT} test-bg ${args}`);
  if (btnEl) btnEl.classList.remove("loading");
  setOut((res.stdout + "\n" + res.stderr).trim() || "Запуск теста...");
  if (res.errno !== 0) {
    state.testing = false; setBusy(false);
    showMsg("Не удалось запустить подбор.", "err");
    await refresh();
    return;
  }
  addEvent(`Запущен подбор стратегий (${mode})`, "info");
  showMsg("Тестирую стратегии обхода DPI...", "work");
  scheduleTestPoll();
}

async function stopBgTest() {
  haptic();
  state.testing = false;
  if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }
  setBusy(true);
  try {
    const res = await ksuExec(`${ACT} test-stop`, 50000);
    setOut(($("out").textContent || "") + "\n" + (res.stdout + "\n" + res.stderr).trim());
    showMsg(res.errno === 0 ? "Подбор остановлен." : "Ошибка остановки подбора.", res.errno === 0 ? "ok" : "err");
    addEvent("Подбор стратегий остановлен", "warn");
    await refresh();
  } finally {
    setBusy(state.testing, state.testing);
  }
}

async function startBgUpdate(flag, btnEl = null) {
  if (state.busy || state.testing) return;
  haptic();
  if (updTimer) { clearTimeout(updTimer); updTimer = null; }
  setBusy(true);
  if (btnEl) btnEl.classList.add("loading");
  const statusTxt = flag === "--check" ? "Проверяю наличие обновлений..." : "Скачиваю и проверяю обновления...";
  showMsg(statusTxt, "work");
  setOut(statusTxt);
  const res = await ksuExec(`${ACT} update-bg ${flag}`.trim(), 15000);
  if (res.errno !== 0) {
    if (btnEl) btnEl.classList.remove("loading");
    setBusy(false);
    setOut((res.stdout + "\n" + res.stderr).trim() || "Ошибка запуска");
    showMsg("Не удалось запустить обновление.", "err");
    return;
  }
  const pollUpd = async () => {
    if (updTimer === null || document.hidden) return;
    const st = await ksuExec(`${ACT} update-status`, 10000);
    if (updTimer === null) return;
    if (st.errno !== 0 && !st.stdout) {
      updTimer = null;
      if (btnEl) btnEl.classList.remove("loading");
      await refresh();
      setBusy(state.testing, state.testing);
      showMsg(st.stderr || "Ошибка чтения статуса обновления.", "err");
      return;
    }
    const lines = (st.stdout || "").split("\n");
    const runState = (lines[0] || "").trim();
    const body = lines.slice(1).join("\n").trim();
    if (body) setOut(body);
    if (runState === "RUNNING") {
      updTimer = setTimeout(pollUpd, 1200);
    } else {
      updTimer = null;
      if (btnEl) btnEl.classList.remove("loading");
      await refresh();
      setBusy(state.testing, state.testing);
      const hasErr = /\[ERR\]/.test(body);
      showMsg(hasErr ? "Обновление завершилось с ошибкой (см. Diagnostics)." : "Операция обновления завершена.", hasErr ? "err" : "ok");
      addEvent(`Обновление (${flag || "all"}) завершено`, hasErr ? "err" : "ok");
    }
  };
  updTimer = setTimeout(pollUpd, 800);
}

async function fetchLogs() {
  const box = $("logsBox");
  if (!box) return;
  box.textContent = "Загружаю журналы...";
  const res = await ksuExec(`${ACT} logs-tail`, 15000);
  if (res.errno === 0 && res.stdout) {
    state.logsText = res.stdout;
    box.textContent = res.stdout;
  } else {
    box.textContent = res.stderr || "Не удалось прочитать журналы.";
  }
}

function runAiAnalysis() {
  const box = $("aiFindings");
  if (!box) return;
  box.textContent = "";
  const findings = [];

  if (state.curMode === "running" && state.curWd === 0) {
    findings.push({
      level: "warn",
      title: "Watchdog отключён при работающем туннеле",
      desc: "При сбое mihomo или nfqws2 автоматическое восстановление не сработает.",
      actLabel: "Включить Watchdog",
      act: () => runAct("watchdog 1", 20000)
    });
  }
  if (!state.subUrl && state.nodesCnt === 0) {
    findings.push({
      level: "warn",
      title: "Нет активных прокси-источников",
      desc: "Подписка Mihomo пуста и пользовательские узлы не добавлены. Работает только локальный Zapret2.",
      actLabel: "Перейти в Network",
      act: () => switchTab("network")
    });
  }
  if (state.mhRssKb > 135000) {
    findings.push({
      level: "warn",
      title: `Повышенное потребление памяти Mihomo (${(state.mhRssKb / 1024).toFixed(1)} MB)`,
      desc: "Память приближается к лимиту Go GC. Рекомендуется перезапуск или обновление подписки.",
      actLabel: "Перезапустить",
      act: () => runAct("start", 45000, null, "restarting")
    });
  }

  const combinedLogs = `${state.logsText}\n${state.diagText}\n${state.testLog}`;
  const errLines = combinedLogs.split("\n").filter((l) => /\[ERR\]|fatal|panic|Permission denied|failed/i.test(l));
  if (errLines.length) {
    findings.push({
      level: "err",
      title: `Найдены ошибки в журналах (${errLines.length})`,
      desc: `Последняя: ${errLines[errLines.length - 1].slice(0, 140)}`,
      actLabel: "Запустить диагностику",
      act: () => { switchTab("diagnostics"); runAct("diag", 45000); }
    });
  }

  const top = parseTop3(state.testLog);
  if (top.length && state.activePreset !== top[0].name) {
    findings.push({
      level: "ok",
      title: `Найдена более результативная стратегия: ${top[0].name}`,
      desc: `Результат теста: ${top[0].score}/${top[0].max} за ${(top[0].ms / 1000).toFixed(1)}s (текущая: ${state.activePreset}).`,
      actLabel: `Применить ${top[0].name}`,
      act: () => runAct(`preset '${escSh(top[0].name)}'`, 45000, null, "restarting")
    });
  }

  if (!findings.length) {
    findings.push({
      level: "ok",
      title: "Критических аномалий не выявлено",
      desc: `Режим: ${state.curMode}, сеть: ${state.netType}, стратегия: ${state.activePreset}. Для глубокой проверки логов нажмите «Загрузить логи» в Monitor или «Полная диагностика».`
    });
  }

  const frag = document.createDocumentFragment();
  findings.forEach((f) => {
    const card = document.createElement("div");
    card.className = `ai-card ${f.level}`;
    const t = document.createElement("div");
    t.className = "ai-title";
    t.textContent = f.title;
    const d = document.createElement("div");
    d.className = "ai-desc";
    d.textContent = f.desc;
    card.appendChild(t);
    card.appendChild(d);
    if (f.act) {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "btn btn-sm";
      b.textContent = f.actLabel;
      b.onclick = f.act;
      card.appendChild(b);
    }
    frag.appendChild(card);
  });
  box.appendChild(frag);

  state.aiHistory.unshift({ ts: nowTime(), text: `Анализ: найдено записей — ${findings.length} (${findings[0].title})` });
  if (state.aiHistory.length > 20) state.aiHistory.length = 20;
  renderAiCompare();
}

function renderAiCompare() {
  const cmp = $("aiCompare");
  const hist = $("aiHistory");
  if (cmp) {
    if (state.snapshots.length >= 2) {
      const after = state.snapshots[0];
      const before = state.snapshots[1];
      cmp.textContent = `До (${before.ts}): ${before.mode}, ${before.preset}, RAM ${before.ramMb} MB → После (${after.ts}): ${after.mode}, ${after.preset}, RAM ${after.ramMb} MB`;
    } else if (state.snapshots.length === 1) {
      const s = state.snapshots[0];
      cmp.textContent = `Последний снимок (${s.ts}): ${s.mode}, ${s.preset}, RAM ${s.ramMb} MB`;
    }
  }
  if (hist) {
    hist.textContent = "";
    state.aiHistory.forEach((h) => {
      const item = document.createElement("div");
      item.className = "tl-item";
      const dot = document.createElement("span");
      dot.className = "tl-dot";
      const body = document.createElement("div");
      const tm = document.createElement("div");
      tm.className = "tl-time";
      tm.textContent = h.ts;
      const msg = document.createElement("div");
      msg.textContent = h.text;
      body.appendChild(tm);
      body.appendChild(msg);
      item.appendChild(dot);
      item.appendChild(body);
      hist.appendChild(item);
    });
  }
}

function switchTab(tabName) {
  state.activeTab = tabName;
  try { localStorage.setItem("nb_tab", tabName); } catch (_) {}
  document.querySelectorAll(".tab-panel").forEach((p) => {
    p.classList.toggle("active", p.id === `tab-${tabName}`);
  });
  document.querySelectorAll(".nav-btn").forEach((b) => {
    const active = b.dataset.tab === tabName;
    b.classList.toggle("active", active);
    b.setAttribute("aria-selected", active ? "true" : "false");
  });
  if (tabName === "monitor" && state.curMode === "running") {
    pollMihomoLocalApi();
  }
}

async function copyText(text) {
  if (!text) return false;
  try {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch (_) {}
  const ta = document.createElement("textarea");
  ta.value = text;
  ta.setAttribute("readonly", "");
  ta.style.cssText = "position:fixed;top:-9999px;opacity:0;";
  document.body.appendChild(ta);
  ta.select();
  let ok = false;
  try { ok = document.execCommand("copy"); } catch (_) {}
  document.body.removeChild(ta);
  return ok;
}

function applyTheme(t) {
  if (t === "light" || t === "dark") {
    document.documentElement.setAttribute("data-theme", t);
  } else {
    document.documentElement.removeAttribute("data-theme");
  }
}

function initBindings() {
  document.querySelectorAll(".nav-btn").forEach((b) => {
    b.addEventListener("click", () => switchTab(b.dataset.tab));
  });

  $("themeBtn").addEventListener("click", () => {
    const cur = document.documentElement.getAttribute("data-theme") || "dark";
    const next = cur === "dark" ? "light" : "dark";
    applyTheme(next);
    try { localStorage.setItem("nb_theme", next); } catch (_) {}
  });

  $("refreshBtn").addEventListener("click", refresh);
  $("monRefreshBtn").addEventListener("click", refresh);
  $("btn_start").addEventListener("click", (e) => runAct("start", 45000, e.currentTarget, "starting"));
  $("btn_restart").addEventListener("click", (e) => runAct("start", 45000, e.currentTarget, "restarting"));
  $("btn_stop").addEventListener("click", (e) => {
    if (state.curMode === "running" && !confirm("Остановить NetBypass (Mihomo + Zapret2)?")) return;
    runAct("stop", 45000, e.currentTarget, "stopping");
  });
  $("btn_check").addEventListener("click", (e) => { switchTab("diagnostics"); runAct("diag", 45000, e.currentTarget); });
  $("reloadSubBtn").addEventListener("click", (e) => runAct("reload-sub", 45000, e.currentTarget));
  $("openUiBtn").addEventListener("click", (e) => runAct("open-ui", 45000, e.currentTarget));

  const toggleSwitch = (el, fn) => {
    el.addEventListener("click", fn);
    el.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") { e.preventDefault(); fn(); }
    });
  };
  toggleSwitch($("wdCard"), () => runAct(`watchdog ${state.curWd ? 0 : 1}`, 25000));
  toggleSwitch($("autoNetCard"), () => runAct(`autonet ${state.curAutoNet ? 0 : 1}`, 25000));

  $("boot_none").addEventListener("click", (e) => runAct("boot none", 25000, e.currentTarget));
  $("boot_auto").addEventListener("click", (e) => runAct("boot auto", 25000, e.currentTarget));

  $("updCheckBtn").addEventListener("click", (e) => startBgUpdate("--check", e.currentTarget));
  $("updModBtn").addEventListener("click", (e) => startBgUpdate("--module", e.currentTarget));
  $("updAllBtn").addEventListener("click", (e) => startBgUpdate("", e.currentTarget));

  $("saveNetPresetsBtn").addEventListener("click", (e) => {
    const w = $("wifiPreset").value;
    const m = $("mobPreset").value;
    if (!w || !m) { showMsg("Нет доступных профилей Zapret2.", "err"); return; }
    runAct(`netpreset-both '${escSh(w)}' '${escSh(m)}'`, 45000, e.currentTarget, "restarting");
  });

  $("subUrl").addEventListener("input", function () { this.dataset.dirty = "1"; });
  $("clearSubBtn").addEventListener("click", () => {
    haptic();
    const s = $("subUrl");
    s.value = "";
    s.dataset.dirty = "1";
    s.focus();
  });
  const lpCard = $("lpCard");
  const toggleLp = () => {
    const next = lpCard.getAttribute("aria-checked") === "true" ? 0 : 1;
    lpCard.setAttribute("aria-checked", next ? "true" : "false");
    lpCard.dataset.dirty = "1";
    $("lpLbl").textContent = next ? `Включён (${$("lpAddr").value.trim() || "127.0.0.1:1080"})` : "Выключен (прямой выход нод)";
  };
  lpCard.addEventListener("click", toggleLp);
  lpCard.addEventListener("keydown", (e) => {
    if (e.key === " " || e.key === "Enter") { e.preventDefault(); toggleLp(); }
  });
  $("lpAddr").addEventListener("input", (e) => { e.target.dataset.dirty = "1"; });
  $("lpPkg").addEventListener("input", (e) => { e.target.dataset.dirty = "1"; });
  $("lpUser").addEventListener("input", (e) => { e.target.dataset.dirty = "1"; });
  $("lpPass").addEventListener("input", (e) => { e.target.dataset.dirty = "1"; });
  $("saveLpBtn").addEventListener("click", async (e) => {
    const en = lpCard.getAttribute("aria-checked") === "true" ? 1 : 0;
    const addr = ($("lpAddr").value.trim() || "127.0.0.1:1080");
    const pkg = $("lpPkg").value.trim();
    const user = $("lpUser").value.trim();
    const pass = $("lpPass").value;
    if (!/^[^\s:]+:\d+$/.test(addr)) {
      showMsg("Адрес должен быть в формате host:port", "err");
      return;
    }
    if (pkg && /[^A-Za-z0-9._,]/.test(pkg)) {
      showMsg("Некорректные символы в списке пакетов", "err");
      return;
    }
    const ok = await runAct(`local-proxy ${en} '${escSh(addr)}' '${escSh(pkg)}' '${escSh(user)}' '${escSh(pass)}'`, 60000, e.currentTarget, "restarting");
    if (ok) {
      delete lpCard.dataset.dirty;
      delete $("lpAddr").dataset.dirty;
      delete $("lpPkg").dataset.dirty;
      delete $("lpUser").dataset.dirty;
      delete $("lpPass").dataset.dirty;
    }
  });

  $("saveSubBtn").addEventListener("click", async (e) => {
    const s = $("subUrl");
    const u = s.value.trim();
    if (!u) {
      const ok = await runAct("sub-clear", 60000, e.currentTarget, "restarting");
      if (ok) delete s.dataset.dirty;
      return;
    }
    if (!/^https?:\/\//i.test(u)) {
      showMsg("Ссылка должна начинаться с http:// или https://", "err");
      return;
    }
    const ok = await runAct(`sub '${escSh(u)}'`, 60000, e.currentTarget, "restarting");
    if (ok) delete s.dataset.dirty;
  });

  $("loadNodesBtn").addEventListener("click", async () => {
    const res = await ksuExec(`${ACT} nodes-read`);
    if (res.errno === 0) {
      $("customNodesBody").value = (res.stdout || "").trim();
      state.nodesLoaded = true;
      showMsg("Узлы загружены в редактор.", "ok");
    }
  });
  $("saveNodesBtn").addEventListener("click", async (e) => {
    const raw = $("customNodesBody").value.trim();
    const lines = raw ? raw.split("\n").map((s) => s.trim()).filter((s) => s && !s.startsWith("#")) : [];
    const validRe = /^(vless|vmess|trojan|ss|ssr|hy2|hysteria2?|tuic|socks5|http|wireguard):\/\/\S+/i;
    const bad = lines.find((l) => !validRe.test(l));
    if (bad) { showMsg(`Некорректная ссылка ноды: ${bad.slice(0, 48)}`, "err"); return; }
    const clean = lines.join("\n");
    const b64 = clean ? toBase64(clean + "\n") : "";
    const ok = await runAct(`nodes-save '${b64}'`, 60000, e.currentTarget, "restarting");
    if (ok) state.nodesLoaded = true;
  });
  $("clearNodesBtn").addEventListener("click", async (e) => {
    if (!confirm("Удалить все пользовательские узлы?")) return;
    const ok = await runAct("nodes-save ''", 60000, e.currentTarget, "restarting");
    if (ok) { $("customNodesBody").value = ""; state.nodesLoaded = true; }
  });

  $("quickTestBtn").addEventListener("click", (e) => startBgTest("quick", e.currentTarget));
  $("allTestBtn").addEventListener("click", (e) => startBgTest("all", e.currentTarget));
  $("stopTestBtn").addEventListener("click", stopBgTest);
  $("copyTop3Btn").addEventListener("click", async () => {
    const ok = await copyText(lastTop3Text || $("out").textContent || "");
    showMsg(ok ? "Скопировано в буфер обмена." : "Не удалось скопировать.", ok ? "ok" : "err");
  });

  $("loadPresetBtn").addEventListener("click", async () => {
    const selName = $("wifiPreset").value || $("mobPreset").value || "general ALT.txt";
    const res = await ksuExec(`${ACT} preset-read '${escSh(selName)}'`);
    if (res.errno !== 0) { showMsg(res.stderr || "Не удалось загрузить пресет.", "err"); return; }
    $("customPreBody").value = res.stdout;
    showMsg(`Загружен пресет: ${selName}`, "ok");
  });
  const handleSavePreset = async (applyNow, btnEl) => {
    let name = $("customPreName").value.trim() || "custom.txt";
    if (!name.endsWith(".txt")) name += ".txt";
    const body = $("customPreBody").value.trim();
    if (!body) { showMsg("Введите аргументы стратегии.", "err"); return; }
    const b64 = toBase64(body + "\n");
    const ok = await runAct(`preset-save '${escSh(name)}' '${b64}'`, 45000, btnEl);
    if (ok && applyNow) await runAct(`preset '${escSh(name)}'`, 45000, btnEl, "restarting");
  };
  $("savePresetBtn").addEventListener("click", (e) => handleSavePreset(false, e.currentTarget));
  $("saveApplyPresetBtn").addEventListener("click", (e) => handleSavePreset(true, e.currentTarget));

  $("clearTlBtn").addEventListener("click", () => { state.timeline = []; renderTimeline(); });
  $("fetchLogsBtn").addEventListener("click", fetchLogs);
  $("runDiagBtn").addEventListener("click", (e) => runAct("diag", 45000, e.currentTarget));
  $("exportDiagBtn").addEventListener("click", async () => {
    const ok = await copyText(state.diagText || $("out").textContent || "");
    showMsg(ok ? "Отчёт скопирован." : "Нет данных отчёта.", ok ? "ok" : "err");
  });
  $("copyOutBtn").addEventListener("click", async () => {
    const ok = await copyText($("out").textContent || "");
    showMsg(ok ? "Вывод скопирован." : "Нечего копировать.", ok ? "ok" : "err");
  });
  $("aiAnalyzeBtn").addEventListener("click", runAiAnalysis);

  document.addEventListener("visibilitychange", () => {
    if (document.hidden) {
      if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }
      if (updTimer) { clearTimeout(updTimer); updTimer = null; }
    } else {
      refresh();
      if (state.testing) scheduleTestPoll();
    }
  });
  window.addEventListener("pagehide", () => {
    if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }
    if (updTimer) { clearTimeout(updTimer); updTimer = null; }
  });
}

try {
  const savedTheme = localStorage.getItem("nb_theme");
  if (savedTheme) applyTheme(savedTheme);
  const savedTab = localStorage.getItem("nb_tab");
  if (savedTab && $(`tab-${savedTab}`)) switchTab(savedTab);
} catch (_) {}

initBindings();
refresh();
