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
  $("stTun").textContent = "Не проверяется";
  $("stTun").title = "Состояние интерфейса MetaTun не проверяется отдельно";
  setBentoState("stMh", state.running && state.mhPid !== "-" ? "ok" : (state.running ? "warn" : "off"));
  setBentoState("stZ2", !state.z2Enabled ? "off" : (state.running && state.z2Pid !== "-" ? "ok" : (state.running ? "warn" : "off")));
  // ui-state has no separate MetaTun iface probe; always report unknown instead of ok/off
  setBentoState("stTun", "unknown");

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
  if (arg === "open-ui") return "Открываю Zashboard...";
  if (arg === "diag") return "Выполняю полную диагностику...";
  if (arg.startsWith("sub")) return "Сохраняю подписку...";
  if (arg.startsWith("local-proxy")) return "Применяю локальный мост...";
  if (arg.startsWith("app-filter")) return "Применяю фильтр приложений...";
  if (arg === "fix-private-dns") return "Отключаю Частный DNS...";
  if (arg === "net-reset") return "Сбрасываю правила сети...";
  if (arg.startsWith("preset") || arg.startsWith("netpreset") || arg.startsWith("voice-udp") || arg.startsWith("quic-block")) return "Применяю настройки Zapret2...";
  return `Выполняю: ${arg}...`;
}

async function runAct(arg, timeoutMs = 45000, btnEl = null, phase = "restarting") {
  if (state.busy) return false;
  vib();
  state.phase = phase;
  renderStatusBadge();
  setBusy(true);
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
      const mkChip = (cls, text) => {
        const sp = document.createElement("span");
        sp.className = "duel-chip " + cls;
        sp.textContent = text;
        return sp;
      };
      duel.appendChild(mkChip("ok", `Прошёл ${totOk}`));
      duel.appendChild(mkChip("fail", `ТСПУ ${totFail}`));
      if (totWarn > 0) duel.appendChild(mkChip("warn", `Сбой ${totWarn}`));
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
    const mkSumChip = (cls, text) => {
      const sp = document.createElement("span");
      sp.className = "duel-chip " + cls;
      sp.textContent = text;
      return sp;
    };
    const sumPrefix = document.createElement("span");
    sumPrefix.textContent = "Детали:";
    sum.appendChild(sumPrefix);
    sum.appendChild(mkSumChip("ok", `Прошёл ${info.ok}`));
    if (info.fail > 0 || failCnt > 0) sum.appendChild(mkSumChip("fail", `ТСПУ ${info.fail}`));
    if (info.warn > 0) sum.appendChild(mkSumChip("warn", `Сбой ${info.warn}`));
    det.appendChild(sum);

    const tags = document.createElement("div");
    tags.className = "top3-tags";
    parsed.forEach(({ dom, st }) => {
      const span = document.createElement("span");
      span.className = "top3-tag " + st.kind;
      span.textContent = `${dom}: ${st.label}`;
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
    del.onclick = () => runAct(`preset-delete '${escSh(name)}'`, 15000, del, "idle");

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

async function startBgTest(mode, btnEl) {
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
  renderTop3("");

  await yieldToPaint();

  const effTo = state.net === "Wi-Fi" ? "3" : "5";
  let args = `${mode === "all" ? "--all" : "--quick"} --targets='${escSh(cats || "none")}' --timeout='${escSh(effTo)}'`;
  if (doms) args += ` --domains '${escSh(doms)}'`;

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

function syncAfControls() {
  const modeSeg = $("afModeSeg");
  if (modeSeg) {
    modeSeg.querySelectorAll(".seg-btn").forEach((b) => {
      b.classList.toggle("active", b.dataset.afMode === state.afDraftMode);
    });
  }
  const cntBadge = $("afCountBadge");
  if (cntBadge) {
    cntBadge.textContent = String(state.afDraftSet.size);
    cntBadge.className = "badge " + (state.afDraftSet.size > 0 ? "badge-ok" : "badge-muted");
  }
  const subLbl = $("afSubLbl");
  if (subLbl) {
    if (state.afDraftMode === "exclude") subLbl.textContent = "Выбранные полностью обходят модуль (VPN + Zapret2)";
    else if (state.afDraftMode === "include") subLbl.textContent = "Через VPN пойдут ТОЛЬКО выбранные";
    else subLbl.textContent = "Весь трафик идёт через MetaTun";
  }
  if (state.afAppsLoaded) renderAppList();
}

function getKsuPmApi() {
  if (typeof ksu !== "object" || ksu === null) return null;
  if (ksu.pm && typeof ksu.pm.listPackages === "function" && typeof ksu.pm.getPackagesInfo === "function") {
    return {
      list: (t) => ksu.pm.listPackages(t),
      info: (pkgs) => ksu.pm.getPackagesInfo(pkgs),
      icon: true
    };
  }
  if (typeof ksu.listPackages === "function" && typeof ksu.getPackagesInfo === "function") {
    return {
      list: (t) => {
        const r = ksu.listPackages(t);
        return typeof r === "string" ? JSON.parse(r) : r;
      },
      info: (pkgs) => {
        const r = ksu.getPackagesInfo(JSON.stringify(pkgs));
        return typeof r === "string" ? JSON.parse(r) : r;
      },
      icon: true
    };
  }
  return null;
}

async function loadInstalledApps(force) {
  if (state.afAppsLoading) return;
  if (state.afAppsLoaded && !force) { renderAppList(); return; }
  state.afAppsLoading = true;
  const box = $("afList");
  if (box) box.innerHTML = '<div class="hint">Загрузка списка приложений...</div>';
  try {
    const map = new Map();
    const pmApi = getKsuPmApi();
    if (pmApi) {
      try {
        const pkgs = pmApi.list("all") || [];
        for (let i = 0; i < pkgs.length; i += 100) {
          const chunk = pkgs.slice(i, i + 100);
          const infos = pmApi.info(chunk) || [];
          for (const inf of infos) {
            if (!inf || !inf.packageName) continue;
            const pkg = inf.packageName;
            const uid = Number(inf.uid || 0);
            const userId = uid >= 100000 ? Math.floor(uid / 100000) : 0;
            const cur = map.get(pkg) || {
              pkg,
              label: inf.appLabel || pkg,
              isSystem: !!inf.isSystem,
              users: new Set(),
              hasIcon: pmApi.icon
            };
            if (inf.appLabel && cur.label === pkg) cur.label = inf.appLabel;
            cur.users.add(userId);
            map.set(pkg, cur);
          }
        }
      } catch (_) {}
    }

    const res = await ksuExec(`${ACT} app-list`, 15000);
    if (res.errno === 0 && res.stdout) {
      for (const line of res.stdout.split("\n")) {
        const parts = line.trim().split("|");
        if (parts.length < 4) continue;
        const userId = parseInt(parts[0], 10);
        const pkg = parts[2];
        const isSys = parts[3] === "1";
        if (!pkg) continue;
        const cur = map.get(pkg) || {
          pkg,
          label: pkg,
          isSystem: isSys,
          users: new Set(),
          hasIcon: !!pmApi
        };
        cur.users.add(Number.isFinite(userId) ? userId : 0);
        if (isSys) cur.isSystem = true;
        map.set(pkg, cur);
      }
    }

    state.afApps = Array.from(map.values()).sort((a, b) => {
      const al = a.label.toLowerCase();
      const bl = b.label.toLowerCase();
      if (al !== bl) return al < bl ? -1 : 1;
      return a.pkg < b.pkg ? -1 : 1;
    });
    state.afAppsLoaded = true;
    renderAppList();
    renderLpAppPreview();
    if ($("lpPickerModal") && !$("lpPickerModal").hidden) renderLpPickerList();
  } catch (err) {
    if (box) box.innerHTML = `<div class="hint">Ошибка загрузки: ${escHtml(String(err))}</div>`;
  } finally {
    state.afAppsLoading = false;
  }
}

function renderLpAppPreview() {
  const pkg = ($("lpPkg") ? $("lpPkg").value : state.lpPkg || "").trim();
  const iconEl = $("lpAppIcon");
  const nameEl = $("lpAppName");
  const pkgEl = $("lpAppPkg");
  const clrBtn = $("lpPkgClearBtn");
  if (!nameEl || !pkgEl || !iconEl) return;
  if (!pkg) {
    iconEl.className = "app-icon-fb";
    iconEl.innerHTML = "?";
    nameEl.textContent = "Не выбрано";
    pkgEl.textContent = "Нажмите, чтобы выбрать приложение из списка";
    if (clrBtn) clrBtn.hidden = true;
    return;
  }
  const found = (state.afApps || []).find((a) => a.pkg === pkg);
  const label = found ? found.label : pkg;
  nameEl.textContent = label;
  pkgEl.textContent = pkg;
  if (clrBtn) clrBtn.hidden = false;
  const ch = (label || pkg || "?").charAt(0).toUpperCase();
  if (found && found.hasIcon) {
    iconEl.className = "app-icon";
    iconEl.innerHTML = "";
    const img = document.createElement("img");
    img.className = "app-icon";
    img.loading = "lazy";
    img.src = `ksu://icon/${pkg}`;
    img.onerror = () => {
      iconEl.className = "app-icon-fb";
      iconEl.textContent = ch;
    };
    iconEl.replaceWith(img);
    img.id = "lpAppIcon";
  } else {
    if (iconEl.tagName === "IMG") {
      const fb = document.createElement("span");
      fb.id = "lpAppIcon";
      fb.className = "app-icon-fb";
      fb.textContent = ch;
      iconEl.replaceWith(fb);
    } else {
      iconEl.className = "app-icon-fb";
      iconEl.textContent = ch;
    }
  }
}

function renderLpPickerList() {
  const box = $("lpPickerList");
  if (!box) return;
  if (!state.afAppsLoaded) {
    box.innerHTML = '<div class="hint">Загружаю список приложений...</div>';
    return;
  }
  const q = (state.lpPickerSearch || "").trim().toLowerCase();
  const cat = state.lpPickerCat || "user";
  const curPkg = ($("lpPkg") ? $("lpPkg").value : "").trim();
  const items = state.afApps.filter((a) => {
    if (cat === "user" && a.isSystem) return false;
    if (cat === "work" && !a.users.has(10)) return false;
    if (q && !a.label.toLowerCase().includes(q) && !a.pkg.toLowerCase().includes(q)) return false;
    return true;
  });
  if (!items.length) {
    box.innerHTML = '<div class="hint">Приложения не найдены</div>';
    return;
  }
  const frag = document.createDocumentFragment();
  for (const app of items.slice(0, 120)) {
    const isSel = app.pkg === curPkg;
    const row = document.createElement("div");
    row.className = "app-row" + (isSel ? " selected" : "");
    row.dataset.pkg = app.pkg;
    row.setAttribute("role", "option");
    row.setAttribute("aria-selected", isSel ? "true" : "false");

    if (app.hasIcon) {
      const img = document.createElement("img");
      img.className = "app-icon";
      img.loading = "lazy";
      img.src = `ksu://icon/${app.pkg}`;
      img.onerror = () => {
        const fb = document.createElement("span");
        fb.className = "app-icon-fb";
        fb.textContent = (app.label || app.pkg || "?").charAt(0).toUpperCase();
        img.replaceWith(fb);
      };
      row.appendChild(img);
    } else {
      const fb = document.createElement("span");
      fb.className = "app-icon-fb";
      fb.textContent = (app.label || app.pkg || "?").charAt(0).toUpperCase();
      row.appendChild(fb);
    }

    const meta = document.createElement("div");
    meta.className = "app-meta";
    const nm = document.createElement("div");
    nm.className = "app-name";
    nm.textContent = app.label;
    if (app.users.has(10)) {
      const b = document.createElement("span");
      b.className = "badge badge-muted";
      b.textContent = "Work";
      nm.appendChild(b);
    }
    const pk = document.createElement("div");
    pk.className = "app-pkg";
    pk.textContent = app.pkg;
    meta.append(nm, pk);

    const chk = document.createElement("span");
    chk.className = "app-check";
    chk.textContent = "✓";

    row.append(meta, chk);
    frag.appendChild(row);
  }
  box.innerHTML = "";
  box.appendChild(frag);
}

function renderAppList() {
  const box = $("afList");
  if (!box) return;
  const q = (state.afSearch || "").trim().toLowerCase();
  const cat = state.afCat || "user";
  const filtered = state.afApps.filter((app) => {
    if (cat === "user" && app.isSystem) return false;
    if (cat === "work" && (!app.users.has(10) || app.isSystem)) return false;
    if (cat === "selected" && !state.afDraftSet.has(app.pkg)) return false;
    if (q && !app.label.toLowerCase().includes(q) && !app.pkg.toLowerCase().includes(q)) return false;
    return true;
  });

  if (filtered.length === 0) {
    box.innerHTML = '<div class="hint">Ничего не найдено</div>';
    return;
  }

  const limit = 150;
  const slice = filtered.slice(0, limit);
  const frag = document.createDocumentFragment();
  for (const app of slice) {
    const row = document.createElement("div");
    const isSel = state.afDraftSet.has(app.pkg);
    row.className = "app-row" + (isSel ? " selected" : "");
    row.dataset.pkg = app.pkg;
    row.setAttribute("role", "checkbox");
    row.setAttribute("aria-checked", isSel ? "true" : "false");

    const letter = (app.label || app.pkg).charAt(0).toUpperCase() || "?";
    if (app.hasIcon) {
      const img = document.createElement("img");
      img.className = "app-icon";
      img.loading = "lazy";
      img.alt = "";
      img.src = "ksu://icon/" + encodeURIComponent(app.pkg);
      img.onerror = () => {
        const fb = document.createElement("div");
        fb.className = "app-icon-fb";
        fb.textContent = letter;
        img.replaceWith(fb);
      };
      row.appendChild(img);
    } else {
      const fb = document.createElement("div");
      fb.className = "app-icon-fb";
      fb.textContent = letter;
      row.appendChild(fb);
    }

    const meta = document.createElement("div");
    meta.className = "app-meta";
    const nameEl = document.createElement("div");
    nameEl.className = "app-name";
    nameEl.textContent = app.label;
    if (app.users.has(10)) {
      const wb = document.createElement("span");
      wb.className = "badge badge-muted";
      wb.textContent = "Work";
      nameEl.appendChild(wb);
    }
    const pkgEl = document.createElement("div");
    pkgEl.className = "app-pkg";
    pkgEl.textContent = app.pkg;
    meta.appendChild(nameEl);
    meta.appendChild(pkgEl);

    const chk = document.createElement("div");
    chk.className = "app-check";
    chk.textContent = "✓";

    row.appendChild(meta);
    row.appendChild(chk);
    frag.appendChild(row);
  }
  box.innerHTML = "";
  box.appendChild(frag);
  if (filtered.length > limit) {
    const more = document.createElement("div");
    more.className = "hint";
    more.textContent = `Показаны первые ${limit} из ${filtered.length} — уточните поиск`;
    box.appendChild(more);
  }
}

function switchSubtab(subtab) {
  state.subtab = subtab;
  try { localStorage.setItem("nb_subtab", subtab); } catch (_) {}
  document.querySelectorAll(".subtab").forEach((b) => b.classList.toggle("active", b.dataset.subtab === subtab));
  document.querySelectorAll(".subpanel").forEach((p) => p.classList.toggle("active", p.id === `sub-${subtab}`));
  if (subtab === "apps" && !state.afAppsLoaded && !state.afAppsLoading) {
    loadInstalledApps(false);
  } else if (subtab === "nodes" && state.running) {
    pollMihomoApi();
  }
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

function convertXrayJsonToUris(rawText) {
  let data;
  try { data = JSON.parse(rawText); } catch (_) { return null; }
  const outbounds = Array.isArray(data?.outbounds) ? data.outbounds : (Array.isArray(data) ? data : null);
  if (!outbounds) return null;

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
      const cred = toBase64(`${srv.method}:${srv.password}`).replace(/=+$/, "");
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
      uris.push("vmess://" + toBase64(JSON.stringify(obj)));
    }
  });
  return uris;
}

function bindEvents() {
  document.querySelectorAll(".nav-btn").forEach((b) => {
    b.addEventListener("click", () => switchTab(b.dataset.tab));
  });
  document.querySelectorAll(".subtab").forEach((b) => {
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
  $("openUiBtn").addEventListener("click", (e) => runAct("open-ui", 15000, e.currentTarget));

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
      const ok = await runAct(`app-filter ${mode} '${escSh(list)}'`, 60000, e.currentTarget, "restarting");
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
  $("stopTestBtn").addEventListener("click", stopBgTest);
  $("copyTop3Btn").addEventListener("click", async () => {
    const ok = await copyText(lastTop3Text || $("out").textContent || "");
    showToast(ok ? "Скопировано в буфер." : "Не удалось скопировать.", ok ? "ok" : "err");
  });

  $("runDiagBtn").addEventListener("click", (e) => runAct("diag", 45000, e.currentTarget));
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
      const [res, cgRes, crRes, arRes, drRes, dnsRes] = await Promise.all([
        ksuExec(`${ACT} nodes-read`, 15000),
        ksuExec(`${ACT} groups-list`, 8000),
        ksuExec(`${ACT} rules-list`, 8000),
        ksuExec(`${ACT} app-rules-list`, 8000),
        ksuExec(`${ACT} domain-rules-list`, 8000),
        ksuExec(`${ACT} dns-get`, 6000),
      ]);
      let expProxyDoh = "";
      let expDirectDoh = "";
      String(dnsRes.stdout || "").split(/\r?\n/).forEach((l) => {
        if (l.startsWith("PROXY_DOH=")) expProxyDoh = l.slice(10).trim();
        if (l.startsWith("DIRECT_DOH=")) expDirectDoh = l.slice(11).trim();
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
    const text = await f.text();
    await applyBackupData(text);
  });

  $("importBackupSdBtn").addEventListener("click", async () => {
    const res = await ksuExec("cat /sdcard/Download/netbypass_backup.json 2>/dev/null", 10000);
    if (res.errno !== 0 || !res.stdout || !res.stdout.trim()) {
      showToast("Файл /sdcard/Download/netbypass_backup.json не найден", "err");
      return;
    }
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
  const t = localStorage.getItem("nb_theme");
  if (t) applyTheme(t);
  const tab = localStorage.getItem("nb_tab");
  if (tab && $(`tab-${tab}`)) switchTab(tab);
  const sub = localStorage.getItem("nb_subtab");
  if (sub && $(`sub-${sub}`)) switchSubtab(sub);
} catch (_) {}

bindEvents();
refresh();

// ---- Unified Groups, .mrs Tags & Apps Editor ----
(function initRulesEditor() {
  const chipsEl = $("geGroupChips");
  const selTitleEl = $("geSelTitle");
  const selMetaEl = $("geSelMeta");
  const editGroupBtn = $("geEditGroupBtn");
  const delGroupBtn = $("geDelGroupBtn");
  const membersEl = $("geMembersList");
  const modeSegEl = $("gePickerModeSeg");
  const modeTagsEl = $("geModeTags");
  const modeAppsEl = $("geModeApps");
  const modeDomainsEl = $("geModeDomains");
  const domainInputEl = $("geDomainInput");
  const badgeEl = $("geoRulesBadge");
  const arModeBadgeEl = $("appRulesModeBadge");
  const cgBadgeEl = $("customGroupsBadge");

  const searchEl = $("geoSearchInput");
  const syncBtn = $("geoSyncBtn");
  const resultsEl = $("geoResults");

  const appSearchEl = $("geAppSearch");
  const appReloadBtn = $("geAppReloadBtn");
  const appCatSegEl = $("geAppCatSeg");
  const appsListEl = $("geAppsList");
  const saveAllBtn = $("geSaveAllBtn");

  const modalEl = $("newGroupModal");
  const ngCloseBtn = $("ngCloseBtn");
  const cgNameEl = $("cgNameInput");
  const cgTypeEl = $("cgTypeSel");
  const cgFilterEl = $("cgFilterInput");
  const cgAddBtn = $("cgAddBtn");

  if (!chipsEl || !membersEl || !resultsEl) return;

  const BASE_GROUPS = [
    { name: "🌍 Мир", type: "select", filter: "", builtin: true, meta: "Базовая группа (весь прокси-трафик)" },
    { name: "DIRECT", type: "direct", filter: "", builtin: true, meta: "Прямой выход мимо туннеля" },
    { name: "⚡ Zapret2", type: "direct", filter: "", builtin: true, meta: "Обход DPI (nfqws2)" },
    { name: "REJECT", type: "reject", filter: "", builtin: true, meta: "Полная блокировка" },
  ];

  let customGroups = [];
  let tagRules = []; // { type, tag, target }
  let appRules = []; // { pkg, target }
  let domainRules = []; // { type, val, target }
  let activeGroup = "🌍 Мир";
  let pickerMode = "tags";
  let appCat = "user";
  let lastTagItems = [];
  const selectedTags = new Set();
  const selectedApps = new Set();
  let searchTimer = null;

  function renderHint(container, text) {
    container.innerHTML = "";
    const d = document.createElement("div");
    d.className = "hint";
    d.textContent = text;
    container.appendChild(d);
  }

  function getAllGroups() {
    return [...BASE_GROUPS, ...customGroups.map((g) => ({ ...g, builtin: false, meta: g.filter ? `${g.type} · ${g.filter}` : g.type }))];
  }

  function parsePendingDomains() {
    if (!domainInputEl) return [];
    return domainInputEl.value
      .split(/[\s,;]+/)
      .map((s) => s.trim())
      .filter(Boolean);
  }

  function updateBatchButtons() {
    if (!saveAllBtn) return;
    const t = selectedTags.size;
    const a = selectedApps.size;
    const d = parsePendingDomains().length;
    const parts = [];
    if (t > 0) parts.push(`${t} тег.`);
    if (a > 0) parts.push(`${a} прил.`);
    if (d > 0) parts.push(`${d} дом.`);
    if (!parts.length) {
      saveAllBtn.textContent = "Ничего не выбрано";
      saveAllBtn.disabled = true;
    } else {
      saveAllBtn.textContent = `Добавить в «${activeGroup}» (${parts.join(" · ")})`;
      saveAllBtn.disabled = false;
    }
  }

  function renderGroupChips() {
    const all = getAllGroups();
    const countRules = (name) =>
      tagRules.filter((r) => r.target === name).length +
      appRules.filter((r) => r.target === name).length +
      domainRules.filter((r) => r.target === name).length;

    const visible = all.filter((g) => !g.builtin || countRules(g.name) > 0);
    if (!visible.some((g) => g.name === activeGroup)) {
      activeGroup = visible[0]?.name || "";
    }
    chipsEl.innerHTML = "";
    const addChipBtn = (g) => {
      const cnt = countRules(g.name);
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "group-chip" + (g.name === activeGroup ? " active" : "");
      const lbl = document.createElement("span");
      lbl.textContent = g.name;
      btn.appendChild(lbl);
      if (cnt > 0) {
        const c = document.createElement("span");
        c.className = "group-chip-cnt";
        c.textContent = String(cnt);
        btn.appendChild(c);
      }
      btn.addEventListener("click", () => {
        activeGroup = g.name;
        selectedTags.clear();
        selectedApps.clear();
        updateBatchButtons();
        renderGroupChips();
        renderSelectedGroup();
        renderTagResults();
        renderAppPicker();
      });
      chipsEl.appendChild(btn);
    };

    visible.forEach(addChipBtn);

    const addChip = document.createElement("button");
    addChip.type = "button";
    addChip.className = "group-chip group-chip-add";
    addChip.textContent = "+ Группа";
    addChip.addEventListener("click", () => {
      if (modalEl) {
        const titleEl = $("ngModalTitle");
        if (titleEl) titleEl.textContent = "Новая группа";
        if (cgAddBtn) cgAddBtn.textContent = "Создать группу";
        if (cgNameEl) { cgNameEl.value = ""; cgNameEl.readOnly = false; }
        if (cgTypeEl) cgTypeEl.value = "select";
        if (cgFilterEl) cgFilterEl.value = "";
        modalEl.hidden = false;
        setTimeout(() => { if (cgNameEl) cgNameEl.focus(); }, 60);
      }
    });
    chipsEl.appendChild(addChip);
  }

  function renderSelectedGroup() {
    const grp = getAllGroups().find((g) => g.name === activeGroup) || BASE_GROUPS[0];
    if (selTitleEl) selTitleEl.textContent = grp.name;
    if (selMetaEl) selMetaEl.textContent = grp.meta || grp.type;
    if (editGroupBtn) editGroupBtn.hidden = !!grp.builtin;
    if (delGroupBtn) delGroupBtn.hidden = !!grp.builtin;

    const myTags = tagRules.filter((r) => r.target === grp.name);
    const myApps = appRules.filter((r) => r.target === grp.name);
    const myDomains = domainRules.filter((r) => r.target === grp.name);
    membersEl.innerHTML = "";
    if (!myTags.length && !myApps.length && !myDomains.length) {
      renderHint(membersEl, "Пока пусто — отметьте теги, приложения или домены ниже");
      return;
    }
    for (const r of myTags) {
      const chip = document.createElement("span");
      chip.className = "rule-chip";
      const lbl = document.createElement("span");
      lbl.className = "rule-chip-lbl";
      lbl.textContent = `${r.type}:${r.tag}`;
      const del = document.createElement("button");
      del.type = "button";
      del.className = "rule-chip-del";
      del.textContent = "×";
      del.title = "Удалить тег";
      del.addEventListener("click", async () => {
        await runAct(`rules-del '${escSh(r.type)}' '${escSh(r.tag)}'`, 30000, del, "restarting");
        await refreshAll();
      });
      chip.appendChild(lbl);
      chip.appendChild(del);
      membersEl.appendChild(chip);
    }
    for (const a of myApps) {
      const chip = document.createElement("span");
      chip.className = "rule-chip is-app";
      const lbl = document.createElement("span");
      lbl.className = "rule-chip-lbl";
      const found = (state.afApps || []).find((x) => x.pkg === a.pkg);
      lbl.textContent = found && found.label ? `${found.label}` : a.pkg;
      lbl.title = a.pkg;
      const del = document.createElement("button");
      del.type = "button";
      del.className = "rule-chip-del";
      del.textContent = "×";
      del.title = "Удалить приложение";
      del.addEventListener("click", async () => {
        await runAct(`app-rules-del '${escSh(a.pkg)}'`, 30000, del, "restarting");
        await refreshAll();
      });
      chip.appendChild(lbl);
      chip.appendChild(del);
      membersEl.appendChild(chip);
    }
    for (const d of myDomains) {
      const chip = document.createElement("span");
      chip.className = "rule-chip is-domain";
      const lbl = document.createElement("span");
      lbl.className = "rule-chip-lbl mono";
      lbl.textContent = d.val;
      lbl.title = d.type;
      const del = document.createElement("button");
      del.type = "button";
      del.className = "rule-chip-del";
      del.textContent = "×";
      del.title = "Удалить домен/IP";
      del.addEventListener("click", async () => {
        await runAct(`domain-rules-del '${escSh(d.val)}'`, 30000, del, "restarting");
        await refreshAll();
      });
      chip.appendChild(lbl);
      chip.appendChild(del);
      membersEl.appendChild(chip);
    }
  }

  function renderTagResults() {
    if (!lastTagItems.length) return;
    const tagMap = new Map(tagRules.map((r) => [`${r.type}:${r.tag}`, r.target]));
    resultsEl.innerHTML = "";
    for (const item of lastTagItems) {
      const sel = selectedTags.has(item);
      const chip = document.createElement("button");
      chip.type = "button";
      chip.className = "mrs-chip mono" + (sel ? " selected" : "");
      chip.setAttribute("aria-pressed", sel ? "true" : "false");

      const lbl = document.createElement("span");
      lbl.textContent = item;
      chip.appendChild(lbl);

      const cur = tagMap.get(item);
      if (cur) {
        const b = document.createElement("span");
        b.className = "mrs-tag-target" + (cur === activeGroup ? " here" : "");
        b.textContent = cur === activeGroup ? "✓" : `→ ${cur}`;
        chip.appendChild(b);
      } else if (sel) {
        const chk = document.createElement("span");
        chk.className = "mrs-chk";
        chk.textContent = "✓";
        chip.appendChild(chk);
      }

      chip.addEventListener("click", () => {
        const on = !selectedTags.has(item);
        if (on) selectedTags.add(item);
        else selectedTags.delete(item);
        chip.classList.toggle("selected", on);
        chip.setAttribute("aria-pressed", on ? "true" : "false");
        const oldChk = chip.querySelector(".mrs-chk");
        if (on && !cur && !oldChk) {
          const chk = document.createElement("span");
          chk.className = "mrs-chk";
          chk.textContent = "✓";
          chip.appendChild(chk);
        } else if (!on && oldChk) {
          oldChk.remove();
        }
        updateBatchButtons();
      });
      resultsEl.appendChild(chip);
    }
  }

  function renderAppPicker() {
    if (!appsListEl) return;
    const apps = state.afApps || [];
    if (!apps.length) {
      if (state.afAppsLoading) {
        renderHint(appsListEl, "Загружаю список приложений...");
      } else {
        renderHint(appsListEl, "Нажмите ↻ для загрузки установленных приложений");
      }
      return;
    }
    const q = (appSearchEl ? appSearchEl.value : "").trim().toLowerCase();
    const seen = new Set();
    const dedup = [];
    for (const a of apps) {
      const isWork = !!(a.users && a.users.has(10));
      if (appCat === "user" && a.isSystem) continue;
      if (appCat === "work" && !isWork) continue;
      if (seen.has(a.pkg)) continue;
      seen.add(a.pkg);
      if (q) {
        const hay = `${a.label || ""} ${a.pkg || ""}`.toLowerCase();
        if (!hay.includes(q)) continue;
      }
      dedup.push(a);
    }
    if (!dedup.length) {
      renderHint(appsListEl, "Ничего не найдено");
      return;
    }
    const appMap = new Map(appRules.map((r) => [r.pkg, r.target]));
    const limit = q ? 80 : 60;
    appsListEl.innerHTML = "";
    for (const a of dedup.slice(0, limit)) {
      const row = document.createElement("div");
      row.className = "app-row" + (selectedApps.has(a.pkg) ? " selected" : "");
      if (a.hasIcon) {
        const img = document.createElement("img");
        img.className = "app-icon";
        img.loading = "lazy";
        img.src = `ksu://icon/${a.pkg}`;
        img.onerror = () => {
          const fb = document.createElement("span");
          fb.className = "app-icon-fb";
          fb.textContent = (a.label || a.pkg || "?").charAt(0).toUpperCase();
          img.replaceWith(fb);
        };
        row.appendChild(img);
      } else {
        const fb = document.createElement("span");
        fb.className = "app-icon-fb";
        fb.textContent = (a.label || a.pkg || "?").charAt(0).toUpperCase();
        row.appendChild(fb);
      }
      const meta = document.createElement("div");
      meta.className = "app-meta";
      const nm = document.createElement("div");
      nm.className = "app-name";
      nm.textContent = a.label || a.pkg;
      const pk = document.createElement("div");
      pk.className = "app-pkg";
      pk.textContent = a.pkg;
      meta.appendChild(nm);
      meta.appendChild(pk);
      row.appendChild(meta);

      const cur = appMap.get(a.pkg);
      if (cur) {
        const b = document.createElement("span");
        b.className = "assign-badge" + (cur === activeGroup ? " here" : "");
        b.textContent = cur === activeGroup ? "в группе" : `→ ${cur}`;
        row.appendChild(b);
      }
      const chk = document.createElement("div");
      chk.className = "app-check";
      chk.textContent = "✓";
      row.appendChild(chk);

      row.addEventListener("click", () => {
        if (selectedApps.has(a.pkg)) selectedApps.delete(a.pkg);
        else selectedApps.add(a.pkg);
        row.classList.toggle("selected", selectedApps.has(a.pkg));
        updateBatchButtons();
      });
      appsListEl.appendChild(row);
    }
    if (dedup.length > limit) {
      const more = document.createElement("div");
      more.className = "hint";
      more.textContent = `Показаны первые ${limit} из ${dedup.length} — уточните поиск`;
      appsListEl.appendChild(more);
    }
  }

  async function refreshAll() {
    const [gRes, rRes, aRes, dRes] = await Promise.all([
      ksuExec(`${ACT} groups-list`, 8000),
      ksuExec(`${ACT} rules-list`, 8000),
      ksuExec(`${ACT} app-rules-list`, 8000),
      ksuExec(`${ACT} domain-rules-list`, 8000),
    ]);
    customGroups = String(gRes.stdout || "")
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter((l) => l && l.includes("|"))
      .map((l) => {
        const p = l.split("|");
        return { name: (p[0] || "").trim(), type: (p[1] || "select").trim(), filter: p.slice(2).join("|").trim() };
      })
      .filter((g) => g.name);
    tagRules = String(rRes.stdout || "")
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter((l) => l && l.includes("|"))
      .map((l) => {
        const p = l.split("|");
        return { type: (p[0] || "").trim(), tag: (p[1] || "").trim(), target: p.slice(2).join("|").trim() };
      })
      .filter((r) => r.type && r.tag && r.target);
    appRules = String(aRes.stdout || "")
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter((l) => l && l.includes("|"))
      .map((l) => {
        const i = l.indexOf("|");
        return { pkg: l.slice(0, i).trim(), target: l.slice(i + 1).trim() };
      })
      .filter((a) => a.pkg && a.target);
    domainRules = String(dRes.stdout || "")
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter((l) => l && l.includes("|"))
      .map((l) => {
        const p = l.split("|");
        return { type: (p[0] || "").trim(), val: (p[1] || "").trim(), target: p.slice(2).join("|").trim() };
      })
      .filter((d) => d.type && d.val && d.target);

    if (badgeEl) badgeEl.textContent = String(tagRules.length + appRules.length + domainRules.length);
    if (cgBadgeEl) cgBadgeEl.textContent = String(customGroups.length);
    if (arModeBadgeEl) {
      arModeBadgeEl.textContent = appRules.length ? "strict" : "off";
      arModeBadgeEl.className = appRules.length ? "badge badge-ok mono" : "badge badge-muted mono";
    }
    renderGroupChips();
    renderSelectedGroup();
    renderTagResults();
    renderAppPicker();
  }

  async function searchGeoTags(q) {
    const res = await ksuExec(`${ACT} geo-search '${escSh(q || "")}'`, 8000);
    const out = String(res.stdout || "").trim();
    if (!out || out.startsWith("[EMPTY]")) {
      lastTagItems = [];
      renderHint(resultsEl, out.replace(/^\[EMPTY\]\s*/, "") || "Ничего не найдено");
      return;
    }
    const items = out.split(/\r?\n/).map((l) => l.trim()).filter((l) => l.includes(":"));
    if (!items.length) {
      lastTagItems = [];
      renderHint(resultsEl, "Ничего не найдено");
      return;
    }
    lastTagItems = items;
    renderTagResults();
  }

  if (modeSegEl) {
    modeSegEl.addEventListener("click", async (e) => {
      const btn = e.target.closest("[data-ge-mode]");
      if (!btn) return;
      pickerMode = btn.dataset.geMode;
      modeSegEl.querySelectorAll(".seg-btn").forEach((b) => b.classList.toggle("active", b.dataset.geMode === pickerMode));
      if (modeTagsEl) modeTagsEl.hidden = pickerMode !== "tags";
      if (modeAppsEl) modeAppsEl.hidden = pickerMode !== "apps";
      if (modeDomainsEl) modeDomainsEl.hidden = pickerMode !== "domains";
      if (pickerMode === "apps") {
        if (!state.afAppsLoaded && !state.afAppsLoading && typeof loadInstalledApps === "function") {
          renderHint(appsListEl, "Загружаю список приложений...");
          await loadInstalledApps(false);
        }
        renderAppPicker();
      }
    });
  }

  if (appCatSegEl) {
    appCatSegEl.addEventListener("click", (e) => {
      const btn = e.target.closest("[data-ge-cat]");
      if (!btn) return;
      appCat = btn.dataset.geCat;
      appCatSegEl.querySelectorAll(".seg-btn").forEach((b) => b.classList.toggle("active", b.dataset.geCat === appCat));
      renderAppPicker();
    });
  }

  let appSearchTimer = null;
  if (appSearchEl) appSearchEl.addEventListener("input", () => {
    clearTimeout(appSearchTimer);
    appSearchTimer = setTimeout(() => renderAppPicker(), 80);
  });
  if (appReloadBtn) {
    appReloadBtn.addEventListener("click", async () => {
      if (typeof loadInstalledApps === "function") {
        renderHint(appsListEl, "Обновляю список...");
        await loadInstalledApps(true);
      }
      renderAppPicker();
    });
  }

  if (domainInputEl) {
    domainInputEl.addEventListener("input", () => updateBatchButtons());
  }

  if (saveAllBtn) {
    saveAllBtn.addEventListener("click", async () => {
      const doms = parsePendingDomains();
      if (!selectedTags.size && !selectedApps.size && !doms.length) return;
      const cmds = [];
      if (selectedTags.size) {
        cmds.push(`rules-add-batch '${escSh(Array.from(selectedTags).join(","))}' '${escSh(activeGroup)}'`);
      }
      if (selectedApps.size) {
        cmds.push(`app-rules-add-batch '${escSh(Array.from(selectedApps).join(","))}' '${escSh(activeGroup)}'`);
      }
      if (doms.length) {
        cmds.push(`domain-rules-add-batch '${escSh(doms.join(","))}' '${escSh(activeGroup)}'`);
      }
      const prevTxt = saveAllBtn.textContent;
      saveAllBtn.disabled = true;
      saveAllBtn.textContent = "Сохраняю...";
      await yieldToPaint();
      let okAll = true;
      const logs = [];
      for (const c of cmds) {
        const res = await ksuExec(`${ACT} ${c}`, 45000);
        const msg = (res.stdout || res.stderr || "").trim();
        if (msg) logs.push(msg);
        if (res.errno !== 0) {
          okAll = false;
          break;
        }
      }
      setOut(logs.join("\n") || (okAll ? "[OK]" : "[ERR]"));
      showToast(okAll ? `Добавлено в «${activeGroup}»` : "Ошибка сохранения (см. Консоль)", okAll ? "ok" : "err");
      if (okAll) {
        selectedTags.clear();
        selectedApps.clear();
        if (domainInputEl) domainInputEl.value = "";
        await refreshAll();
      }
      saveAllBtn.textContent = prevTxt;
      updateBatchButtons();
    });
  }

  let delGroupInFlight = false;
  if (delGroupBtn) {
    delGroupBtn.addEventListener("click", async () => {
      if (delGroupInFlight) return;
      const grp = customGroups.find((g) => g.name === activeGroup);
      if (!grp) return;
      const tCnt = tagRules.filter((r) => r.target === grp.name).length;
      const aCnt = appRules.filter((r) => r.target === grp.name).length;
      const dCnt = domainRules.filter((r) => r.target === grp.name).length;
      if (tCnt > 0 || aCnt > 0 || dCnt > 0) {
        const msg = `Удалить группу «${grp.name}» вместе со всеми правилами (${tCnt} тег., ${aCnt} прил., ${dCnt} дом.)?`;
        const confirmed = await openConfirmModal({
          title: "Удалить группу?",
          message: msg,
          confirmText: "Удалить",
          cancelText: "Отмена"
        });
        if (!confirmed) return;
      }
      delGroupInFlight = true;
      try {
        const flag = tCnt > 0 || aCnt > 0 || dCnt > 0 ? " --cascade" : "";
        const ok = await runAct(`groups-del '${escSh(grp.name)}'${flag}`, 30000, delGroupBtn, "restarting");
        if (ok) {
          activeGroup = "🌍 Мир";
          await refreshAll();
        }
      } finally {
        delGroupInFlight = false;
      }
    });
  }

  if (editGroupBtn) {
    editGroupBtn.addEventListener("click", () => {
      const grp = customGroups.find((g) => g.name === activeGroup);
      if (!grp || !modalEl) return;
      const titleEl = $("ngModalTitle");
      if (titleEl) titleEl.textContent = `Редактировать: ${grp.name}`;
      if (cgAddBtn) cgAddBtn.textContent = "Сохранить";
      if (cgNameEl) { cgNameEl.value = grp.name; cgNameEl.readOnly = true; }
      if (cgTypeEl) cgTypeEl.value = grp.type || "select";
      if (cgFilterEl) cgFilterEl.value = grp.filter || "";
      modalEl.hidden = false;
    });
  }

  if (ngCloseBtn && modalEl) {
    ngCloseBtn.addEventListener("click", () => {
      modalEl.hidden = true;
      if (cgNameEl) cgNameEl.readOnly = false;
    });
    modalEl.addEventListener("click", (e) => {
      if (e.target === modalEl) {
        modalEl.hidden = true;
        if (cgNameEl) cgNameEl.readOnly = false;
      }
    });
  }

  if (cgAddBtn && cgNameEl && cgTypeEl) {
    cgAddBtn.addEventListener("click", async () => {
      const name = cgNameEl.value.trim();
      const type = cgTypeEl.value || "select";
      const flt = cgFilterEl ? cgFilterEl.value.trim() : "";
      if (!name) {
        toast("Введите название группы", "err");
        return;
      }
      const ok = await runAct(`groups-add '${escSh(name)}' '${escSh(type)}' '${escSh(flt)}'`, 30000, cgAddBtn, "restarting");
      if (ok) {
        cgNameEl.value = "";
        cgNameEl.readOnly = false;
        if (cgFilterEl) cgFilterEl.value = "";
        if (modalEl) modalEl.hidden = true;
        activeGroup = name;
        await refreshAll();
      }
    });
  }

  if (syncBtn) {
    syncBtn.addEventListener("click", async () => {
      await runAct("geo-sync", 30000, syncBtn);
      await searchGeoTags(searchEl ? searchEl.value.trim() : "");
    });
  }

  if (searchEl) {
    searchEl.addEventListener("input", () => {
      if (searchTimer) clearTimeout(searchTimer);
      searchTimer = setTimeout(() => searchGeoTags(searchEl.value.trim()), 250);
    });
  }

  window.addEventListener("nb:rules-refresh", () => { refreshAll(); });
  refreshAll();
  searchGeoTags("");
})();

// ---- Active Tethering / Hotspot / USB Clients Card ----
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
      zbBtn.textContent = "Zashboard";
      zbBtn.title = "Скопировать IP и открыть Zashboard";
      zbBtn.onclick = async () => {
        vib();
        await copyText(c.ip);
        showToast(`IP ${c.ip} скопирован — вставь в Connections`, "ok");
        await ksuExec(`${ACT} open-ui`, 15000);
      };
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

  pollTether();
  const rBtn = $("refreshBtn");
  if (rBtn) rBtn.addEventListener("click", () => pollTether());
  setInterval(() => {
    if (document.visibilityState === "visible" && state.tab === "overview") pollTether();
  }, 5000);
})();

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
