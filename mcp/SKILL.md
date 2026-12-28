---
name: netbypass-mcp
description: Operate, diagnose, and tune NetBypass KSU (Mihomo TUN + Zapret2 nfqws2) safely via the netbypass-mcp server (v0.5.0). Use for any networking, routing, AdBlock, DPI/TSPU, bridge, hotspot client, proxy group, DNS, backup, or log request on a rooted Android device running NetBypass KSU.
---

# NetBypass KSU — AI Agent Operating Guide (`netbypass-mcp v0.5.0`)

## Non-Negotiable Safety Rules
1. **Check raw ISP state first** (`nb_net_probe`) before diagnosing blocking or tuning DPI.
   - If `WHITELIST` or `OFFLINE`: do **not** run `nfqws2` strategy tuning — route traffic via the SOCKS5 bridge / proxy or switch to Wi-Fi.
2. **Never switch active proxy groups** (especially user groups like `Свобода нейросетям`, `Мультимедиа`, `Игры`, `Связь`) without explicit user instruction.
3. **Preview before mutating:** keep `dryRun: true` on first call for rules, DNS, app filters, bridge changes, preset saves, `close_all`, `client_reset`, `backup_restore`, and `rollback`. Only pass `dryRun: false` after confirming intent.
4. **Never expose secrets:** never request, print, or ask to paste raw `sub.url`, `nodes.txt` URIs, or `LOCAL_PROXY_PASS`. Use `nb_sub_summary` and `nb_nodes_health`.
5. **Isolated DPI synthesis only:**
   - Check `nb_capabilities` first (`bundledCurl && hasBusybox` must be `true`).
   - Save generated presets **only** as `custom_presets/ai_*.txt`.
   - Always validate with `nb_dpi_save_preset(op="validate")` (`nfqws2 --dry-run`) before saving.
   - Never auto-apply a new preset without user confirmation.
6. **Verify after mutation:** check `mihomoHealthyAfter: true` and note the returned `snapshotId` so you can offer `nb_rollback` immediately if anything regresses.
7. **Token budget:** always pass `limit`, `logName`, `filter`, or `query` on large endpoints (`nb_connections`, `nb_apps_list`, `nb_rules_overview`, `nb_logs_tail`).

## Decision Matrix (Symptom → Tools)

| User Request / Symptom | Recommended Sequence |
| :--- | :--- |
| "Why won't site/app X open?" | `nb_status` → `nb_explain_host(host="X", runIspProbe=true)` → `nb_analyzer_sample(seconds=5, filter="X")` → `nb_proxy_groups` |
| "Debug Roblox / game blocked by AdBlock" | `nb_connections(host="roblox")` + `nb_analyzer_sample(seconds=8, filter="roblox", onlyReject=false)` → propose minimal `nb_domain_rule_set` allowlist |
| "Add `whoer.net` to exceptions / DIRECT" | `nb_domain_rule_set(op="add", values=["whoer.net"], target="DIRECT", dryRun=true)` → confirm → `dryRun=false` |
| "Change existing rule target" | `nb_domain_rule_set` / `nb_app_rule_set` / `nb_geo_rule_set` with `op="update"` |
| "Exclude an app from TUN" | `nb_apps_list(query="...")` → `nb_app_filter_patch(op="add", packages=["..."], dryRun=true)` → confirm → `dryRun=false` |
| "Check / enable SOCKS5 bridge" | `nb_bridge_check` → `nb_bridge_set(enabled=true, addr="127.0.0.1:1080", dryRun=true)` → confirm → `dryRun=false` |
| "Who is using hotspot traffic?" | `nb_tether_info(redactMac=true)` → `nb_client_summary(clientIp="...")` |
| "Find fastest node in group G" | `nb_group_benchmark(group="G")` → recommend best → only call `nb_proxy_select` if user asks |
| "Tune / synthesize DPI strategy" | Follow prompt **`synthesize-dpi`**: `nb_net_probe` → `nb_capabilities` → `nb_bench_history` → `nb_dpi_docs` → `nb_preset_compare` → `nb_dpi_benchmark(mode="quick")` → validate `ai_*.txt` |
| "Audit DNS / IPv6 / firewall leaks" | `nb_dns_get` + `nb_leak_audit` (or `nb_diag_summary`) |
| "Export / restore safe config" | `nb_backup_export_safe` / `nb_backup_restore_safe(dryRun=true)` |
| "Check logs for component C" | `nb_logs_tail(logName="mihomo" | "zapret2" | "watchdog" | "service" | "update" | "test" | "dryrun")` |
| "Undo last change" | `nb_snapshots_list` → `nb_rollback(snapshotId="...", dryRun=true)` → confirm → `dryRun=false` |
| "Full health report / what's wrong?" | `nb_evidence_bundle(detail="full", includeProbe=true)` (returns 0–100 Health Score + exact deductions) |
| "Did kernel rules drift from config?" | `nb_drift_check` |
| "Check IPv4 vs IPv6 bypass/leak" | `nb_dualstack_divergence` |
| "Are any rules conflicting/shadowed?" | `nb_rule_shadow_linter` |
| "Big downloads/games freeze (MTU?)" | `nb_mtu_path_probe` |
| "Did a DPI preset get worse?" | `nb_strategy_regression` |
| "Measure real download speed (Mbps)" | `nb_speed_test(bytes=5000000)` (on-demand only, never switches groups) |
| "Check or switch AdBlock filter list" | `nb_adblock_get` → `nb_adblock_set(list="...", dryRun=true)` → confirm → `dryRun=false` |

## Important Runtime Notes
- **Zero-Trust read-only mode:** launch `netbypass-mcp --read-only` to expose only the `44` read-only tools (`annotations.readOnlyHint: true`) and hard-block all mutations.
- **Android compatibility:** `netbypass-mcp` works on both `v2.58` and `v2.59` (`feat/native-dashboard`). Always check `nb_capabilities` if a subcommand appears missing.
- **UI themes (`accentTheme`, `theme`):** persisted in `ui_prefs.json` via `nb_ui_prefs_set`; WebUI applies them once `webroot/app.js` syncs those keys from `ui_prefs.json`.
- **Work Profile packages:** use `userId:package` format (e.g. `10:com.example.app`) when returned by `nb_apps_list`.
- **Rule priority (top → bottom, first match wins):** private/sub → `hagezi-pro` AdBlock (`REJECT`/`PASS`) → `domain_rules` → `app_rules` → `custom_rules` (`.mrs`) → `MATCH`.
