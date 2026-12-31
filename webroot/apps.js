/* Installed apps loader, App Filter UI & Bridge app picker */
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
    if (box) {
      box.innerHTML = "";
      const h = document.createElement("div");
      h.className = "hint";
      h.textContent = `Ошибка загрузки: ${String(err)}`;
      box.appendChild(h);
    }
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
    img.src = `ksu://icon/${encodeURIComponent(pkg)}`;
    img.onerror = () => {
      const fb = document.createElement("span");
      fb.id = "lpAppIcon";
      fb.className = "app-icon-fb";
      fb.textContent = ch;
      img.replaceWith(fb);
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
      img.src = `ksu://icon/${encodeURIComponent(app.pkg)}`;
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

