# `netbypass-mcp` (`v0.5.0`)

Standalone static Go MCP server for **NetBypass KSU** (`v2.58+` / `feat/native-dashboard`).
- **0 external Go dependencies** (pure stdlib + `//go:embed zapret2_docs.md`).
- **0 Python / Node.js / Termux runtime requirements** on Android.
- **~7.8 MB** static binary, **~10–12 MB** RSS when running, **0% idle CPU**, **0 MB** when closed in `stdio` mode.

## Build (Termux / Android `arm64`)
> **Important:** Always use `GOOS=android` (not `GOOS=linux`) so Go avoids Linux-only `faccessat2` syscalls blocked by Android seccomp.
```bash
cd mcp
CGO_ENABLED=0 GOOS=android GOARCH=arm64 go build -ldflags="-s -w" -o ../bin/netbypass-mcp .
```

## Run Modes
- **`stdio` (default — 0 open ports, 0% background overhead):**
  ```bash
  ./bin/netbypass-mcp
  ```
- **Optional loopback-only HTTP (requires bearer token file, min 16 chars):**
  ```bash
  ./bin/netbypass-mcp --http 127.0.0.1:8791 --token-file /data/adb/netbypass_ksu/mcp.token
  ```

### Example MCP Client Config
```json
{
  "mcpServers": {
    "netbypass": {
      "command": "/data/adb/modules/netbypass_ksu/bin/netbypass-mcp"
    }
  }
}
```

## Capabilities (`67` tools / `43` read-only · `3` resources · `3` prompts)

| Area / WebUI Tab | Tools |
| :--- | :--- |
| **Overview / System → Status** | `nb_capabilities`, `nb_status`, `nb_evidence_bundle`, `nb_drift_check`, `nb_dualstack_divergence`, `nb_mtu_path_probe`, `nb_speed_test`, `nb_net_probe`, `nb_whitelist_check`, `nb_leak_audit`, `nb_health_timeline`, `nb_deadman_status`, `nb_diag_summary`, `nb_service_control` |
| **Panel → Groups** | `nb_proxy_groups`, `nb_proxy_select` (Unicode/Cyrillic OK), `nb_proxy_ping`, `nb_group_benchmark` |
| **Panel → Analyzer** | `nb_connections`, `nb_connections_summary`, `nb_connections_close_all`, `nb_connection_close`, `nb_explain_host`, `nb_analyzer_sample` |
| **Panel → Clients** | `nb_tether_info`, `nb_client_summary`, `nb_client_reset` |
| **Panel → Rules** | `nb_rules_overview`, `nb_rule_shadow_linter`, `nb_geo_search`, `nb_group_manage`, `nb_domain_rule_set`, `nb_app_rule_set`, `nb_geo_rule_set` (all support `add`/`update`/`delete`) |
| **Panel → Nodes** | `nb_sub_summary`, `nb_nodes_health`, `nb_sub_ua_set` |
| **Panel → DPI (`nfqws2`)** | `nb_dpi_presets`, `nb_preset_compare`, `nb_dpi_docs`, `nb_dpi_save_preset`, `nb_dpi_set_preset`, `nb_dpi_toggle`, `nb_dpi_benchmark`, `nb_dpi_auto_tune`, `nb_strategy_regression`, `nb_test_status`, `nb_bench_history` |
| **Panel → Bridge** | `nb_bridge_check`, `nb_bridge_set` (mandatory pre-flight reachability check) |
| **Panel → Apps** | `nb_apps_list`, `nb_app_filter_set`, `nb_app_filter_patch` (add/remove incl. Work Profile `10:pkg`) |
| **System → Settings / Logs** | `nb_dns_get`, `nb_dns_set`, `nb_daemon_toggle`, `nb_ui_prefs_get`, `nb_ui_prefs_set`, `nb_update_check`, `nb_update_status`, `nb_backup_export_safe`, `nb_backup_restore_safe`, `nb_snapshots_list`, `nb_rollback`, `nb_logs_tail` (`logName` filter), `nb_logs_clear` |

- **Resources:** `netbypass://status`, `netbypass://capabilities`, `netbypass://zapret2-docs`
- **Prompts:** `diagnose-site`, `audit-leaks`, `synthesize-dpi`

## Security Model
- **Secrets never exposed:** `sub.url`, `nodes.txt` URIs, `LOCAL_PROXY_USER`/`PASS`, and raw `config.yaml` are never returned or logged.
- **Snapshots & Audit:** Non-secret snapshots in `/data/adb/netbypass_ksu/mcp_snapshots/` (ring buffer of 10), mutation audit log in `/data/adb/netbypass_ksu/mcp_audit.log` (`0600`), benchmark history in `/data/adb/netbypass_ksu/mcp_bench_history.jsonl` (`0600`).
- **Safe defaults:** `dryRun: true` on rule, DNS, app filter, bridge, preset-save, benchmark-start, close-all, backup-restore, and rollback tools.
- **Deny-list:** `uninstall.sh`, `net-reset`, full secret `backup-apply`, internal `bench-*` helpers, blocking `test`/`update`.

For AI agent operating procedures, see [SKILL.md](SKILL.md).
