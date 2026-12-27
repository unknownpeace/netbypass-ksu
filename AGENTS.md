# AGENTS.md — NetBypass KSU

Context for AI agents working on `netbypass-ksu` (KernelSU / APatch module for Android).

## Architecture (at a glance)
- **Dual engine:** `Mihomo Meta` (`MetaTun` 198.18.0.1/30, DNS on `0.0.0.0:10553`, API on `127.0.0.1:9090`, no VPN key icon) + `Zapret2` (`nfqws2` on `NFQUEUE 200`, `fwmark 0x40000000`).
- **Entry points:**
  - `action.sh` — CLI/WebUI dispatcher (`start`/`restart`, `reload-z2`, `fwmark-sync`, `tether-*`, `groups-*`, `rules-*`, `app-rules-*`, `domain-rules-*`, `dns-*`, `backup-apply`, `bridge-check`). Lazily sources `scripts/diag.sh` for `diag`, `net-probe`, `tether-info`, `logs-tail`/`logs-clear`.
  - `scripts/diag.sh` — 4-layer `net_probe_block()` (`MODE=ISP_RAW`, `PROBE_UID=9996:3003`, `ip rule pref 8988`, checks RU `ya.ru`/`vk.com`, L3 raw IP `1.1.1.1`, 40 KB `speed.cloudflare.com`, RST/TLS → `OK`/`TSPU_16KB`/`TSPU_RST`/`WHITELIST`/`OFFLINE`/`PARTIAL`, completely separate from `test_strategies.sh` `9998`/`8989`), `run_diag()`, `run_logs_tail()`, `run_logs_clear()`, `run_tether_info()` (with live `MH_API=1`/`MH_CONN=`).
  - `scripts/mihomo.sh` — `render_mh_cfg()`, `mh_hot_reload [--skip-render]`, geo tag catalog sync (`geo_tags_sync`), CRUD for custom groups/rules/apps/domains.
  - `scripts/firewall.sh` — `ZAPRET2_POST`, `MH_DNS_GUARD` (`INPUT`), `MH_LOCAL_DNS`, `MH_BLOCK6`, `MH_TETHER*` (keeps `MH_TETHER_NAT` empty without `MASQUERADE -o MetaTun` so Mihomo sees real client `sourceIP`s and `tether_ensure()` stays idempotent), `fwmark-sync`, `tether-start`/`tether-stop`/`tether-ensure`/`z2-stop`/`quic-sync`.
  - `scripts/watchdog.sh` — event-driven (`ip monitor link rule` via FIFO) Wi-Fi ↔ LTE preset switching, core recovery, `fwmark-sync`, `tether-ensure`/`tether-stop`. During `BYPASS` benchmark (`test.pid` + `test.bypass`), skips restarts and `AUTO_NET` reloads while keeping `fwmark-sync` and `tether-ensure`/`tether-stop` active.
  - `scripts/test_strategies.sh` — DPI strategy benchmark. When Mihomo is running and `busybox setuidgid` + `bin/curl` are available, runs in **BYPASS mode** (isolated `nfqws2` on `NFQUEUE 201` + `uid 9998:3003` + `ip rule pref 8989`, writes `test.bypass`, plus `RETURN` for `uid 9998` at the top of `ZAPRET2_POST` to avoid double-queueing `201 → 200`). Reports `OK/FAIL(code:ms)` per target (`TMO`, `TLS`, `RST`, `DNS`, `CON`, `HTTP<code>`, `SZ<bytes>`).
  - `scripts/common.sh` — shared helpers (`wifi_active`, `has_tether_iface`, `find_busybox`, `find_curl`, `acquire_lock`, `rotate_log`, `update_ksu_desc()` using `ksud module config set override.description`).
  - `webroot/` — buildless pure HTML/CSS/JS WebUI (`Tactical Aurora OLED`, **no Zashboard**), see nested `webroot/AGENTS.md` and `webroot/dashboard/AGENTS.md`. 3 bottom tabs (`Обзор`, `Панель` with 8 subtabs `Группы`/`Анализатор`/`Клиенты`/`Правила`/`Узлы`/`DPI`/`Мост`/`Приложения`, `Система` with `Статус`/`Настройки`/`Логи`). Client-side `localStorage` stores `nb_fav_presets` (`★`) and `nb_preset_aliases` (`✎`).
  - Backup v2 export/import (`webroot/app.js`) includes `proxyDoh`, `directDoh`, `favPresets`, and `presetAliases` alongside groups, rules, nodes, DPI profiles, bridge, and app filter. Imports require `openConfirmModal`.
  - `mcp/` — optional standalone Go MCP server (`v0.5.0`, zero external dependencies, `67` tools / `43` read-only, `3` resources, `3` prompts, standard `ToolAnnotations`, `--read-only`, `Origin`/`Host` loopback guard, embedded `zapret2_docs.md`, `manifest.sha256` snapshots, `mcp_tx.json` Transaction Guard + `service.sh` boot recovery, Dead-Man's Switch auto-rollback). See `mcp/README.md` and `mcp/SKILL.md`. Managed via `action.sh mcp-enabled {0|1}` / `mcp-status` / `mcp-port` / `mcp-token-rotate` (`MCP_ENABLED=0` default, loopback-only `127.0.0.1:8791` with Bearer token in `mcp.token` `0600`).

## Runtime State (survives OTA & ZIP reinstalls)
All user data lives in `/data/adb/netbypass_ksu/` (`0700`, files `0600`):
- `sub.url`, `nodes.txt`, `config.yaml` (rendered), `geo_tags.cache`
- `custom_groups.conf` (`name|type|filter`)
- `custom_rules.conf` (`type|tag|target`, where `type` is `geosite` or `geoip`)
- `app_rules.conf` (`package|target`) — `find-process-mode` is automatically `strict` when non-empty and `off` when empty
- `domain_rules.conf` (`DOMAIN-SUFFIX|IP-CIDR|value|target`)
- Logs: `mihomo.log` (`log-level: error`), `mihomo_check.log` (`mihomo -t` output — NEVER overwrite `mihomo.log` with `mihomo -t`), `zapret2.log`, `watchdog.log`, `service.log`, `update.log`, `test.log`, `dryrun.log`.

## Clean Defaults & Rule Hierarchy (top → bottom, first match wins)
`config/config.template.yaml` intentionally ships **minimal** (no hardcoded RU lists or thematic proxy groups):
1. `geoip-private`, `geosite-private`, subscription host → `DIRECT`
2. `hagezi-pro` → `🛡 Фильтр` (`REJECT` / `PASS`)
3. User `domain_rules.conf` (`DOMAIN-SUFFIX`, `IP-CIDR` with `no-resolve`)
4. User `app_rules.conf` (`PROCESS-NAME`)
5. User `custom_rules.conf` (`RULE-SET,custom-...`)
6. `MATCH,🌍 Мир`

All HTTP `rule-providers` include `proxy: "🌍 Мир"`. `⚡ Auto-Best` excludes specialty nodes (`🇷🇺|RU|RUS|Russia|Россия|🎮|Gaming|🤖|🎵|TikTok|🧲|Torrent|Торренты|⛔️|📰|Новости|Бот:|Автовыбор`).

## Key Gotchas (learned on Android 16 / mksh / toybox)
- **Hot-reload `SAFE_PATHS`:** Mihomo rejects `PUT /configs?force=true` on `/data/adb/netbypass_ksu/config.yaml`. `mh_hot_reload()` copies it temporarily to `$CFG_DIR/.runtime_reload.yaml` (`0600`), calls the API, and deletes the copy immediately.
- **mksh `IFS=","`:** never leave `IFS=","` active when expanding multi-word commands like `$T` (`iptables -w 5 -t mangle`). Use `tr ',' ' '` instead.
- **awk `gsub` and `&`:** avoid `&` inside `gsub()` replacements (it expands the matched text across `awk` variants). Use `index()` + `substr()` instead (see bridge DoH rewrite in `scripts/mihomo.sh`).
- **`has_tether_iface()`:** do NOT test `[ -d /sys/class/net/rndis* ]` alone — `rndis0` can stay `DOWN` with no IPv4 after disabling USB tether. Always check for an active IPv4 address (`ip -4 -o addr show dev ... | grep -q 'inet '`).
- **`update.sh` ordering & safety:** keep updates **self-contained** (no `updateJson=` in `module.prop`). In `all` mode, run `update_presets` **first** (before stopping `mihomo`/`nfqws2`). Never overwrite core `bol-van/zapret2` Lua files in `update_presets()`. Verify `scriptsSha256`, keep `scripts/mihomo.sh` & `scripts/diag.sh` in archive checks, preserve `0755` on `webroot/` subdirs, and swap `webroot/` atomically (`webroot.new` → `webroot.bak` → `webroot`).
- **WebUI toggles (`runToggleOptimistic`):** quick toggles (`boot`, `watchdog`, `autonet`, `voice-udp`, `quic-block`) update UI immediately without global `setBusy(true)` or full `refresh()`, rolling back on `errno !== 0`.
- **Hot-reload vs `watchdog.sh`:** after editing `scripts/common.sh`, restart `watchdog.sh` so the long-running process picks up new helper functions.
- **Verification commands:** `sh -n action.sh service.sh customize.sh uninstall.sh update.sh scripts/*.sh`, `find webroot -name '*.js' -exec node --check {} +`. CI (`.github/workflows/ci.yml`) also runs LF checks, `module.prop` validation, non-blocking `shellcheck`, and `mihomo -t`.
- **HTML/JS IDs:** keep all `id="..."` referenced by `$("...")` in `webroot/**/*.js` in sync with `webroot/index.html`.
- **POSIX `sh` scoping:** no `local` keyword — prefix temp variables in helpers to avoid clobbering callers (e.g., `render_mh_cfg()`).
- **Go MCP build target (`GOOS=android`):** always compile `mcp/` with `CGO_ENABLED=0 GOOS=android GOARCH=arm64`. `GOOS=linux` triggers `SIGSYS` on `faccessat2` under Android seccomp inside `os/exec.LookPath`.
- **`mcp/` secret hygiene:** `action.sh ui-state` must only expose `MCP_ENABLED`, `MCP_PORT`, `MCP_RUNNING`, `MCP_PID`, and `MCP_HAS_TOKEN` — never `mcp.token`. Non-secret snapshots live in `mcp_snapshots/` (max 10) and audit logs in `mcp_audit.log` (`0600`).

## Git & Release Conventions
- **Never commit or print:** subscription URLs/tokens, `sub.url`, `nodes.txt`, `config.yaml`, `config/cache.db` (gitignored), GitHub PATs, or proxy credentials.
- **Never switch active Mihomo proxy groups** (especially `Свобода нейросетям`, `Мультимедиа`/YouTube, `Игры`, `Связь`) during automated tests.
- Release workflow (`.github/workflows/release.yml`) triggers on `v*` tags, Monday schedule (`03:00 UTC`, updating the `weekly` prerelease), or `workflow_dispatch`; builds `netbypass_ksu.zip`, `netbypass_ksu.zip.sha256`, `netbypass_scripts.tar.gz`, and `update.json` (with `scriptsSha256`, no Zashboard) using the latest upstream `mihomo`, `nfqws2`, `static-curl`, and presets, recording bundled versions in `config/versions.env`.
- Always keep `module.prop` (`version` / `versionCode`) in sync with released tags so OTA updates never downgrade newer local scripts.
