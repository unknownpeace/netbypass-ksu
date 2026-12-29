"use strict";

const ACT = "/system/bin/sh /data/adb/modules/netbypass_ksu/action.sh";
const MH_API = "http://127.0.0.1:9090";

const state = {
  busy: false,
  testing: false,
  phase: "idle",
  running: false,
  wd: 1,
  autoNet: 1,
  z2Enabled: 1,
  voiceUdp: 0,
  quicBlock: 0,
  lpPickerCat: "user",
  lpPickerSearch: "",
  boot: "none",
  net: "—",
  preset: "—",
  wifiPreset: "",
  mobPreset: "",
  dnsPort: "10553",
  mhRss: 0,
  z2Rss: 0,
  mhPid: "-",
  z2Pid: "-",
  subUrl: "",
  lpOn: 0,
  lpAddr: "127.0.0.1:1080",
  lpPkg: "",
  lpUser: "",
  lpPass: "",
  afMode: "off",
  afList: "",
  afDraftMode: "off",
  afDraftSet: new Set(),
  afApps: [],
  afAppsLoaded: false,
  afAppsLoading: false,
  afCat: "user",
  afSearch: "",
  privateDns: "off",
  nfqOk: true,
  nodesCnt: 0,
  testLog: "",
  diagText: "",
  tab: "overview",
  subtab: "nodes",
  consoleMode: "out"
};

let cbSeq = 0;
let pollTimer = null;
let updTimer = null;
let toastTimer = null;
let pollErrs = 0;
let lastOut = "";
let lastTop3Hash = "";
let lastTestLogText = "";
let lastTop3Text = "";

const $ = (id) => document.getElementById(id);
const escSh = (s) => String(s).replace(/'/g, "'\\''");
const vib = () => { try { navigator.vibrate?.(8); } catch (_) {} };

function toBase64(str) {
  const bytes = new TextEncoder().encode(str);
  let bin = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(bin);
}

function fromBase64(b64) {
  const bin = atob(String(b64 || "").replace(/\s+/g, ""));
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return new TextDecoder().decode(bytes);
}

function ksuExec(cmd, timeoutMs = 30000) {
  return new Promise((resolve) => {
    if (typeof ksu !== "object" || ksu === null || typeof ksu.exec !== "function") {
      resolve({ errno: 1, stdout: "", stderr: "WebUI API (KernelSU / APatch / MMRL) недоступно." });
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
    try {
      ksu.exec(cmd, "{}", cb);
    } catch (e) {
      if (done) return;
      done = true;
      clearTimeout(timer);
      delete window[cb];
      resolve({ errno: 1, stdout: "", stderr: String(e?.message || e) });
    }
  });
}

function showToast(text, type = "") {
  const el = $("toast");
  const txt = $("toastText");
  if (!el || !txt) return;
  if (toastTimer) { clearTimeout(toastTimer); toastTimer = null; }
  if (!text) {
    el.className = "toast";
    txt.textContent = "";
    return;
  }
  txt.textContent = text;
  el.className = "toast show" + (type ? ` ${type}` : "");
  if (type === "ok") {
    toastTimer = setTimeout(() => { el.className = "toast"; }, 3800);
  }
}

function setOut(text) {
  const val = String(text || "");
  if (val === lastOut) return;
  lastOut = val;
  const box = $("out");
  if (!box) return;
  const nearEnd = (box.scrollHeight - box.clientHeight - box.scrollTop) < 32;
  box.textContent = val;
  if (nearEnd) box.scrollTop = box.scrollHeight;
}

function setBusy(busy, allowStopTest = false) {
  state.busy = busy;
  document.querySelectorAll('[data-mutating="1"]').forEach((el) => {
    el.disabled = busy;
  });
  const stopBtn = $("stopTestBtn");
  if (stopBtn) stopBtn.disabled = !(state.testing || allowStopTest);
  [$("wdCard"), $("autoNetCard"), $("lpCard"), $("z2EnabledCard"), $("voiceUdpCard"), $("quicBlockCard")].forEach((el) => {
    if (el) el.setAttribute("aria-disabled", busy ? "true" : "false");
  });
  if (!busy) syncActionButtons();
}

function syncActionButtons() {
  const orb = $("btn_primary");
  if (orb) {
    const working = state.phase === "starting" || state.phase === "stopping" || state.phase === "restarting";
    orb.classList.toggle("is-on", state.running && !working);
    orb.classList.toggle("is-work", working);
    orb.setAttribute("aria-label", state.running ? "Остановить NetBypass" : "Запустить NetBypass");
  }
  if ($("btn_restart")) $("btn_restart").disabled = state.busy;
  if ($("openUiBtn")) $("openUiBtn").disabled = state.busy || !state.running;
  if ($("reloadSubBtn")) $("reloadSubBtn").disabled = state.busy || !state.running;
}

function renderStatusBadge() {
  const badge = $("stateBadge");
  const txt = $("stateText");
  const glow = $("ambientGlow");
  if (!badge || !txt) return;

  let cls = "status-unknown";
  let label = "Неизвестно";
  let glowCls = "ambient";

  if (state.phase === "starting") { cls = "status-work"; label = "Запуск..."; }
  else if (state.phase === "stopping") { cls = "status-work"; label = "Остановка..."; }
  else if (state.phase === "restarting") { cls = "status-work"; label = "Применение..."; }
  else if (state.phase === "error") { cls = "status-error"; label = "Ошибка"; glowCls = "ambient error"; }
  else if (state.running) {
    const warn = !state.wd || (!state.subUrl && state.nodesCnt === 0);
    cls = warn ? "status-warning" : "status-online";
    label = warn ? "Активен (проверь конфиг)" : "Защита активна";
    glowCls = "ambient online";
  } else {
    cls = "status-offline";
    label = "Остановлен";
  }

  badge.className = `hero-status ${cls}`;
  txt.textContent = label;
  const pBtn = $("btn_primary");
  if (pBtn) pBtn.classList.toggle("is-on", !!(state.running && !state.phase));
  if (glow) glow.className = glowCls;
}

let favPresetsCache = null;
let presetAliasesCache = null;
let uiPrefsDiskMigrated = false;

function readLocalFavPresets() {
  try {
    const raw = localStorage.getItem("nb_fav_presets");
    const arr = raw ? JSON.parse(raw) : [];
    return new Set(Array.isArray(arr) ? arr.filter((x) => typeof x === "string" && x) : []);
  } catch (_) {
    return new Set();
  }
}

function readLocalPresetAliases() {
  try {
    const raw = localStorage.getItem("nb_preset_aliases");
    const obj = raw ? JSON.parse(raw) : {};
    return obj && typeof obj === "object" && !Array.isArray(obj) ? obj : {};
  } catch (_) {
    return {};
  }
}

function sanitizePresetAliases(obj) {
  const clean = {};
  if (obj && typeof obj === "object" && !Array.isArray(obj)) {
    Object.keys(obj).forEach((k) => {
      if (typeof k === "string" && k && typeof obj[k] === "string" && obj[k].trim()) {
        clean[k] = obj[k].trim();
      }
    });
  }
  return clean;
}

function mirrorUiPrefsLocal() {
  try {
    localStorage.setItem("nb_fav_presets", JSON.stringify(Array.from(favPresetsCache || [])));
    localStorage.setItem("nb_preset_aliases", JSON.stringify(presetAliasesCache || {}));
  } catch (_) {}
}

function persistUiPrefsToDisk() {
  const payload = {
    favPresets: Array.from(getFavPresets()),
    presetAliases: sanitizePresetAliases(getPresetAliases())
  };
  mirrorUiPrefsLocal();
  const b64 = toBase64(JSON.stringify(payload) + "\n");
  ksuExec(`${ACT} ui-prefs-set '${escSh(b64)}'`, 8000).catch(() => {});
}

function loadUiPrefsFromDisk(b64) {
  const rawB64 = String(b64 || "").trim();
  if (rawB64) {
    try {
      const parsed = JSON.parse(fromBase64(rawB64));
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        favPresetsCache = new Set(Array.isArray(parsed.favPresets) ? parsed.favPresets.filter((x) => typeof x === "string" && x) : []);
        presetAliasesCache = sanitizePresetAliases(parsed.presetAliases);
        mirrorUiPrefsLocal();
        return;
      }
    } catch (_) {}
  }
  const localFavs = readLocalFavPresets();
  const localAliases = sanitizePresetAliases(readLocalPresetAliases());
  favPresetsCache = localFavs;
  presetAliasesCache = localAliases;
  if (!uiPrefsDiskMigrated && (localFavs.size > 0 || Object.keys(localAliases).length > 0)) {
    uiPrefsDiskMigrated = true;
    persistUiPrefsToDisk();
  }
}

function getFavPresets() {
  if (favPresetsCache === null) favPresetsCache = readLocalFavPresets();
  return new Set(favPresetsCache);
}

function toggleFavPreset(name) {
  const favs = getFavPresets();
  if (favs.has(name)) favs.delete(name);
  else favs.add(name);
  favPresetsCache = favs;
  persistUiPrefsToDisk();
  lastTop3Hash = "";
  lastTop3ItemsSig = "";
  if (Array.isArray(state.presets)) {
    fillSelect("wifiPreset", state.presets, $("wifiPreset") ? $("wifiPreset").value : state.wifiPreset);
    fillSelect("mobPreset", state.presets, $("mobPreset") ? $("mobPreset").value : state.mobPreset);
  }
  if (Array.isArray(state.customPresets)) renderCustomPresets(state.customPresets);
  renderFavPresets(state.presets || [], state.preset || "");
  if (lastTestLogText) renderTop3(lastTestLogText, state.preset || "");
}

function getPresetAliases() {
  if (presetAliasesCache === null) presetAliasesCache = sanitizePresetAliases(readLocalPresetAliases());
  return { ...presetAliasesCache };
}

function displayPresetName(name) {
  const aliases = getPresetAliases();
  const a = typeof aliases[name] === "string" ? aliases[name].trim() : "";
  return a || name;
}

let aliasTargetName = "";
let aliasOpenerEl = null;

function applyAliasValue(name, nextVal) {
  const aliases = getPresetAliases();
  const trimmed = String(nextVal || "").trim();
  if (trimmed) aliases[name] = trimmed;
  else delete aliases[name];
  presetAliasesCache = aliases;
  persistUiPrefsToDisk();
  lastTop3Hash = "";
  lastTop3ItemsSig = "";
  if (Array.isArray(state.presets)) {
    fillSelect("wifiPreset", state.presets, $("wifiPreset") ? $("wifiPreset").value : state.wifiPreset);
    fillSelect("mobPreset", state.presets, $("mobPreset") ? $("mobPreset").value : state.mobPreset);
  }
  if (Array.isArray(state.customPresets)) renderCustomPresets(state.customPresets);
  renderFavPresets(state.presets || [], state.preset || "");
  if (lastTestLogText) renderTop3(lastTestLogText, state.preset || "");
}

function promptPresetAlias(name) {
  const modal = $("aliasModal");
  const inp = $("aliasInput");
  const orig = $("aliasOrigName");
  const aliases = getPresetAliases();
  const cur = typeof aliases[name] === "string" ? aliases[name] : "";
  if (!modal || !inp) {
    const next = window.prompt(`Своё имя для:\n${name}`, cur);
    if (next !== null) applyAliasValue(name, next);
    return;
  }
  aliasTargetName = name;
  aliasOpenerEl = document.activeElement instanceof HTMLElement ? document.activeElement : null;
  if (orig) orig.textContent = name;
  inp.value = cur;
  modal.hidden = false;
  setTimeout(() => { if (!modal.hidden) { inp.focus(); inp.select(); } }, 60);
}

(function initAliasModal() {
  const modal = $("aliasModal");
  const inp = $("aliasInput");
  const closeBtn = $("aliasCloseBtn");
  const resetBtn = $("aliasResetBtn");
  const saveBtn = $("aliasSaveBtn");
  if (!modal || !inp) return;
  const close = () => {
    modal.hidden = true;
    aliasTargetName = "";
    const prev = aliasOpenerEl;
    aliasOpenerEl = null;
    if (prev && prev.isConnected && typeof prev.focus === "function") {
      try { prev.focus(); } catch (_) {}
    }
  };
  const save = () => {
    if (!aliasTargetName) return;
    applyAliasValue(aliasTargetName, inp.value);
    close();
  };
  if (closeBtn) closeBtn.addEventListener("click", close);
  if (resetBtn) resetBtn.addEventListener("click", () => {
    if (!aliasTargetName) return;
    applyAliasValue(aliasTargetName, "");
    close();
  });
  if (saveBtn) saveBtn.addEventListener("click", save);
  inp.addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); save(); }
  });
  modal.addEventListener("keydown", (e) => {
    if (modal.hidden) return;
    if (e.key === "Escape") { e.preventDefault(); close(); return; }
    if (e.key !== "Tab") return;
    const focusables = Array.from(
      modal.querySelectorAll('button:not([disabled]), input:not([disabled]), [tabindex]:not([tabindex="-1"])')
    ).filter((el) => el.offsetParent !== null);
    if (!focusables.length) return;
    const first = focusables[0];
    const last = focusables[focusables.length - 1];
    if (e.shiftKey && document.activeElement === first) {
      e.preventDefault();
      last.focus();
    } else if (!e.shiftKey && document.activeElement === last) {
      e.preventDefault();
      first.focus();
    }
  });
  modal.addEventListener("click", (e) => {
    if (e.target === modal) close();
  });
})();

let confirmModalOpen = false;

function openConfirmModal({ title = "Подтверждение", message = "", confirmText = "Удалить", cancelText = "Отмена" } = {}) {
  const modal = $("confirmModal");
  const titleEl = $("confirmModalTitle");
  const msgEl = $("confirmModalMsg");
  const cancelBtn = $("confirmCancelBtn");
  const okBtn = $("confirmOkBtn");
  if (!modal || !cancelBtn || !okBtn || confirmModalOpen) return Promise.resolve(false);

  confirmModalOpen = true;
  const opener = document.activeElement instanceof HTMLElement ? document.activeElement : null;
  if (titleEl) titleEl.textContent = title;
  if (msgEl) msgEl.textContent = message;
  cancelBtn.textContent = cancelText;
  okBtn.textContent = confirmText;
  cancelBtn.disabled = false;
  okBtn.disabled = false;

  return new Promise((resolve) => {
    let settled = false;
    const finish = (val) => {
      if (settled) return;
      settled = true;
      cancelBtn.disabled = true;
      okBtn.disabled = true;
      modal.hidden = true;
      confirmModalOpen = false;
      cancelBtn.removeEventListener("click", onCancel);
      okBtn.removeEventListener("click", onOk);
      modal.removeEventListener("keydown", onKey);
      modal.removeEventListener("click", onBackdrop);
      if (opener && opener.isConnected && typeof opener.focus === "function") {
        try { opener.focus(); } catch (_) {}
      }
      resolve(val);
    };
    const onCancel = () => finish(false);
    const onOk = () => finish(true);
    const onBackdrop = (e) => { if (e.target === modal) finish(false); };
    const onKey = (e) => {
      if (modal.hidden) return;
      if (e.key === "Escape") { e.preventDefault(); finish(false); return; }
      if (e.key !== "Tab") return;
      const focusables = Array.from(
        modal.querySelectorAll('button:not([disabled]), input:not([disabled]), [tabindex]:not([tabindex="-1"])')
      ).filter((el) => el.offsetParent !== null);
      if (!focusables.length) return;
      const first = focusables[0];
      const last = focusables[focusables.length - 1];
      if (e.shiftKey && document.activeElement === first) {
        e.preventDefault();
        last.focus();
      } else if (!e.shiftKey && document.activeElement === last) {
        e.preventDefault();
        first.focus();
      }
    };

    cancelBtn.addEventListener("click", onCancel);
    okBtn.addEventListener("click", onOk);
    modal.addEventListener("keydown", onKey);
    modal.addEventListener("click", onBackdrop);
    modal.hidden = false;
    setTimeout(() => { if (!modal.hidden && !settled) cancelBtn.focus(); }, 0);
  });
}

function fillSelect(id, list, selected) {
  const sel = $(id);
  if (!sel) return;
  const favs = (id === "wifiPreset" || id === "mobPreset") ? getFavPresets() : new Set();
  const sorted = favs.size
    ? [...list.filter((x) => favs.has(x)), ...list.filter((x) => !favs.has(x))]
    : list;
  const hash = sorted.map((x) => `${favs.has(x) ? "★" : ""}${displayPresetName(x)}=${x}`).join("\n");
  if (sel.dataset.hash !== hash) {
    sel.textContent = "";
    const frag = document.createDocumentFragment();
    sorted.forEach((item) => {
      const opt = document.createElement("option");
      opt.value = item;
      const lbl = displayPresetName(item);
      opt.textContent = favs.has(item) ? `★ ${lbl}` : lbl;
      frag.appendChild(opt);
    });
    sel.appendChild(frag);
    sel.dataset.hash = hash;
  }
  if (selected && sel.value !== selected) sel.value = selected;
}

async function refresh() {
  const res = await ksuExec(`${ACT} ui-state`);
  if (res.errno !== 0 && !res.stdout) {
    state.phase = "error";
    renderStatusBadge();
    syncActionButtons();
    return;
  }

  const raw = res.stdout || "";
  const [headPart = "", afterPre = ""] = raw.split("\n===PRESETS===\n");
  const kv = {};
  headPart.split("\n").forEach((line) => {
    const idx = line.indexOf("=");
    if (idx > 0) kv[line.slice(0, idx)] = line.slice(idx + 1).trim();
  });

  let prePart = "";
  let customPart = "";
  let testLog = "";
  const [preAndCustom = "", tl = ""] = afterPre.split(/\n===TESTLOG===(?:\n|$)/);
  testLog = (tl || "").trim();
  if (/^===TESTLOG===(?:\n|$)/.test(afterPre)) {
    testLog = afterPre.replace(/^===TESTLOG===(?:\n|$)/, "").trim();
  } else if (/\n===CUSTOM_PRESETS===(?:\n|$)/.test(preAndCustom)) {
    const [p1 = "", p2 = ""] = preAndCustom.split(/\n===CUSTOM_PRESETS===(?:\n|$)/);
    prePart = p1;
    customPart = p2;
  } else if (/^===CUSTOM_PRESETS===(?:\n|$)/.test(preAndCustom)) {
    customPart = preAndCustom.replace(/^===CUSTOM_PRESETS===(?:\n|$)/, "");
  } else {
    prePart = preAndCustom;
  }
  const presets = prePart.split("\n").map((s) => s.trim()).filter((s) => s && !/^===.*===$/.test(s)).sort();
  const customPresets = customPart.split("\n").map((s) => s.trim()).filter((s) => s && !/^===.*===$/.test(s)).sort();

  const st = kv.STATUS || "";
  const netM = st.match(/Net:\s*([^|]+)/);
  const preM = st.match(/Preset:\s*([^|]+)/);
  const verM = st.match(/Ver:\s*(\S+)/);
  const bootM = st.match(/Boot:\s*(\S+)/);
  const pidM = st.match(/MH=([^\s)]+)\s+Z2=([^\s)]+)/);

  state.running = st.startsWith("RUNNING");
  if (state.phase === "error") state.phase = "idle";
  state.net = netM ? netM[1].trim() : "—";
  state.preset = preM ? preM[1].trim() : "—";
  state.boot = bootM ? bootM[1].trim() : "none";
  state.mhPid = pidM ? pidM[1] : "-";
  state.z2Pid = pidM ? pidM[2] : "-";

  state.mhRss = parseInt(kv.MH_RSS_KB || "0", 10);
  state.z2Rss = parseInt(kv.Z2_RSS_KB || "0", 10);
  state.tunUp = kv.TUN_UP === "1";
  state.tunMtu = kv.TUN_MTU || "";
  state.dnsPort = kv.DNS_PORT || "10553";
  state.subUrl = kv.SUB || "";
  state.subUa = kv.SUB_UA || "default";
  state.lpOn = parseInt(kv.LOCAL_PROXY_ENABLED || "0", 10) ? 1 : 0;
  state.lpAddr = kv.LOCAL_PROXY_ADDR || "127.0.0.1:1080";
  state.lpPkg = kv.LOCAL_PROXY_PKG || "";
  state.lpUser = kv.LOCAL_PROXY_USER || "";
  state.lpPass = kv.LOCAL_PROXY_PASS || "";
  state.afMode = ["off", "exclude", "include"].includes(kv.APP_FILTER_MODE) ? kv.APP_FILTER_MODE : "off";
  state.afList = kv.APP_FILTER_LIST || "";
  state.privateDns = kv.PRIVATE_DNS || "off";
  loadUiPrefsFromDisk(kv.UI_PREFS_B64 || "");
  state.nfqOk = kv.NFQUEUE_OK !== "0";
  state.nodesCnt = parseInt(kv.NODES_CNT || "0", 10);
  state.wd = kv.WATCHDOG !== undefined ? parseInt(kv.WATCHDOG, 10) : 1;
  state.autoNet = kv.AUTO_NET !== undefined ? parseInt(kv.AUTO_NET, 10) : 1;
  state.z2Enabled = kv.Z2_ENABLED !== undefined ? (parseInt(kv.Z2_ENABLED, 10) ? 1 : 0) : 1;
  state.voiceUdp = parseInt(kv.Z2_VOICE_UDP || "0", 10) ? 1 : 0;
  state.quicBlock = parseInt(kv.Z2_QUIC_BLOCK || "0", 10) ? 1 : 0;
  state.wifiPreset = kv.WIFI_PRESET || "";
  state.mobPreset = kv.MOBILE_PRESET || "";
  state.testLog = testLog;

  if (verM) {
    $("modVer").textContent = verM[1];
    document.title = `NetBypass ${verM[1]}`;
  }

  const netBadge = $("netBadge");
  if (netBadge) {
    if (state.net === "Wi-Fi") { netBadge.textContent = "Wi-Fi"; netBadge.className = "badge badge-net wifi"; }
    else if (state.net === "Mobile") { netBadge.textContent = "LTE"; netBadge.className = "badge badge-net lte"; }
    else { netBadge.textContent = state.net || "—"; netBadge.className = "badge badge-net"; }
  }

  renderStatusBadge();
  syncActionButtons();

  $("heroMeta").textContent = `${displayPresetName(state.preset)} • ${state.autoNet ? `Авто (${state.net})` : "Ручной"}`;
  $("stMh").textContent = state.running && state.mhPid !== "-" ? `PID ${state.mhPid}` : (state.running ? "ON" : "Выкл");
  $("stZ2").textContent = state.running && state.z2Pid !== "-" ? `PID ${state.z2Pid}` : (state.running ? "ON" : "Выкл");
  setBentoState("stMh", state.running && state.mhPid !== "-" ? "ok" : (state.running ? "warn" : "off"));
  setBentoState("stZ2", !state.z2Enabled ? "off" : (state.running && state.z2Pid !== "-" ? "ok" : (state.running ? "warn" : "off")));
  if (!state.running) {
    $("stTun").textContent = "Выкл";
    $("stTun").title = "Интерфейс MetaTun неактивен (движок остановлен)";
    setBentoState("stTun", "off");
  } else if (state.tunUp) {
    $("stTun").textContent = state.tunMtu ? `MTU ${state.tunMtu}` : "ON";
    $("stTun").title = `Интерфейс MetaTun поднят${state.tunMtu ? ` (MTU ${state.tunMtu})` : ""}`;
    setBentoState("stTun", "ok");
  } else {
    $("stTun").textContent = "Не поднят";
    $("stTun").title = "Mihomo запущен, но интерфейс MetaTun отсутствует";
    setBentoState("stTun", "warn");
  }

  const totalKb = state.mhRss + state.z2Rss;
  $("hlRam").textContent = totalKb > 0 ? `${(totalKb / 1024).toFixed(1)} MB` : "—";
  $("monMhRam").textContent = state.mhRss > 0 ? `${(state.mhRss / 1024).toFixed(1)} MB` : "—";
  $("monZ2Ram").textContent = state.z2Rss > 0 ? `${(state.z2Rss / 1024).toFixed(1)} MB` : "—";
  setBentoState("monMhRam", state.mhRss > 0 ? "ok" : "off");
  setBentoState("monZ2Ram", state.z2Rss > 0 ? "ok" : "off");

  $("ovDns").textContent = `DNS ${state.dnsPort}`;
  $("ovPreset").textContent = state.preset;

  $("wdCard").setAttribute("aria-checked", state.wd ? "true" : "false");
  $("wdLbl").textContent = state.wd ? "Вкл" : "Выкл";
  $("autoNetCard").setAttribute("aria-checked", state.autoNet ? "true" : "false");
  $("autoNetLbl").textContent = state.autoNet ? "Вкл" : "Выкл";
  $("z2EnabledCard").setAttribute("aria-checked", state.z2Enabled ? "true" : "false");
  if ($("z2EnabledLbl")) {
    if (!state.nfqOk) $("z2EnabledLbl").textContent = "Ядро без xt_NFQUEUE — работает только Mihomo";
    else $("z2EnabledLbl").textContent = state.z2Enabled ? "Вкл (обход DPI на уровне ядра)" : "Выкл (только Mihomo TUN)";
  }
  const pdnsCard = $("pdnsWarnCard");
  if (pdnsCard) {
    const hasPdns = state.privateDns && state.privateDns !== "off" && state.privateDns !== "null";
    pdnsCard.hidden = !hasPdns;
    if (hasPdns && $("pdnsWarnLbl")) {
      $("pdnsWarnLbl").textContent = `Режим "${state.privateDns}" может блокировать трафик MetaTun`;
    }
  }
  const obCard = $("onboardCard");
  if (obCard) {
    obCard.hidden = !!(state.subUrl || state.nodesCnt > 0);
  }
  $("voiceUdpCard").setAttribute("aria-checked", state.voiceUdp ? "true" : "false");
  $("voiceUdpLbl").textContent = state.voiceUdp ? "Вкл (3478-3481, 5349, 19294-19344, 50000-65535)" : "Выкл (только порт 443)";
  if ($("quicBlockCard")) $("quicBlockCard").setAttribute("aria-checked", state.quicBlock ? "true" : "false");
  if ($("quicBlockLbl")) $("quicBlockLbl").textContent = state.quicBlock ? "Вкл (мгновенный переход в TCP через REJECT)" : "Выкл (браузеры могут идти по UDP)";

  $("boot_none").classList.toggle("active", state.boot === "none");
  $("boot_auto").classList.toggle("active", state.boot !== "none");

  const subPill = $("subStatusPill");
  if (subPill) {
    subPill.textContent = state.subUrl ? "Задана" : "Не задана";
    subPill.className = "badge " + (state.subUrl ? "badge-ok" : "badge-muted");
  }

  const subInput = $("subUrl");
  if (subInput && document.activeElement !== subInput && !subInput.dataset.dirty) {
    subInput.value = state.subUrl;
  }
  const subUaSel = $("subUa");
  if (subUaSel && document.activeElement !== subUaSel) {
    const known = Array.from(subUaSel.options).some((o) => o.value === state.subUa);
    if (!known && state.subUa) {
      const opt = document.createElement("option");
      opt.value = state.subUa;
      opt.textContent = state.subUa;
      subUaSel.appendChild(opt);
    }
    subUaSel.value = state.subUa || "default";
  }

  const lpBadge = $("lpBadge");
  if (lpBadge) {
    lpBadge.textContent = state.lpOn ? "Вкл" : "Выкл";
    lpBadge.className = "badge " + (state.lpOn ? "badge-ok" : "badge-muted");
  }
  const afArr = state.afList ? state.afList.split(",").map((s) => s.trim()).filter(Boolean) : [];
  const afBadge = $("afBadge");
  if (afBadge) {
    if (state.afMode === "exclude" && afArr.length > 0) {
      afBadge.textContent = "-" + afArr.length;
      afBadge.className = "badge badge-ok";
    } else if (state.afMode === "include" && afArr.length > 0) {
      afBadge.textContent = "+" + afArr.length;
      afBadge.className = "badge badge-ok";
    } else {
      afBadge.textContent = "Выкл";
      afBadge.className = "badge badge-muted";
    }
  }
  const subApps = $("sub-apps");
  if (subApps && !subApps.dataset.dirty) {
    state.afDraftMode = state.afMode;
    state.afDraftSet = new Set(afArr);
    syncAfControls();
  }
  const lpCard = $("lpCard");
  if (lpCard && !lpCard.dataset.dirty) {
    lpCard.setAttribute("aria-checked", state.lpOn ? "true" : "false");
    $("lpLbl").textContent = state.lpOn ? `Активен (${state.lpAddr})` : "Выключен (прямой выход нод)";
  }
  if ($("lpAddr") && document.activeElement !== $("lpAddr") && !$("lpAddr").dataset.dirty) $("lpAddr").value = state.lpAddr;
  if ($("lpPkg") && !$("lpPkg").dataset.dirty) { $("lpPkg").value = state.lpPkg; renderLpAppPreview(); }
  if ($("lpUser") && document.activeElement !== $("lpUser") && !$("lpUser").dataset.dirty) $("lpUser").value = state.lpUser;
  if ($("lpPass") && document.activeElement !== $("lpPass") && !$("lpPass").dataset.dirty) $("lpPass").value = state.lpPass;

  const nBadge = $("nodesCntBadge");
  if (nBadge) {
    nBadge.textContent = String(state.nodesCnt);
    nBadge.className = "badge " + (state.nodesCnt > 0 ? "badge-ok" : "badge-muted");
  }

  state.presets = presets;
  fillSelect("wifiPreset", presets, state.wifiPreset);
  fillSelect("mobPreset", presets, state.mobPreset);
  state.customPresets = customPresets;
  renderCustomPresets(customPresets);
  renderFavPresets(presets, state.preset || "");

  if (kv.TEST_STATE === "RUNNING") {
    renderTop3(testLog, state.preset);
    if (!state.testing) {
      state.testing = true;
      setBusy(true, true);
      setOut(testLog || "Тест выполняется...");
      scheduleTestPoll();
    }
  } else {
    renderTop3(testLog, state.preset);
  }

  if (state.tab === "diagnostics" || state.tab === "network") pollMihomoApi();
}

function setBentoState(id, st) {
  const el = $(id);
  const tile = el && el.closest(".bento-tile");
  if (tile) tile.dataset.state = st;
}

let apiPollInFlight = false;

function yieldToPaint() {
  if (document.hidden || typeof requestAnimationFrame !== "function") {
    return new Promise((r) => setTimeout(r, 0));
  }
  return new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
}

async function pollMihomoApi() {
  if (!state.running) {
    $("monApi").textContent = "Выкл";
    $("monConns").textContent = "—";
    setBentoState("monApi", "off");
    setBentoState("monConns", "off");
    updateSubInfoUI(null);
    return;
  }
  if (apiPollInFlight) return;
  apiPollInFlight = true;
  const ctrl = new AbortController();
  const tid = setTimeout(() => ctrl.abort(), 1500);
  try {
    const [verRes, connRes, subRes] = await Promise.all([
      fetch(`${MH_API}/version`, { signal: ctrl.signal }).catch(() => null),
      fetch(`${MH_API}/connections`, { signal: ctrl.signal }).catch(() => null),
      state.subUrl ? fetch(`${MH_API}/providers/proxies/main-sub`, { signal: ctrl.signal }).catch(() => null) : Promise.resolve(null)
    ]);

    if (verRes?.ok) {
      try {
        const v = await verRes.json();
        if (v && typeof v === "object" && (typeof v.version === "string" || v.meta === true)) {
          $("monApi").textContent = v.version ? String(v.version) : "OK";
          setBentoState("monApi", "ok");
        } else {
          $("monApi").textContent = "Недоступно";
          setBentoState("monApi", "err");
        }
      } catch (_) {
        $("monApi").textContent = "Недоступно";
        setBentoState("monApi", "err");
      }
    } else {
      $("monApi").textContent = "Недоступно";
      setBentoState("monApi", "err");
    }

    if (connRes?.ok) {
      try {
        const c = await connRes.json();
        const cnt = Array.isArray(c.connections) ? c.connections.length : 0;
        $("monConns").textContent = String(cnt);
        setBentoState("monConns", "ok");
      } catch (_) {
        $("monConns").textContent = "—";
        setBentoState("monConns", "err");
      }
    } else {
      $("monConns").textContent = "—";
      setBentoState("monConns", "warn");
    }

    updateSubInfoUI(subRes);
  } catch (_) {
    $("monApi").textContent = "Недоступно";
    $("monConns").textContent = "—";
    setBentoState("monApi", "err");
    setBentoState("monConns", "err");
    updateSubInfoUI(null);
  } finally {
    clearTimeout(tid);
    apiPollInFlight = false;
  }
}

function fmtSubBytes(bytes) {
  const b = Number(bytes) || 0;
  if (b >= 1073741824) return (b / 1073741824).toFixed(1) + " ГБ";
  if (b >= 1048576) return (b / 1048576).toFixed(0) + " МБ";
  return Math.round(b / 1024) + " КБ";
}

function updateSubInfoUI(subRes) {
  const box = $("subInfoBox");
  if (!box) return;
  if (!subRes || !subRes.ok || !state.subUrl) {
    box.hidden = true;
    return;
  }
  subRes.json().then((d) => {
    const info = d && d.subscriptionInfo;
    if (!info || typeof info !== "object") {
      box.hidden = true;
      return;
    }
    const used = (Number(info.Upload) || 0) + (Number(info.Download) || 0);
    const total = Number(info.Total) || 0;
    const expire = Number(info.Expire) || 0;
    const trafficEl = $("subInfoTraffic");
    const expireEl = $("subInfoExpire");
    const barWrap = $("subInfoBarWrap");
    const bar = $("subInfoBar");
    const updEl = $("subInfoUpdated");

    if (trafficEl) {
      trafficEl.textContent = total > 0
        ? `${fmtSubBytes(used)} / ${fmtSubBytes(total)}`
        : `${fmtSubBytes(used)} · Безлимит`;
    }
    if (barWrap && bar) {
      if (total > 0) {
        const pct = Math.min(100, Math.max(0, (used / total) * 100));
        bar.style.width = pct.toFixed(1) + "%";
        bar.style.background = pct >= 90 ? "var(--err,#ff5c72)" : pct >= 75 ? "var(--warn,#f5b942)" : "var(--accent,#6c8cff)";
        barWrap.hidden = false;
      } else {
        barWrap.hidden = true;
      }
    }
    if (expireEl) {
      if (expire > 0) {
        const dt = new Date(expire * 1000);
        const daysLeft = Math.ceil((dt.getTime() - Date.now()) / 86400000);
        const dateStr = dt.toLocaleDateString("ru-RU", { day: "2-digit", month: "2-digit", year: "numeric" });
        expireEl.textContent = daysLeft >= 0 ? `до ${dateStr} (${daysLeft} дн.)` : `истекла ${dateStr}`;
        expireEl.className = "badge " + (daysLeft < 0 ? "badge-err" : daysLeft <= 7 ? "badge-warn" : "badge-ok");
      } else {
        expireEl.textContent = "Бессрочно";
        expireEl.className = "badge badge-muted";
      }
    }
    if (updEl) {
      if (d.updatedAt) {
        const ud = new Date(d.updatedAt);
        updEl.textContent = isNaN(ud.getTime()) ? "" : `Обновлено: ${ud.toLocaleString("ru-RU", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" })}`;
      } else {
        updEl.textContent = "";
      }
    }
    box.hidden = false;
  }).catch(() => {
    box.hidden = true;
  });
}

function getActionLabel(arg) {
  if (arg === "start") return "Запускаю Mihomo + Zapret2...";
  if (arg === "stop") return "Останавливаю службы и очищаю правила...";
  if (arg === "reload-sub") return "Обновляю узлы подписки...";
  if (arg === "open-ui") return "Открываю веб-интерфейс Mihomo...";
  if (arg === "diag") return "Выполняю полную диагностику...";
  if (arg.startsWith("sub")) return "Сохраняю подписку...";
  if (arg.startsWith("local-proxy")) return "Применяю локальный мост...";
  if (arg.startsWith("app-filter")) return "Применяю фильтр приложений...";
  if (arg === "fix-private-dns") return "Отключаю Частный DNS...";
  if (arg === "net-reset") return "Сбрасываю правила сети...";
  if (arg.startsWith("preset") || arg.startsWith("netpreset") || arg.startsWith("voice-udp") || arg.startsWith("quic-block")) return "Применяю настройки Zapret2...";
  return `Выполняю: ${arg}...`;
}

async function runAct(arg, timeoutMs = 45000, btnEl = null, phase = "restarting", allowDuringTest = false) {
  if (btnEl && btnEl.classList.contains("loading")) return false;
  if (state.busy && !(allowDuringTest && state.testing)) return false;
  vib();
  state.phase = phase;
  renderStatusBadge();
  setBusy(true, allowDuringTest && state.testing);
  syncActionButtons();
  if (btnEl) btnEl.classList.add("loading");

  const label = getActionLabel(arg);
  showToast(label, "work");
  setOut(label);

  await yieldToPaint();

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
    showToast(summary, ok ? "ok" : "err");
    await refresh();
  } finally {
    if (btnEl) btnEl.classList.remove("loading");
    setBusy(state.testing, state.testing);
  }
  return ok;
}

const toggleInFlight = new Set();

async function runToggleOptimistic(key, arg, applyFn, rollbackFn, el = null, timeoutMs = 20000) {
  if (state.busy || toggleInFlight.has(key)) return false;
  vib();
  toggleInFlight.add(key);
  applyFn();
  if (el) el.setAttribute("aria-busy", "true");

  // Yield to paint so the visual toggle renders on the next frame before IPC exec
  await yieldToPaint();

  try {
    const res = await ksuExec(`${ACT} ${arg}`, timeoutMs);
    if (res.errno !== 0) {
      rollbackFn();
      const errTxt = (res.stdout + "\n" + res.stderr).trim() || "Ошибка сохранения";
      showToast(errTxt, "err");
      return false;
    }
    const outTxt = (res.stdout || "").trim().split("\n").filter(Boolean).pop() || "Готово.";
    showToast(outTxt, "ok");
    return true;
  } catch (_) {
    rollbackFn();
    showToast("Ошибка выполнения команды.", "err");
    return false;
  } finally {
    toggleInFlight.delete(key);
    if (el) el.removeAttribute("aria-busy");
  }
}

function renderDiagSummary(text) {
  const box = $("diagSummary");
  if (!box) return;
  box.textContent = "";
  const lines = text.split("\n");
  const errs = lines.filter((l) => /\[ERR\]|error|fatal|failed|Permission denied/i.test(l));
  const warns = lines.filter((l) => /\[WARN\]|warn/i.test(l));
  const hasRule5000 = /(8990|8991|8992|5000):/.test(text);
  const hasMangle = /ZAPRET2_POST|NFQUEUE/.test(text);

  const mkItem = (cls, title, desc) => {
    const d = document.createElement("div");
    d.className = `diag-item ${cls}`;
    const t = document.createElement("div");
    t.className = "diag-title";
    t.textContent = title;
    const s = document.createElement("div");
    s.className = "diag-desc";
    s.textContent = desc;
    d.append(t, s);
    return d;
  };

  box.appendChild(mkItem(
    errs.length ? "err" : "ok",
    errs.length ? `Критические ошибки: ${errs.length}` : "Критических ошибок нет",
    errs.length ? errs.slice(0, 3).join(" | ") : "Основные компоненты работают штатно."
  ));
  if (warns.length) {
    box.appendChild(mkItem("warn", `Предупреждения: ${warns.length}`, warns.slice(0, 3).join(" | ")));
  }
  box.appendChild(mkItem(
    hasRule5000 && hasMangle ? "ok" : "warn",
    "Маршрутизация и NFQUEUE",
    `ip rule: ${hasRule5000 ? "OK" : "Нет"} • ZAPRET2_POST: ${hasMangle ? "OK" : "Нет"}`
  ));
  const probeLine = lines.find((l) => /^NET_PROBE:\s*/.test(l));
  if (probeLine) {
    const raw = probeLine.replace(/^NET_PROBE:\s*/, "");
    const parts = raw.split("|").map((s) => s.trim());
    const code = parts[0] || "";
    const isRaw = parts.some((p) => p === "MODE=ISP_RAW");
    const msg = parts.slice(1).filter((p) => !/^MODE=/.test(p)).join(" • ");
    const titles = {
      OK: "ГОРИЗОНТ ЧИСТ",
      TSPU_16KB: "РЕЖЕТ 16 КБ",
      WHITELIST: "ПОЖИЛИ И ХВАТИТ",
      OFFLINE: "ТИШИНА В ЭФИРЕ",
      PARTIAL: "НЕСТАНДАРТНЫЙ ОТВЕТ",
    };
    const cls = code === "OK" ? "ok" : ((code === "OFFLINE" || code === "WHITELIST") ? "err" : "warn");
    const modeTag = isRaw ? " (провайдер напрямую)" : "";
    box.appendChild(mkItem(cls, `${titles[code] || `Зонд ТСПУ (${code || "—"})`}${modeTag}`, msg));
  }
  const dnsLine = lines.find((l) => /^NET_DNS:\s*/.test(l));
  if (dnsLine) {
    const raw = dnsLine.replace(/^NET_DNS:\s*/, "");
    const dohOk = /DOH=200/.test(raw);
    const sysOk = /SYS=(200|204|301|302)/.test(raw);
    box.appendChild(mkItem(dohOk || sysOk ? "ok" : "err", "DNS и DoH", raw.replace(/\s*\|\s*/g, " • ")));
  }
  const svcLine = lines.find((l) => /^NET_SVC:\s*/.test(l));
  if (svcLine) {
    const raw = svcLine.replace(/^NET_SVC:\s*/, "");
    const allFail = /DC=000/.test(raw) && /YT=000/.test(raw) && /TG=000/.test(raw);
    const allOk = !/=000/.test(raw);
    box.appendChild(mkItem(allOk ? "ok" : (allFail ? "err" : "warn"), "Ключевые сервисы (DC / YT / TG)", raw.replace(/\s*\|\s*/g, " • ")));
  }
  const engLine = lines.find((l) => /^NET_ENG:\s*/.test(l));
  if (engLine) {
    const raw = engLine.replace(/^NET_ENG:\s*/, "");
    box.appendChild(mkItem("ok", "Активные движки и нода", raw.replace(/\s*\|\s*/g, " • ")));
  }
}

async function startBgUpdate(flag, btnEl = null) {
  if (state.busy || state.testing) return;
  vib();
  if (updTimer) { clearTimeout(updTimer); updTimer = null; }
  setBusy(true);
  if (btnEl) btnEl.classList.add("loading");

  const label = flag === "--check" ? "Проверяю обновления..." : "Скачиваю обновления...";
  showToast(label, "work");
  setOut(label);

  await yieldToPaint();

  const res = await ksuExec(`${ACT} update-bg ${flag}`.trim(), 15000);
  if (res.errno !== 0) {
    if (btnEl) btnEl.classList.remove("loading");
    setBusy(false);
    setOut((res.stdout + "\n" + res.stderr).trim() || "Ошибка запуска");
    showToast("Не удалось запустить обновление.", "err");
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
      showToast(st.stderr || "Ошибка статуса обновления.", "err");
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
      showToast(hasErr ? "Ошибка обновления (см. Система → Консоль)." : "Обновление завершено.", hasErr ? "err" : "ok");
    }
  };
  updTimer = setTimeout(pollUpd, 800);
}

let logsInFlight = false;

async function fetchLogs() {
  const box = $("logsBox");
  const btn = $("fetchLogsBtn");
  if (!box || logsInFlight) return;
  logsInFlight = true;
  if (btn) { btn.disabled = true; btn.classList.add("loading"); }
  box.textContent = "Загружаю журналы...";
  await yieldToPaint();
  try {
    const res = await ksuExec(`${ACT} logs-tail`, 15000);
    box.textContent = (res.errno === 0 && res.stdout) ? res.stdout : (res.stderr || "Не удалось прочитать журналы.");
  } finally {
    logsInFlight = false;
    if (btn) { btn.disabled = false; btn.classList.remove("loading"); }
  }
}

function switchTab(tab) {
  state.tab = tab;
  try { localStorage.setItem("nb_tab", tab); } catch (_) {}
  document.querySelectorAll(".panel").forEach((p) => p.classList.toggle("active", p.id === `tab-${tab}`));
  document.querySelectorAll(".nav-btn").forEach((b) => {
    const active = b.dataset.tab === tab;
    b.classList.toggle("active", active);
    b.setAttribute("aria-selected", active ? "true" : "false");
  });
  if (tab === "diagnostics" || tab === "network") pollMihomoApi();
  if (tab === "network") window.NetBypassDashboard?.onSubtab?.(state.subtab);
  else window.DashAnalyzer?.pauseIfHidden?.();
}



function confirmTap(btn, origText) {
  if (!btn) return true;
  if (btn.dataset.armed === "1") {
    clearTimeout(Number(btn.dataset.armTimer || 0));
    delete btn.dataset.armed;
    btn.textContent = origText;
    return true;
  }
  btn.dataset.armed = "1";
  btn.textContent = "Точно?";
  btn.dataset.armTimer = String(setTimeout(() => {
    delete btn.dataset.armed;
    btn.textContent = origText;
  }, 3000));
  return false;
}

function switchSubtab(subtab) {
  state.subtab = subtab;
  try { localStorage.setItem("nb_subtab", subtab); } catch (_) {}
  document.querySelectorAll("#tab-network .subtab").forEach((b) => b.classList.toggle("active", b.dataset.subtab === subtab));
  document.querySelectorAll("#tab-network .subpanel").forEach((p) => p.classList.toggle("active", p.id === `sub-${subtab}`));
  if (subtab === "apps" && !state.afAppsLoaded && !state.afAppsLoading) {
    loadInstalledApps(false);
  } else if (subtab === "nodes" && state.running) {
    pollMihomoApi();
  }
  if (window.NetBypassDashboard?.onSubtab) window.NetBypassDashboard.onSubtab(subtab);
}

function setConsoleView(mode) {
  state.consoleMode = mode;
  $("viewOutBtn").classList.toggle("active", mode === "out");
  $("viewLogsBtn").classList.toggle("active", mode === "logs");
  $("out").hidden = mode !== "out";
  $("logsBox").hidden = mode !== "logs";
  if (mode === "logs" && $("logsBox").textContent.startsWith("Нажмите")) {
    fetchLogs();
  }
}

async function copyText(text) {
  if (!text) return false;
  try {
    if (navigator.clipboard?.writeText) {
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
  ta.remove();
  return ok;
}

function applyTheme(theme) {
  document.documentElement.dataset.theme = theme;
  try { localStorage.setItem("nb_theme", theme); } catch (_) {}
}

function bindEvents() {
  document.querySelectorAll(".nav-btn").forEach((b) => {
    b.addEventListener("click", () => switchTab(b.dataset.tab));
  });
  document.querySelectorAll("#tab-network .subtab").forEach((b) => {
    b.addEventListener("click", () => switchSubtab(b.dataset.subtab));
  });

  $("themeBtn").addEventListener("click", () => {
    const cur = document.documentElement.dataset.theme === "light" ? "light" : "dark";
    applyTheme(cur === "dark" ? "light" : "dark");
  });

  $("toastClose").addEventListener("click", () => showToast(""));
  $("refreshBtn").addEventListener("click", () => refresh());
  $("monRefreshBtn").addEventListener("click", () => { refresh(); pollMihomoApi(); });

  $("btn_primary").addEventListener("click", (e) => {
    if (state.running) runAct("stop", 30000, e.currentTarget, "stopping");
    else runAct("start", 45000, e.currentTarget, "starting");
  });
  $("btn_restart").addEventListener("click", (e) => runAct("start", 45000, e.currentTarget, "restarting"));
  $("reloadSubBtn").addEventListener("click", (e) => runAct("reload-sub", 30000, e.currentTarget));
  $("openUiBtn").addEventListener("click", () => {
    vib();
    if (window.NetBypassDashboard?.openGroups) window.NetBypassDashboard.openGroups();
  });

  const syncBootUi = () => {
    $("boot_none").classList.toggle("active", state.boot === "none");
    $("boot_auto").classList.toggle("active", state.boot !== "none");
  };
  const setBootOptimistic = (next) => {
    const prev = state.boot;
    if (prev === next) return;
    runToggleOptimistic(
      "boot",
      `boot ${next}`,
      () => { state.boot = next; syncBootUi(); },
      () => { state.boot = prev; syncBootUi(); },
      $("bootTile"),
      20000
    );
  };
  const toggleWd = () => {
    const prev = state.wd;
    const next = !prev;
    runToggleOptimistic(
      "wd",
      `watchdog ${next ? 1 : 0}`,
      () => { state.wd = next; $("wdCard").setAttribute("aria-checked", next ? "true" : "false"); },
      () => { state.wd = prev; $("wdCard").setAttribute("aria-checked", prev ? "true" : "false"); },
      $("wdCard"),
      20000
    );
  };
  const toggleAutoNet = () => {
    const prev = state.autoNet;
    const next = !prev;
    runToggleOptimistic(
      "autonet",
      `autonet ${next ? 1 : 0}`,
      () => { state.autoNet = next; $("autoNetCard").setAttribute("aria-checked", next ? "true" : "false"); },
      () => { state.autoNet = prev; $("autoNetCard").setAttribute("aria-checked", prev ? "true" : "false"); },
      $("autoNetCard"),
      20000
    );
  };
  const toggleZ2 = () => { if (!state.busy) runAct(`z2-enabled ${state.z2Enabled ? 0 : 1}`, 30000); };
  const toggleVoiceUdp = () => {
    const prev = state.voiceUdp;
    const next = !prev;
    const syncV = (v) => {
      state.voiceUdp = v;
      $("voiceUdpCard").setAttribute("aria-checked", v ? "true" : "false");
      $("voiceUdpLbl").textContent = v ? "Вкл (3478-3481, 5349, 19294-19344, 50000-65535)" : "Выкл (только порт 443)";
    };
    runToggleOptimistic("voice", `voice-udp ${next ? 1 : 0}`, () => syncV(next), () => syncV(prev), $("voiceUdpCard"), 30000);
  };
  const toggleQuicBlock = () => {
    const prev = state.quicBlock;
    const next = !prev;
    const syncQ = (v) => {
      state.quicBlock = v;
      if ($("quicBlockCard")) $("quicBlockCard").setAttribute("aria-checked", v ? "true" : "false");
      if ($("quicBlockLbl")) $("quicBlockLbl").textContent = v ? "Вкл (мгновенный переход в TCP через REJECT)" : "Выкл (браузеры могут идти по UDP)";
    };
    runToggleOptimistic("quic", `quic-block ${next ? 1 : 0}`, () => syncQ(next), () => syncQ(prev), $("quicBlockCard"), 30000);
  };

  $("wdCard").addEventListener("click", toggleWd);
  $("wdCard").addEventListener("keydown", (e) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); toggleWd(); } });
  $("autoNetCard").addEventListener("click", toggleAutoNet);
  $("autoNetCard").addEventListener("keydown", (e) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); toggleAutoNet(); } });
  $("z2EnabledCard").addEventListener("click", toggleZ2);
  $("z2EnabledCard").addEventListener("keydown", (e) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); toggleZ2(); } });
  $("voiceUdpCard").addEventListener("click", toggleVoiceUdp);
  $("voiceUdpCard").addEventListener("keydown", (e) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); toggleVoiceUdp(); } });
  if ($("quicBlockCard")) {
    $("quicBlockCard").addEventListener("click", toggleQuicBlock);
    $("quicBlockCard").addEventListener("keydown", (e) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); toggleQuicBlock(); } });
  }

  $("boot_none").addEventListener("click", (e) => { e.stopPropagation(); setBootOptimistic("none"); });
  $("boot_auto").addEventListener("click", (e) => { e.stopPropagation(); setBootOptimistic("auto"); });
  const bootTile = $("bootTile");
  if (bootTile) {
    bootTile.addEventListener("click", (e) => {
      if (e.target.closest(".qt-boot-btn")) return;
      setBootOptimistic(state.boot === "none" ? "auto" : "none");
    });
    bootTile.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        setBootOptimistic(state.boot === "none" ? "auto" : "none");
      }
    });
  }

  $("updCheckBtn").addEventListener("click", (e) => startBgUpdate("--check", e.currentTarget));
  $("updModBtn").addEventListener("click", (e) => startBgUpdate("--module", e.currentTarget));
  $("updAllBtn").addEventListener("click", (e) => startBgUpdate("", e.currentTarget));

  
  if ($("openCustomPresetBtn")) {
    $("openCustomPresetBtn").addEventListener("click", () => openCustomPresetModal());
  }
  if ($("cpCloseBtn")) {
    $("cpCloseBtn").addEventListener("click", () => { $("customPresetModal").hidden = true; });
  }
  if ($("customPresetModal")) {
    $("customPresetModal").addEventListener("click", (e) => {
      if (e.target === $("customPresetModal")) $("customPresetModal").hidden = true;
    });
  }
  if ($("cpValidateBtn")) {
    $("cpValidateBtn").addEventListener("click", async (e) => {
      const body = ($("cpBody").value || "").trim();
      if (!body) { showToast("Введите аргументы стратегии.", "err"); return; }
      const b64 = toBase64(body + "\n");
      const btn = e.currentTarget;
      btn.classList.add("loading");
      const res = await ksuExec(`${ACT} preset-validate '${escSh(b64)}'`, 15000);
      btn.classList.remove("loading");
      const out = (res.stdout + "\n" + res.stderr).trim();
      $("cpValStatus").textContent = out || (res.errno === 0 ? "OK" : "Ошибка проверки");
      $("cpValStatus").className = "hint mt-8 " + (res.errno === 0 ? "text-ok" : "text-err");
    });
  }
  if ($("cpSaveBtn")) {
    $("cpSaveBtn").addEventListener("click", async (e) => {
      const name = ($("cpName").value || "").trim();
      const body = ($("cpBody").value || "").trim();
      if (!name) { showToast("Укажите название файла.", "err"); return; }
      if (!body) { showToast("Введите аргументы стратегии.", "err"); return; }
      const b64 = toBase64(body + "\n");
      const ok = await runAct(`preset-save '${escSh(name)}' '${escSh(b64)}'`, 20000, e.currentTarget, "idle");
      if (ok) $("customPresetModal").hidden = true;
    });
  }

  $("saveNetPresetsBtn").addEventListener("click", (e) => {
    const w = $("wifiPreset").value, m = $("mobPreset").value;
    if (!w || !m) { showToast("Выберите оба профиля.", "err"); return; }
    runAct(`netpreset-both '${escSh(w)}' '${escSh(m)}'`, 45000, e.currentTarget, "restarting");
  });

  $("subUrl").addEventListener("input", (e) => { e.target.dataset.dirty = "1"; });
  if ($("fixPdnsBtn")) {
    $("fixPdnsBtn").addEventListener("click", (e) => runAct("fix-private-dns", 15000, e.currentTarget, "idle"));
  }
  if ($("obAddSubBtn")) {
    $("obAddSubBtn").addEventListener("click", () => { switchTab("network"); switchSubtab("nodes"); });
  }
  if ($("obTestDpiBtn")) {
    $("obTestDpiBtn").addEventListener("click", () => { switchTab("network"); switchSubtab("dpi"); });
  }
  if ($("netResetBtn")) {
    $("netResetBtn").addEventListener("click", (e) => {
      if (!confirmTap(e.currentTarget, "Сброс сети")) return;
      runAct("net-reset", 30000, e.currentTarget, "idle");
    });
  }
  $("clearSubBtn").addEventListener("click", (e) => {
    if (!confirmTap(e.currentTarget, "Очистить")) return;
    $("subUrl").value = "";
    delete $("subUrl").dataset.dirty;
    runAct("sub-clear", 60000, e.currentTarget, "restarting");
  });
  $("subUa").addEventListener("change", async (e) => {
    const ua = e.target.value || "default";
    await runAct(`sub-ua '${escSh(ua)}'`, 60000, e.target, "restarting");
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
      showToast("Ссылка должна начинаться с http:// или https://", "err");
      return;
    }
    const ok = await runAct(`sub '${escSh(u)}'`, 60000, e.currentTarget, "restarting");
    if (ok) delete s.dataset.dirty;
  });

  const lpCard = $("lpCard");
  const toggleLp = () => {
    const next = lpCard.getAttribute("aria-checked") === "true" ? 0 : 1;
    lpCard.setAttribute("aria-checked", next ? "true" : "false");
    lpCard.dataset.dirty = "1";
    $("lpLbl").textContent = next ? `Включён (${$("lpAddr").value.trim() || "127.0.0.1:1080"})` : "Выключен (прямой выход нод)";
  };
  lpCard.addEventListener("click", toggleLp);
  lpCard.addEventListener("keydown", (e) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); toggleLp(); } });

  const lpModal = $("lpPickerModal");
  const setLpPkgVal = (pkg) => {
    $("lpPkg").value = pkg || "";
    $("lpPkg").dataset.dirty = "1";
    renderLpAppPreview();
  };
  const closeLpPicker = () => { if (lpModal) lpModal.hidden = true; };
  if ($("lpAppBtn") && lpModal) {
    $("lpAppBtn").addEventListener("click", () => {
      vib();
      if ($("lpManualPkg")) $("lpManualPkg").value = $("lpPkg").value || "";
      lpModal.hidden = false;
      if (!state.afAppsLoaded) loadInstalledApps(false);
      else renderLpPickerList();
    });
    $("lpPickerCloseBtn").addEventListener("click", closeLpPicker);
    lpModal.addEventListener("click", (e) => { if (e.target === lpModal) closeLpPicker(); });
    $("lpPickerSearch").addEventListener("input", () => {
      state.lpPickerSearch = $("lpPickerSearch").value || "";
      renderLpPickerList();
    });
    $("lpPickerReloadBtn").addEventListener("click", () => { vib(); loadInstalledApps(true); });
    $("lpPickerCatSeg").addEventListener("click", (e) => {
      const btn = e.target.closest(".seg-btn");
      if (!btn || !btn.dataset.lpCat) return;
      vib();
      state.lpPickerCat = btn.dataset.lpCat;
      $("lpPickerCatSeg").querySelectorAll(".seg-btn").forEach((b) => b.classList.toggle("active", b === btn));
      renderLpPickerList();
    });
    $("lpPickerList").addEventListener("click", (e) => {
      const row = e.target.closest(".app-row");
      if (!row || !row.dataset.pkg) return;
      vib();
      setLpPkgVal(row.dataset.pkg);
      closeLpPicker();
      showToast("Приложение выбрано. Нажмите «Применить мост».", "ok");
    });
    $("lpManualApplyBtn").addEventListener("click", () => {
      const val = ($("lpManualPkg").value || "").trim();
      if (val && /[^A-Za-z0-9._,]/.test(val)) {
        showToast("Некорректное имя пакета", "err");
        return;
      }
      setLpPkgVal(val);
      closeLpPicker();
    });
  }
  if ($("lpPkgClearBtn")) {
    $("lpPkgClearBtn").addEventListener("click", () => {
      vib();
      setLpPkgVal("");
    });
  }

  ["lpAddr", "lpPkg", "lpUser", "lpPass"].forEach((id) => {
    $(id).addEventListener("input", (e) => { e.target.dataset.dirty = "1"; });
  });

  const afModeSeg = $("afModeSeg");
  if (afModeSeg) {
    afModeSeg.addEventListener("click", (e) => {
      const btn = e.target.closest(".seg-btn");
      if (!btn || !btn.dataset.afMode) return;
      vib();
      state.afDraftMode = btn.dataset.afMode;
      if ($("sub-apps")) $("sub-apps").dataset.dirty = "1";
      syncAfControls();
    });
  }
  const afFilterSeg = $("afFilterSeg");
  if (afFilterSeg) {
    afFilterSeg.addEventListener("click", (e) => {
      const btn = e.target.closest(".seg-btn");
      if (!btn || !btn.dataset.afCat) return;
      vib();
      state.afCat = btn.dataset.afCat;
      afFilterSeg.querySelectorAll(".seg-btn").forEach((b) => b.classList.toggle("active", b === btn));
      renderAppList();
    });
  }
  const afSearch = $("afSearch");
  if (afSearch) {
    afSearch.addEventListener("input", () => {
      state.afSearch = afSearch.value || "";
      renderAppList();
    });
  }
  if ($("afReloadBtn")) {
    $("afReloadBtn").addEventListener("click", () => { vib(); loadInstalledApps(true); });
  }
  if ($("afList")) {
    $("afList").addEventListener("click", (e) => {
      const row = e.target.closest(".app-row");
      if (!row || !row.dataset.pkg) return;
      vib();
      const pkg = row.dataset.pkg;
      if (state.afDraftSet.has(pkg)) state.afDraftSet.delete(pkg);
      else state.afDraftSet.add(pkg);
      if ($("sub-apps")) $("sub-apps").dataset.dirty = "1";
      const isSel = state.afDraftSet.has(pkg);
      row.classList.toggle("selected", isSel);
      row.setAttribute("aria-checked", isSel ? "true" : "false");
      const cntBadge = $("afCountBadge");
      if (cntBadge) {
        cntBadge.textContent = String(state.afDraftSet.size);
        cntBadge.className = "badge " + (state.afDraftSet.size > 0 ? "badge-ok" : "badge-muted");
      }
    });
  }
  if ($("afClearBtn")) {
    $("afClearBtn").addEventListener("click", () => {
      vib();
      state.afDraftSet.clear();
      if ($("sub-apps")) $("sub-apps").dataset.dirty = "1";
      syncAfControls();
    });
  }
  if ($("applyAfBtn")) {
    $("applyAfBtn").addEventListener("click", async (e) => {
      const mode = state.afDraftMode || "off";
      const list = Array.from(state.afDraftSet).join(",");
      if (mode === "include" && !list) {
        showToast("Выберите хотя бы одно приложение", "err");
        return;
      }
      const ok = await runAct(`app-filter ${mode} '${escSh(list)}'`, 60000, e.currentTarget, "restarting", true);
      if (ok && $("sub-apps")) delete $("sub-apps").dataset.dirty;
    });
  }

  const checkLpBtn = $("checkLpBtn");
  if (checkLpBtn) {
    checkLpBtn.addEventListener("click", async () => {
      const addr = ($("lpAddr") ? $("lpAddr").value : "").trim() || "127.0.0.1:1080";
      await runAct(`bridge-check '${escSh(addr)}'`, 8000, checkLpBtn);
    });
  }

  $("saveLpBtn").addEventListener("click", async (e) => {
    const en = lpCard.getAttribute("aria-checked") === "true" ? 1 : 0;
    const addr = $("lpAddr").value.trim() || "127.0.0.1:1080";
    const pkg = $("lpPkg").value.trim();
    const user = $("lpUser").value.trim();
    const pass = $("lpPass").value;
    if (!/^[^\s:]+:\d+$/.test(addr)) { showToast("Адрес должен быть в формате host:port", "err"); return; }
    if (pkg && /[^A-Za-z0-9._,]/.test(pkg)) { showToast("Некорректные символы в списке пакетов", "err"); return; }
    const ok = await runAct(`local-proxy ${en} '${escSh(addr)}' '${escSh(pkg)}' '${escSh(user)}' '${escSh(pass)}'`, 60000, e.currentTarget, "restarting");
    if (ok) {
      delete lpCard.dataset.dirty;
      ["lpAddr", "lpPkg", "lpUser", "lpPass"].forEach((id) => delete $(id).dataset.dirty);
    }
  });

  $("loadNodesBtn").addEventListener("click", async () => {
    const res = await ksuExec(`${ACT} nodes-read`);
    if (res.errno === 0) {
      $("customNodesBody").value = (res.stdout || "").trim();
      showToast("Узлы загружены в редактор.", "ok");
    }
  });

  const tryConvertNodesEditor = () => {
    const raw = $("customNodesBody").value.trim();
    if (!raw.startsWith("{") && !raw.startsWith("[")) return false;
    const uris = convertXrayJsonToUris(raw);
    if (!uris || !uris.length) {
      showToast("Не найдено поддерживаемых узлов в JSON.", "err");
      return true;
    }
    $("customNodesBody").value = uris.join("\n");
    showToast(`Импортировано узлов из JSON: ${uris.length}`, "ok");
    return true;
  };

  $("importJsonBtn").addEventListener("click", () => {
    const raw = $("customNodesBody").value.trim();
    if (!raw) { showToast("Сначала вставьте Xray JSON в поле ниже.", "err"); return; }
    if (!tryConvertNodesEditor()) showToast("Текст не похож на Xray JSON ({ ... }).", "err");
  });

  $("saveNodesBtn").addEventListener("click", async (e) => {
    if ($("customNodesBody").value.trim().startsWith("{")) tryConvertNodesEditor();
    const raw = $("customNodesBody").value.trim();
    const lines = raw ? raw.split("\n").map((s) => s.trim()).filter((s) => s && !s.startsWith("#")) : [];
    const validRe = /^(vless|vmess|trojan|ss|ssr|hy2|hysteria2?|tuic|socks5|http|wireguard):\/\/\S+/i;
    const bad = lines.find((l) => !validRe.test(l));
    if (bad) { showToast(`Некорректная ссылка: ${bad.slice(0, 40)}`, "err"); return; }
    const b64 = lines.length ? toBase64(lines.join("\n") + "\n") : "";
    await runAct(`nodes-save '${b64}'`, 60000, e.currentTarget, "restarting");
  });

  $("clearNodesBtn").addEventListener("click", async (e) => {
    if (!confirmTap(e.currentTarget, "Удалить все")) return;
    const ok = await runAct("nodes-save ''", 60000, e.currentTarget, "restarting");
    if (ok) $("customNodesBody").value = "";
  });

  $("quickTestBtn").addEventListener("click", (e) => startBgTest("quick", e.currentTarget));
  $("allTestBtn").addEventListener("click", (e) => startBgTest("all", e.currentTarget));
  if ($("resumeTestBtn")) {
    $("resumeTestBtn").addEventListener("click", (e) => {
      const m = /\(all:/i.test(lastTestLogText || "") ? "all" : "quick";
      startBgTest(m, e.currentTarget, true);
    });
  }
  $("stopTestBtn").addEventListener("click", stopBgTest);
  $("copyTop3Btn").addEventListener("click", async () => {
    const ok = await copyText(lastTop3Text || $("out").textContent || "");
    showToast(ok ? "Скопировано в буфер." : "Не удалось скопировать.", ok ? "ok" : "err");
  });

  $("runDiagBtn").addEventListener("click", (e) => runAct("diag", 45000, e.currentTarget));
  if ($("runSpeedTestBtn")) {
    $("runSpeedTestBtn").addEventListener("click", async (e) => {
      const btn = e.currentTarget;
      const outEl = $("speedTestResult");
      btn.disabled = true;
      if (outEl) outEl.textContent = "Замеряю скорость (5 MB)...";
      try {
        const req = '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"nb_speed_test","arguments":{"bytes":5000000,"timeoutSec":25}}}';
        const res = await ksuExec(`printf '%s\\n' '${req}' | /data/adb/modules/netbypass_ksu/bin/netbypass-mcp`, 35000);
        const line = String(res.stdout || "").split(/\r?\n/).find((l) => l.trim().startsWith("{"));
        if (!line) throw new Error("netbypass-mcp не вернул ответ");
        const rpc = JSON.parse(line);
        const data = JSON.parse(rpc?.result?.content?.[0]?.text || "{}");
        if (!data.ok) throw new Error(data.error || `HTTP ${data.httpStatus || "ERR"}`);
        const msg = `${data.mbps} Мбит/с (${data.mBytesPerSec} МБ/с) · TTFB ${data.ttfbMs} мс · ${data.source}${data.activeRoute ? " · " + data.activeRoute : ""}`;
        if (outEl) outEl.textContent = msg;
        showToast(`${data.mbps} Мбит/с`, "ok");
      } catch (err) {
        if (outEl) outEl.textContent = `Ошибка замера: ${err?.message || err}`;
        showToast("Ошибка замера скорости", "err");
      } finally {
        btn.disabled = false;
      }
    });
  }
  async function applyBackupData(rawText) {
    let data;
    try {
      data = JSON.parse(rawText);
    } catch {
      showToast("Файл не является корректным JSON", "err");
      return;
    }
    if (!data || typeof data !== "object" || (!("subUrl" in data) && !("nodes" in data) && !("localProxy" in data) && !("appFilter" in data))) {
      showToast("Неверный формат резервной копии NetBypass", "err");
      return;
    }
    setBusy(true, "restarting");
    try {
      const lines = [];
      const cleanLine = (v) => String(v || "").replace(/[\r\n]+/g, " ").trim();
      if (data.customPresets && typeof data.customPresets === "object") {
        for (const [cname, cbody] of Object.entries(data.customPresets)) {
          if (typeof cbody === "string" && cbody.trim()) {
            lines.push(`CP_SAVE=${cleanLine(cname)}|${toBase64(cbody)}`);
          }
        }
      }
      if (data.subUa) lines.push(`SUB_UA=${cleanLine(data.subUa)}`);
      if (typeof data.subUrl === "string") lines.push(`SUB_URL=${cleanLine(data.subUrl)}`);
      if (typeof data.nodes === "string") {
        const nt = data.nodes.trim();
        lines.push(`NODES_B64=${nt ? toBase64(nt + "\n") : ""}`);
      }
      if (typeof data.customGroups === "string") {
        const cg = data.customGroups.trim();
        lines.push(`CUSTOM_GROUPS_B64=${cg ? toBase64(cg + "\n") : ""}`);
      }
      if (typeof data.customRules === "string") {
        const cr = data.customRules.trim();
        lines.push(`CUSTOM_RULES_B64=${cr ? toBase64(cr + "\n") : ""}`);
      }
      if (typeof data.appRules === "string") {
        const ar = data.appRules.trim();
        lines.push(`APP_RULES_B64=${ar ? toBase64(ar + "\n") : ""}`);
      }
      if (typeof data.domainRules === "string") {
        const dr = data.domainRules.trim();
        lines.push(`DOMAIN_RULES_B64=${dr ? toBase64(dr + "\n") : ""}`);
      }
      if (data.bootMode === "auto" || data.bootMode === "none") lines.push(`BOOT_MODE=${data.bootMode}`);
      if (data.autoNet !== undefined) lines.push(`AUTO_NET=${data.autoNet ? 1 : 0}`);
      if (data.watchdog !== undefined) lines.push(`WATCHDOG=${data.watchdog ? 1 : 0}`);
      if (data.z2Enabled !== undefined) lines.push(`Z2_ENABLED=${data.z2Enabled ? 1 : 0}`);
      if (data.voiceUdp !== undefined) lines.push(`Z2_VOICE_UDP=${data.voiceUdp ? 1 : 0}`);
      if (data.quicBlock !== undefined) lines.push(`Z2_QUIC_BLOCK=${data.quicBlock ? 1 : 0}`);
      if (data.wifiPreset) lines.push(`WIFI_PRESET=${cleanLine(data.wifiPreset)}`);
      if (data.mobilePreset) lines.push(`MOBILE_PRESET=${cleanLine(data.mobilePreset)}`);
      if (data.localProxy && typeof data.localProxy === "object") {
        const lp = data.localProxy;
        lines.push(`LP_EN=${lp.enabled ? 1 : 0}`);
        lines.push(`LP_ADDR=${cleanLine(lp.addr || "127.0.0.1:1080")}`);
        lines.push(`LP_PKG=${cleanLine(lp.pkg || "")}`);
        lines.push(`LP_USER=${cleanLine(lp.user || "")}`);
        lines.push(`LP_PASS=${cleanLine(lp.pass || "")}`);
      }
      if (data.appFilter && typeof data.appFilter === "object") {
        const af = data.appFilter;
        const mode = ["off", "exclude", "include"].includes(af.mode) ? af.mode : "off";
        lines.push(`AF_MODE=${mode}`);
        lines.push(`AF_LIST=${cleanLine(af.list || "")}`);
      }
      if (typeof data.proxyDoh === "string") lines.push(`PROXY_DOH=${cleanLine(data.proxyDoh)}`);
      if (typeof data.directDoh === "string") lines.push(`DIRECT_DOH=${cleanLine(data.directDoh)}`);
      if (typeof data.adblockList === "string" && data.adblockList.trim()) lines.push(`ADBLOCK_LIST=${cleanLine(data.adblockList)}`);
      if (data.clientAliases && typeof data.clientAliases === "object" && !Array.isArray(data.clientAliases)) {
        try { localStorage.setItem("nb_client_aliases", JSON.stringify(data.clientAliases)); } catch (_) {}
      }
      if (Array.isArray(data.favPresets)) {
        favPresetsCache = new Set(data.favPresets.filter((x) => typeof x === "string" && x));
      }
      if (data.presetAliases && typeof data.presetAliases === "object" && !Array.isArray(data.presetAliases)) {
        presetAliasesCache = sanitizePresetAliases(data.presetAliases);
      }
      if (Array.isArray(data.favPresets) || (data.presetAliases && typeof data.presetAliases === "object" && !Array.isArray(data.presetAliases))) {
        mirrorUiPrefsLocal();
        lines.push(`UI_PREFS_B64=${toBase64(JSON.stringify({ favPresets: Array.from(getFavPresets()), presetAliases: getPresetAliases() }) + "\n")}`);
      }
      if (typeof data.accentTheme === "string" && ["purple", "red", "yellow", "green", "pink"].includes(data.accentTheme)) {
        try { localStorage.setItem("nb_accent_theme", data.accentTheme); } catch (_) {}
        if (typeof window.__nbApplyAccent === "function") window.__nbApplyAccent(data.accentTheme);
      }
      const payloadB64 = toBase64(lines.join("\n") + "\n");
      const r = await ksuExec(`${ACT} backup-apply '${escSh(payloadB64)}'`, 45000);
      const msg = (r.stdout || r.stderr || "").trim();
      setOut(msg || "[OK] Настройки восстановлены");
      delete $("subUrl").dataset.dirty;
      delete $("customNodesBody").dataset.dirty;
      if ($("lpCard")) delete $("lpCard").dataset.dirty;
      ["lpAddr", "lpPkg", "lpUser", "lpPass"].forEach((id) => $(id) && delete $(id).dataset.dirty);
      if ($("sub-apps")) delete $("sub-apps").dataset.dirty;
      showToast(r.errno === 0 ? "Резервная копия восстановлена" : "Ошибка восстановления (см. Консоль)", r.errno === 0 ? "ok" : "err");
    } catch (err) {
      showToast("Ошибка восстановления: " + String(err), "err");
    } finally {
      setBusy(false);
      await refresh();
      window.dispatchEvent(new Event("nb:rules-refresh"));
    }
  }

  $("exportBackupBtn").addEventListener("click", async () => {
    setBusy(true);
    try {
      const [res, cgRes, crRes, arRes, drRes, dnsRes, abRes] = await Promise.all([
        ksuExec(`${ACT} nodes-read`, 15000),
        ksuExec(`${ACT} groups-list`, 8000),
        ksuExec(`${ACT} rules-list`, 8000),
        ksuExec(`${ACT} app-rules-list`, 8000),
        ksuExec(`${ACT} domain-rules-list`, 8000),
        ksuExec(`${ACT} dns-get`, 6000),
        ksuExec(`${ACT} adblock-get`, 6000),
      ]);
      let expProxyDoh = "";
      let expDirectDoh = "";
      String(dnsRes.stdout || "").split(/\r?\n/).forEach((l) => {
        if (l.startsWith("PROXY_DOH=")) expProxyDoh = l.slice(10).trim();
        if (l.startsWith("DIRECT_DOH=")) expDirectDoh = l.slice(11).trim();
      });
      let expAdblockList = "hagezi-pro";
      String(abRes.stdout || "").split(/\r?\n/).forEach((l) => {
        if (l.startsWith("ADBLOCK_LIST=")) expAdblockList = l.slice(13).trim() || "hagezi-pro";
      });
      const customPresets = {};
      if (state.customPresets && state.customPresets.length) {
        const list = state.customPresets;
        const presetEntries = new Array(list.length).fill(null);
        const failedPresets = [];
        const concurrency = Math.min(4, list.length);
        let nextIdx = 0;
        const worker = async () => {
          while (nextIdx < list.length) {
            const idx = nextIdx++;
            const cp = list[idx];
            try {
              const cr = await ksuExec(`${ACT} preset-read '${escSh(cp)}'`, 8000);
              if (cr.errno !== 0) {
                failedPresets.push({ name: cp, reason: `errno=${cr.errno}${(cr.stderr || "").trim() ? ` (${(cr.stderr || "").trim()})` : ""}` });
              } else if (!cr.stdout || !String(cr.stdout).trim()) {
                failedPresets.push({ name: cp, reason: "empty stdout" });
              } else {
                presetEntries[idx] = [cp, cr.stdout];
              }
            } catch (err) {
              failedPresets.push({ name: cp, reason: String(err?.message || err) });
            }
          }
        };
        await Promise.all(Array.from({ length: concurrency }, () => worker()));
        if (failedPresets.length > 0) {
          const lines = [
            `[ERR] Экспорт backup прерван: не удалось прочитать ${failedPresets.length} из ${list.length} пользовательских стратегий.`,
            ...failedPresets.map((f) => `- ${f.name}: ${f.reason}`)
          ];
          setOut(lines.join("\n"));
          showToast(`Экспорт прерван: ошибка чтения ${failedPresets.length} стратегий (см. Консоль)`, "err");
          return;
        }
        for (const pair of presetEntries) {
          if (pair) customPresets[pair[0]] = pair[1];
        }
      }
      const backup = {
        schema: "netbypass-ksu-backup-v2",
        exportedAt: new Date().toISOString(),
        subUrl: state.subUrl || "",
        subUa: state.subUa || "default",
        nodes: (res.stdout || "").trim(),
        customGroups: (cgRes.stdout || "").trim(),
        customRules: (crRes.stdout || "").trim(),
        appRules: (arRes.stdout || "").trim(),
        domainRules: (drRes.stdout || "").trim(),
        proxyDoh: expProxyDoh,
        directDoh: expDirectDoh,
        adblockList: expAdblockList,
        clientAliases: (function () { try { return JSON.parse(localStorage.getItem("nb_client_aliases") || "{}") || {}; } catch (_) { return {}; } })(),
        favPresets: Array.from(getFavPresets()),
        presetAliases: getPresetAliases(),
        accentTheme: (function () { try { return localStorage.getItem("nb_accent_theme") || "purple"; } catch (_) { return "purple"; } })(),
        bootMode: state.boot || "none",
        autoNet: state.autoNet ? 1 : 0,
        watchdog: state.wd ? 1 : 0,
        z2Enabled: state.z2Enabled ? 1 : 0,
        voiceUdp: state.voiceUdp ? 1 : 0,
        quicBlock: state.quicBlock ? 1 : 0,
        wifiPreset: state.wifiPreset || "",
        mobilePreset: state.mobPreset || "",
        activePreset: state.preset || "",
        customPresets,
        localProxy: {
          enabled: state.lpOn ? 1 : 0,
          addr: state.lpAddr || "127.0.0.1:1080",
          pkg: state.lpPkg || "",
          user: state.lpUser || "",
          pass: state.lpPass || ""
        },
        appFilter: {
          mode: state.afMode || "off",
          list: state.afList || ""
        }
      };
      const jsonStr = JSON.stringify(backup, null, 2);
      const b64 = toBase64(jsonStr);
      const saveRes = await ksuExec(`printf '%s' '${escSh(b64)}' | base64 -d > /sdcard/Download/netbypass_backup.json`, 10000);
      await copyText(jsonStr).catch(() => {});
      try {
        const blob = new Blob([jsonStr], { type: "application/json" });
        const url = URL.createObjectURL(blob);
        const a = document.createElement("a");
        a.href = url;
        a.download = "netbypass_backup.json";
        document.body.appendChild(a);
        a.click();
        a.remove();
        setTimeout(() => URL.revokeObjectURL(url), 1000);
      } catch {}
      if (saveRes.errno === 0) {
        showToast("Сохранено в /sdcard/Download/netbypass_backup.json и буфер", "ok");
      } else {
        showToast("JSON скопирован в буфер обмена", "ok");
      }
    } catch (err) {
      showToast("Ошибка экспорта: " + String(err), "err");
    } finally {
      setBusy(false);
    }
  });

  $("importBackupBtn").addEventListener("click", () => {
    $("backupFileInput").value = "";
    $("backupFileInput").click();
  });

  $("backupFileInput").addEventListener("change", async (e) => {
    const f = e.target.files && e.target.files[0];
    if (!f) return;
    const ok = await openConfirmModal({
      title: "Восстановить бэкап?",
      message: `Файл: ${f.name}\nТекущие настройки, правила и профили будут перезаписаны, а движки перезапущены.`,
      confirmText: "Восстановить",
      cancelText: "Отмена"
    });
    if (!ok) {
      e.target.value = "";
      return;
    }
    const text = await f.text();
    await applyBackupData(text);
  });

  $("importBackupSdBtn").addEventListener("click", async () => {
    const res = await ksuExec("cat /sdcard/Download/netbypass_backup.json 2>/dev/null", 10000);
    if (res.errno !== 0 || !res.stdout || !res.stdout.trim()) {
      showToast("Файл /sdcard/Download/netbypass_backup.json не найден", "err");
      return;
    }
    const ok = await openConfirmModal({
      title: "Восстановить из Download?",
      message: "Найден /sdcard/Download/netbypass_backup.json.\nТекущие настройки, правила и профили будут перезаписаны, а движки перезапущены.",
      confirmText: "Восстановить",
      cancelText: "Отмена"
    });
    if (!ok) return;
    await applyBackupData(res.stdout);
  });

  $("exportDiagBtn").addEventListener("click", async () => {
    const ok = await copyText(state.diagText || $("out").textContent || "");
    showToast(ok ? "Отчёт скопирован." : "Нет данных отчёта.", ok ? "ok" : "err");
  });

  $("viewOutBtn").addEventListener("click", () => setConsoleView("out"));
  $("viewLogsBtn").addEventListener("click", () => setConsoleView("logs"));
  $("fetchLogsBtn").addEventListener("click", () => { setConsoleView("logs"); fetchLogs(); });
  const clearLogsBtn = $("clearLogsBtn");
  if (clearLogsBtn) {
    clearLogsBtn.addEventListener("click", async () => {
      const ok = await runAct("logs-clear", 8000, clearLogsBtn);
      if (ok) { setConsoleView("logs"); fetchLogs(); }
    });
  }
  $("copyConsoleBtn").addEventListener("click", async () => {
    const src = state.consoleMode === "logs" ? $("logsBox").textContent : $("out").textContent;
    const ok = await copyText(src || "");
    showToast(ok ? "Скопировано." : "Нечего копировать.", ok ? "ok" : "err");
  });

  document.addEventListener("visibilitychange", () => {
    if (document.hidden) {
      if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }
      if (updTimer) { clearTimeout(updTimer); updTimer = null; }
      window.NetBypassDashboard?.onVisibilityChange?.(true);
    } else {
      refresh();
      if (state.testing) scheduleTestPoll();
      window.NetBypassDashboard?.onVisibilityChange?.(false);
    }
  });
  window.addEventListener("pagehide", () => {
    if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }
    if (updTimer) { clearTimeout(updTimer); updTimer = null; }
    window.NetBypassDashboard?.onVisibilityChange?.(true);
  });
}

function bootApp() {
  try {
    const t = localStorage.getItem("nb_theme");
    if (t) applyTheme(t);
    const tab = localStorage.getItem("nb_tab");
    if (tab && $(`tab-${tab}`)) switchTab(tab);
    const sub = localStorage.getItem("nb_subtab");
    if (sub && $(`sub-${sub}`)) switchSubtab(sub);
  } catch (_) {}

  bindEvents();
  refresh();
}
if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", bootApp);
} else {
  // Defer a microtask so subsequent classic scripts (dpi.js, apps.js, rules.js, tether.js) finish loading first
  setTimeout(bootApp, 0);
}

// ---- Custom DoH / DNS Settings ----
(function initDnsSettings() {
  const pSel = $("proxyDohPreset");
  const pInp = $("proxyDohInput");
  const dSel = $("directDohPreset");
  const dInp = $("directDohInput");
  const saveBtn = $("saveDnsBtn");
  if (!pSel || !pInp || !dSel || !dInp || !saveBtn) return;

  const DEF_PROXY = "https://dns.google/dns-query,https://cloudflare-dns.com/dns-query";
  const DEF_DIRECT = "https://common.dot.dns.yandex.net/dns-query,77.88.8.8";

  function syncSelect(sel, val) {
    const hasOpt = Array.from(sel.options).some((o) => o.value === val);
    sel.value = hasOpt ? val : "custom";
  }

  async function loadDns() {
    const res = await ksuExec(`${ACT} dns-get`, 6000);
    let pd = "";
    let dd = "";
    String(res.stdout || "").split(/\r?\n/).forEach((l) => {
      if (l.startsWith("PROXY_DOH=")) pd = l.slice(10).trim();
      if (l.startsWith("DIRECT_DOH=")) dd = l.slice(11).trim();
    });
    const pVal = pd || DEF_PROXY;
    const dVal = dd || DEF_DIRECT;
    pInp.value = pVal;
    dInp.value = dVal;
    syncSelect(pSel, pVal);
    syncSelect(dSel, dVal);
  }

  pSel.addEventListener("change", () => {
    if (pSel.value !== "custom") pInp.value = pSel.value;
    else pInp.focus();
  });
  dSel.addEventListener("change", () => {
    if (dSel.value !== "custom") dInp.value = dSel.value;
    else dInp.focus();
  });
  pInp.addEventListener("input", () => syncSelect(pSel, pInp.value.trim()));
  dInp.addEventListener("input", () => syncSelect(dSel, dInp.value.trim()));

  saveBtn.addEventListener("click", async () => {
    const pd = pInp.value.trim();
    const dd = dInp.value.trim();
    const ok = await runAct(`dns-set '${escSh(pd)}' '${escSh(dd)}'`, 30000, saveBtn, "restarting");
    if (ok) await loadDns();
  });

  loadDns();
})();

// ---- Selectable AdBlock List (.mrs + on-device conversion) ----
(function initAdblockSettings() {
  const sel = $("adblockListSel");
  const saveBtn = $("saveAdblockBtn");
  const icoBadge = $("adblockIconBadge");
  const activeBadge = $("adblockActiveBadge");
  const snapEl = $("snapAdblock");
  if (!sel || !saveBtn) return;

  function applyVisual(id) {
    const prof = window.DashIcons?.setActiveAdblock
      ? window.DashIcons.setActiveAdblock(id)
      : { id, label: id, short: id, color: "#f43f5e", svg: "" };
    if (icoBadge) {
      icoBadge.style.color = prof.color;
      icoBadge.style.background = `${prof.color}1f`;
      icoBadge.style.borderColor = `${prof.color}4d`;
      if (prof.svg) icoBadge.innerHTML = prof.svg;
    }
    if (activeBadge) activeBadge.textContent = prof.short || prof.label;
    if (snapEl) snapEl.textContent = `${prof.short || id} · DoH`;
    const rfxStep = document.querySelector('#rfxChain .rfx-step:nth-child(2) .rfx-step-sub, [data-rfx-step="2"] .rfx-step-sub');
    if (rfxStep) rfxStep.textContent = prof.short || id;
  }

  const baseLabels = new Map();
  Array.from(sel.options).forEach((o) => baseLabels.set(o.value, o.textContent));

  function applyCacheLabels(cachedSet) {
    Array.from(sel.options).forEach((o) => {
      const base = baseLabels.get(o.value) || o.textContent;
      o.textContent = base;
      o.dataset.badge = cachedSet.has(o.value) ? "в кэше" : "";
    });
  }

  async function loadAdblock() {
    const res = await ksuExec(`${ACT} adblock-get`, 6000);
    let cur = "hagezi-pro";
    const cached = new Set();
    String(res.stdout || "").split(/\r?\n/).forEach((l) => {
      if (l.startsWith("ADBLOCK_LIST=")) cur = l.slice(13).trim() || "hagezi-pro";
      else if (l.startsWith("CACHED=")) {
        l.slice(7).split(",").map((s) => s.trim()).filter(Boolean).forEach((id) => cached.add(id));
      }
    });
    applyCacheLabels(cached);
    if (Array.from(sel.options).some((o) => o.value === cur)) sel.value = cur;
    applyVisual(sel.value);
  }

  sel.addEventListener("change", () => applyVisual(sel.value));
  saveBtn.addEventListener("click", async () => {
    const next = sel.value || "hagezi-pro";
    const isConvert = ["oisd-big", "adguard-dns", "1hosts-lite"].includes(next);
    const timeout = isConvert ? 120000 : 40000;
    const ok = await runAct(`adblock-set '${escSh(next)}'`, timeout, saveBtn, "restarting");
    if (ok) {
      await loadAdblock();
      showToast(`AdBlock: ${window.DashIcons?.getAdblockProfile?.(next)?.label || next}`, "ok");
    } else {
      await loadAdblock();
    }
  });

  // Defer until dashboard/icons.js (loaded after app.js) is ready
  if (window.DashIcons) loadAdblock();
  else window.addEventListener("DOMContentLoaded", loadAdblock, { once: true });
})();

// ---- MCP Server ON/OFF Toggle (default OFF, loopback-only) ----
(function initMcpSettings() {
  const toggleBtn = $("mcpToggle");
  const subEl = $("mcpStatusSub");
  const icoBadge = $("mcpIconBadge");
  if (!toggleBtn) return;
  let mcpOn = false;

  function applyMcpUi(running, port, pid) {
    mcpOn = Boolean(running);
    toggleBtn.setAttribute("aria-checked", mcpOn ? "true" : "false");
    toggleBtn.classList.toggle("on", mcpOn);
    if (icoBadge) {
      icoBadge.style.color = mcpOn ? "#34d399" : "#a78bfa";
      icoBadge.style.background = mcpOn ? "rgba(52,211,153,.14)" : "rgba(167,139,250,.12)";
      icoBadge.style.borderColor = mcpOn ? "rgba(52,211,153,.38)" : "rgba(167,139,250,.3)";
    }
    if (subEl) {
      subEl.textContent = mcpOn
        ? `Работает · 127.0.0.1:${port || 8791}${pid ? ` · PID ${pid}` : ""}`
        : "Выключен · 0% нагрузки в фоне";
    }
  }

  async function loadMcp() {
    const res = await ksuExec(`${ACT} mcp-status`, 6000);
    let running = false;
    let enabled = false;
    let port = "8791";
    let pid = "";
    const txt = String(res.stdout || "").trim();
    if (/^RUNNING\b/i.test(txt)) running = true;
    const mPort = txt.match(/Port:\s*(\d+)/i);
    if (mPort) port = mPort[1];
    const mPid = txt.match(/PID:\s*(\d+)/i);
    if (mPid) pid = mPid[1];
    const mEn = txt.match(/Enabled:\s*([01])/i);
    if (mEn) enabled = mEn[1] === "1";
    txt.split(/\r?\n/).forEach((l) => {
      if (l.startsWith("MCP_RUNNING=")) running = l.slice(12).trim() === "1";
      else if (l.startsWith("MCP_ENABLED=")) enabled = l.slice(12).trim() === "1";
      else if (l.startsWith("MCP_PORT=")) port = l.slice(9).trim() || "8791";
      else if (l.startsWith("MCP_PID=")) pid = l.slice(8).trim();
    });
    applyMcpUi(running, port, pid);
  }

  toggleBtn.addEventListener("click", async () => {
    vib();
    const next = mcpOn ? 0 : 1;
    toggleBtn.disabled = true;
    try {
      const ok = await runAct(`mcp-enabled ${next}`, 12000, toggleBtn);
      await loadMcp();
      if (ok) showToast(next ? "MCP-сервер запущен" : "MCP-сервер остановлен", "ok");
    } finally {
      toggleBtn.disabled = false;
    }
  });

  if (document.readyState === "loading") window.addEventListener("DOMContentLoaded", loadMcp, { once: true });
  else setTimeout(loadMcp, 0);
})();

// Obsidian 2026 — Live 5-accent color switcher
(function initAccentTheme() {
  const LABELS = {
    purple: "Пурпурный",
    red: "Красный",
    yellow: "Жёлтый",
    green: "Зелёный",
    pink: "Розовый",
  };
  const VALID = Object.keys(LABELS);
  const box = $("accentSwatches");
  const nameBadge = $("accentNameBadge");
  function apply(name) {
    const t = VALID.includes(name) ? name : "purple";
    document.documentElement.setAttribute("data-accent", t);
    try { localStorage.setItem("nb_accent_theme", t); } catch (_) {}
    if (nameBadge) nameBadge.textContent = LABELS[t];
    if (box) {
      box.querySelectorAll(".accent-dot-btn").forEach((btn) => {
        const on = btn.dataset.accent === t;
        btn.classList.toggle("active", on);
        btn.setAttribute("aria-checked", on ? "true" : "false");
      });
    }
  }
  window.__nbApplyAccent = apply;
  let saved = "purple";
  try { saved = localStorage.getItem("nb_accent_theme") || "purple"; } catch (_) {}
  apply(saved);
  if (box) {
    box.addEventListener("click", (e) => {
      const btn = e.target.closest(".accent-dot-btn");
      if (!btn || !btn.dataset.accent) return;
      apply(btn.dataset.accent);
    });
  }
})();
