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
        img.src = `ksu://icon/${encodeURIComponent(a.pkg)}`;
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
      if (state.busy) return;
      const prevTxt = saveAllBtn.textContent;
      saveAllBtn.disabled = true;
      saveAllBtn.textContent = "Сохраняю...";
      await yieldToPaint();
      if (state.busy) {
        saveAllBtn.textContent = prevTxt;
        updateBatchButtons();
        return;
      }
      let okAll = true;
      let anyOk = false;
      const logs = [];
      for (const c of cmds) {
        const res = await ksuExec(`${ACT} ${c}`, 45000);
        const msg = (res.stdout || res.stderr || "").trim();
        if (msg) logs.push(msg);
        if (res.errno !== 0) {
          okAll = false;
          break;
        }
        anyOk = true;
      }
      setOut(logs.join("\n") || (okAll ? "[OK]" : "[ERR]"));
      showToast(okAll ? `Добавлено в «${activeGroup}»` : "Ошибка сохранения (см. Консоль)", okAll ? "ok" : "err");
      if (okAll) {
        selectedTags.clear();
        selectedApps.clear();
        if (domainInputEl) domainInputEl.value = "";
      }
      if (anyOk) await refreshAll();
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
        showToast("Введите название группы", "err");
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
