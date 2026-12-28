package main

import (
	"bufio"
	"crypto/subtle"
	"encoding/json"
	"flag"
	"fmt"
	"net/http"
	"os"
	"strings"
)

const (
	serverName             = "netbypass-mcp"
	serverVersion          = "0.5.0"
	defaultProtocolVersion = "2024-11-05"
)

type toolAnnotations struct {
	ReadOnlyHint    bool `json:"readOnlyHint"`
	DestructiveHint bool `json:"destructiveHint"`
	IdempotentHint  bool `json:"idempotentHint"`
	OpenWorldHint   bool `json:"openWorldHint"`
}

type toolDef struct {
	Name        string          `json:"name"`
	Description string          `json:"description"`
	InputSchema map[string]any  `json:"inputSchema"`
	Annotations toolAnnotations `json:"annotations"`
	Handler     func(args map[string]any) (any, bool) `json:"-"`
}

type resourceDef struct {
	URI         string `json:"uri"`
	Name        string `json:"name"`
	Description string `json:"description"`
	MimeType    string `json:"mimeType"`
	Read        func() (any, bool) `json:"-"`
}

type promptArg struct {
	Name        string `json:"name"`
	Description string `json:"description"`
	Required    bool   `json:"required"`
}

type promptDef struct {
	Name        string      `json:"name"`
	Description string      `json:"description"`
	Arguments   []promptArg `json:"arguments"`
	Build       func(args map[string]any) map[string]any `json:"-"`
}

var (
	tools = []toolDef{
		// Tier 1: Read-Only
		{Name: "nb_capabilities", Description: "Detect installed NetBypass KSU version, Mihomo API status, NFQUEUE readiness, BYPASS prerequisites, and supported action.sh subcommands.", InputSchema: objSchema(nil, nil), Handler: toolCapabilities},
		{Name: "nb_status", Description: "Get sanitized live status of Mihomo, nfqws2, RSS memory, active Wi-Fi/Mobile DPI presets, toggles, and active connection count (no secrets).", InputSchema: objSchema(nil, nil), Handler: toolStatus},
		{Name: "nb_net_probe", Description: "Run 4-layer ISP_RAW probe (uid 9996, bypasses TUN & nfqws2) to classify raw ISP state: OK, TSPU_16KB, TSPU_RST, WHITELIST, OFFLINE, or PARTIAL.", InputSchema: objSchema(nil, nil), Handler: toolNetProbe},
		{Name: "nb_tether_info", Description: "Inspect Hotspot/USB tether interfaces (ap0/rndis0), connected clients, traffic counters, and Mihomo connection counts.", InputSchema: objSchema(map[string]any{"redactMac": boolProp("Mask last 3 octets of client MAC (default true).")}, nil), Handler: toolTetherInfo},
		{Name: "nb_connections", Description: "List active Mihomo connections sorted by traffic volume with clientIp/host filtering and token-budget limit.", InputSchema: objSchema(map[string]any{"clientIp": strProp("Filter by source IP."), "host": strProp("Substring filter for host/destination IP."), "limit": intProp("Max results (default 50, max 200).")}, nil), Handler: toolConnections},
		{Name: "nb_proxy_groups", Description: "List Mihomo proxy groups (Selector, URLTest, Fallback), active selection, and provider health summaries (no secret URLs).", InputSchema: objSchema(nil, nil), Handler: toolProxyGroups},
		{Name: "nb_sub_summary", Description: "Get subscription quota, node counts, and protocol breakdown without exposing sub.url or raw proxy URIs.", InputSchema: objSchema(nil, nil), Handler: toolSubSummary},
		{Name: "nb_rules_overview", Description: "List custom groups, geo rules, app rules, domain rules, and paginated live Mihomo GET /rules.", InputSchema: objSchema(map[string]any{"liveLimit": intProp("Max live rules (default 60)."), "offset": intProp("Offset into live rules.")}, nil), Handler: toolRulesOverview},
		{Name: "nb_geo_search", Description: "Search cached MetaCubeX .mrs geosite/geoip tags.", InputSchema: objSchema(map[string]any{"query": strProp("Search substring.")}, nil), Handler: toolGeoSearch},
		{Name: "nb_apps_list", Description: "List installed Android packages and current MetaTun app filter.", InputSchema: objSchema(map[string]any{"query": strProp("Package substring filter."), "includeSystem": boolProp("Include system apps."), "limit": intProp("Max apps (default 100).")}, nil), Handler: toolAppsList},
		{Name: "nb_dpi_presets", Description: "List Zapret2/nfqws2 presets, active Wi-Fi/Mobile assignments, ui_prefs, and optionally read one .txt preset.", InputSchema: objSchema(map[string]any{"presetName": strProp("Optional .txt preset filename.")}, nil), Handler: toolDpiPresets},
		{Name: "nb_preset_compare", Description: "Compare two nfqws2 .txt presets and return lines unique to each.", InputSchema: objSchema(map[string]any{"presetA": strProp("First .txt preset."), "presetB": strProp("Second .txt preset.")}, []string{"presetA", "presetB"}), Handler: toolPresetCompare},
		{Name: "nb_dns_get", Description: "Read configured proxy and direct DoH/DoT DNS servers.", InputSchema: objSchema(nil, nil), Handler: toolDnsGet},
		{Name: "nb_adblock_get", Description: "Read active AdBlock list ID and which .mrs presets are cached locally on disk.", InputSchema: objSchema(nil, nil), Handler: toolAdblockGet},
		{Name: "nb_bridge_check", Description: "Check reachability of local SOCKS5 upstream bridge.", InputSchema: objSchema(map[string]any{"addr": strProp("Optional host:port.")}, nil), Handler: toolBridgeCheck},
		{Name: "nb_logs_tail", Description: "Return redacted tails of module logs (optional logName filter).", InputSchema: objSchema(map[string]any{"logName": strProp("all, mihomo, zapret2, watchdog, service, update, test, or dryrun."), "maxChars": intProp("Max characters (default 6000).")}, nil), Handler: toolLogsTail},
		{Name: "nb_test_status", Description: "Check DPI benchmark status (RUNNING/IDLE), progress, and redacted log tail.", InputSchema: objSchema(nil, nil), Handler: func(_ map[string]any) (any, bool) { return toolJobStatus("test") }},
		{Name: "nb_update_status", Description: "Check updater status (RUNNING/IDLE) and redacted log tail.", InputSchema: objSchema(nil, nil), Handler: func(_ map[string]any) (any, bool) { return toolJobStatus("update") }},
		{Name: "nb_leak_audit", Description: "Read-only audit of Android Private DNS, MH_DNS_GUARD, MH_LOCAL_DNS, MH_BLOCK6, ZAPRET2_POST, and key ip rules.", InputSchema: objSchema(nil, nil), Handler: toolLeakAudit},
		{Name: "nb_explain_host", Description: "Compound read-only tracer for a domain or IP across live connections, domain rules, live rules, AdBlock hits, and optional ISP_RAW probe.", InputSchema: objSchema(map[string]any{"host": strProp("Domain or IP."), "runIspProbe": boolProp("Run net-probe too.")}, []string{"host"}), Handler: toolExplainHost},
		{Name: "nb_snapshots_list", Description: "List non-secret MCP rollback snapshots stored in /data/adb/netbypass_ksu/mcp_snapshots.", InputSchema: objSchema(nil, nil), Handler: toolSnapshotsList},

		// Tier 2: Controlled Mutating (with snapshot, audit log, and dryRun defaults on config changes)
		{Name: "nb_domain_rule_set", Description: "Add, update, or delete domain/IP/CIDR routing rules (e.g., whoer.net -> DIRECT). Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"op": strProp("add, update, or delete (default add)."), "values": strArrProp("Domains, IPs, or CIDRs."), "target": strProp("Target group (e.g. DIRECT or Cyrillic group name)."), "dryRun": boolProp("Preview only without applying (default true).")}, []string{"values"}), Handler: toolDomainRuleSet},
		{Name: "nb_app_rule_set", Description: "Add, update, or delete per-app routing rules. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"op": strProp("add, update, or delete."), "packages": strArrProp("Android package names."), "target": strProp("Target group."), "dryRun": boolProp("Preview only (default true).")}, []string{"packages"}), Handler: toolAppRuleSet},
		{Name: "nb_geo_rule_set", Description: "Add, update, or delete geosite/geoip rules (format: geosite:tag or geoip:tag). Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"op": strProp("add, update, or delete."), "tags": strArrProp("Geo tags."), "target": strProp("Target group."), "dryRun": boolProp("Preview only (default true).")}, []string{"tags"}), Handler: toolGeoRuleSet},
		{Name: "nb_group_manage", Description: "Add or delete custom proxy groups (supports Unicode/Cyrillic names). Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"op": strProp("add or delete."), "name": strProp("Group name."), "type": strProp("select, url-test, or fallback."), "filter": strProp("Optional regex filter."), "cascade": boolProp("Allow cascading delete."), "dryRun": boolProp("Preview only (default true).")}, []string{"op", "name"}), Handler: toolGroupManage},
		{Name: "nb_proxy_select", Description: "Switch active node in a Mihomo Selector group (supports Cyrillic/spaces).", InputSchema: objSchema(map[string]any{"group": strProp("Selector group name."), "node": strProp("Target node name."), "dryRun": boolProp("Preview only (default false).")}, []string{"group", "node"}), Handler: toolProxySelect},
		{Name: "nb_proxy_ping", Description: "Measure latency of a Mihomo proxy node or provider node.", InputSchema: objSchema(map[string]any{"name": strProp("Proxy name."), "provider": strProp("Optional provider name."), "url": strProp("Optional test URL."), "timeoutMs": intProp("Timeout ms (default 5000).")}, []string{"name"}), Handler: toolProxyPing},
		{Name: "nb_connection_close", Description: "Close a single active Mihomo connection by ID.", InputSchema: objSchema(map[string]any{"id": strProp("Connection ID.")}, []string{"id"}), Handler: toolConnectionClose},
		{Name: "nb_dpi_set_preset", Description: "Switch active, wifi, mobile, or both Zapret2/nfqws2 presets.", InputSchema: objSchema(map[string]any{"scope": strProp("active, wifi, mobile, or both."), "preset": strProp("Preset filename for active/wifi/mobile."), "wifiPreset": strProp("Wi-Fi preset for scope=both."), "mobilePreset": strProp("Mobile preset for scope=both."), "dryRun": boolProp("Preview only (default false).")}, nil), Handler: toolDpiSetPreset},
		{Name: "nb_dpi_save_preset", Description: "Validate (nfqws2 --dry-run), save, or delete a custom Zapret2 preset. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"op": strProp("validate, save, or delete."), "name": strProp("Safe .txt filename."), "content": strProp("Preset body for save/validate."), "dryRun": boolProp("Preview/validate only (default true).")}, []string{"name"}), Handler: toolDpiSavePreset},
		{Name: "nb_dpi_toggle", Description: "Toggle z2-enabled, voice-udp, or quic-block.", InputSchema: objSchema(map[string]any{"setting": strProp("z2-enabled, voice-udp, or quic-block."), "enabled": boolProp("True to enable.")}, []string{"setting", "enabled"}), Handler: toolDpiToggle},
		{Name: "nb_daemon_toggle", Description: "Configure watchdog (0/1), autonet (0/1), or boot (auto/none).", InputSchema: objSchema(map[string]any{"setting": strProp("watchdog, autonet, or boot."), "value": strProp("0/1 or auto/none.")}, []string{"setting", "value"}), Handler: toolDaemonToggle},
		{Name: "nb_dns_set", Description: "Update proxy and direct DoH/DoT DNS servers. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"proxyDoh": strProp("Proxy DoH/DoT URL."), "directDoh": strProp("Direct DoH/DoT URL."), "dryRun": boolProp("Preview only (default true).")}, nil), Handler: toolDnsSet},
		{Name: "nb_adblock_set", Description: "Switch active AdBlock filter list (off, hagezi-pro, hagezi-proplus, hagezi-ultimate, adblock-full, adblock-lite, oisd-big, adguard-dns, 1hosts-lite) with optional force re-download. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"list": strProp("AdBlock preset ID."), "force": boolProp("Force re-download/convert even if cached (default false)."), "dryRun": boolProp("Preview only (default true).")}, []string{"list"}), Handler: toolAdblockSet},
		{Name: "nb_app_filter_set", Description: "Configure MetaTun app filter (off/exclude/include). Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"mode": strProp("off, exclude, or include."), "packages": strArrProp("Package names."), "dryRun": boolProp("Preview only (default true).")}, []string{"mode"}), Handler: toolAppFilterSet},
		{Name: "nb_service_control", Description: "Run start, stop, restart, reload-z2, reload-sub, fwmark-sync, or geo-sync.", InputSchema: objSchema(map[string]any{"action": strProp("Lifecycle action."), "dryRun": boolProp("Preview only (default false).")}, []string{"action"}), Handler: toolServiceControl},
		{Name: "nb_dpi_benchmark", Description: "Start (test-bg, strictly BYPASS-isolated) or stop (test-stop) DPI strategy benchmark. Start defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"action": strProp("start or stop."), "mode": strProp("quick or all."), "timeoutSec": intProp("Per-target timeout (2-8)."), "targets": strProp("Optional --targets= categories."), "domains": strProp("Optional space-separated --domains."), "dryRun": boolProp("Preview only for start (default true).")}, []string{"action"}), Handler: toolDpiBenchmark},
		{Name: "nb_update_check", Description: "Run non-destructive update check (update-bg --check).", InputSchema: objSchema(nil, nil), Handler: toolUpdateCheck},
		{Name: "nb_logs_clear", Description: "Truncate module logs.", InputSchema: objSchema(nil, nil), Handler: toolLogsClear},
		{Name: "nb_rollback", Description: "Restore a non-secret MCP snapshot by ID and hot-reload. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"snapshotId": strProp("Snapshot ID from nb_snapshots_list."), "dryRun": boolProp("Preview only (default true).")}, []string{"snapshotId"}), Handler: toolRollback},

		// v0.3.0: Closed-loop DPI docs, Live Analyzer, Full Tab Parity
		{Name: "nb_dpi_docs", Description: "Query live nfqws2 --help, installed zapret2/lua/*.lua functions, and embedded bol-van/zapret2 cheatsheet.", InputSchema: objSchema(map[string]any{"query": strProp("Optional search keyword."), "section": strProp("all, cheatsheet, help, or lua.")}, nil), Handler: toolDpiDocs},
		{Name: "nb_analyzer_sample", Description: "Sample live Mihomo GET /logs?level=info stream (2-10s, read-only) to catch AdBlock REJECTs and rule matches (e.g., Roblox/games).", InputSchema: objSchema(map[string]any{"seconds": intProp("Sample duration 2-10s (default 5)."), "filter": strProp("Optional substring filter."), "onlyReject": boolProp("Only return REJECT/drop events."), "maxEvents": intProp("Max events (default 80, max 200).")}, nil), Handler: toolAnalyzerSample},
		{Name: "nb_connections_summary", Description: "Return 3-color traffic split (ru/foreign/blocked), per-client counts, and top hosts.", InputSchema: objSchema(map[string]any{"clientIp": strProp("Optional filter by source IP.")}, nil), Handler: toolConnectionsSummary},
		{Name: "nb_connections_close_all", Description: "Close all active Mihomo connections. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"dryRun": boolProp("Preview count only (default true).")}, nil), Handler: toolConnectionsCloseAll},
		{Name: "nb_client_summary", Description: "Inspect top hosts, services, and traffic split for one connected client IP.", InputSchema: objSchema(map[string]any{"clientIp": strProp("Client IP (e.g., 198.18.0.1 or hotspot client).")}, []string{"clientIp"}), Handler: toolClientSummary},
		{Name: "nb_client_reset", Description: "Close active connections only for one client IP. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"clientIp": strProp("Client IP."), "dryRun": boolProp("Preview count only (default true).")}, []string{"clientIp"}), Handler: toolClientReset},
		{Name: "nb_group_benchmark", Description: "Ping nodes in a proxy group and recommend the lowest-latency node (read-only, never auto-switches).", InputSchema: objSchema(map[string]any{"group": strProp("Group name (supports Cyrillic)."), "timeoutMs": intProp("Per-node timeout ms (default 4000)."), "maxNodes": intProp("Max nodes to test (default 15, max 30).")}, []string{"group"}), Handler: toolGroupBenchmark},
		{Name: "nb_nodes_health", Description: "Summarize alive/dead provider nodes, protocol breakdown, and fastest nodes (no secret URIs).", InputSchema: objSchema(nil, nil), Handler: toolNodesHealth},
		{Name: "nb_sub_ua_set", Description: "Update subscription User-Agent (sub-ua). Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"userAgent": strProp("User-Agent string."), "dryRun": boolProp("Preview only (default true).")}, []string{"userAgent"}), Handler: toolSubUASet},
		{Name: "nb_bridge_set", Description: "Enable/disable local SOCKS5 upstream bridge with mandatory pre-flight reachability check (never echoes password). Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"enabled": boolProp("True to enable bridge."), "addr": strProp("host:port (e.g., 127.0.0.1:1080)."), "pkg": strProp("Optional excluded proxy app package."), "dryRun": boolProp("Preview and pre-check only (default true).")}, []string{"enabled"}), Handler: toolBridgeSet},
		{Name: "nb_app_filter_patch", Description: "Surgically add or remove packages in MetaTun app filter (supports Work Profile 10:pkg). Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"op": strProp("add or remove."), "packages": strArrProp("Package names."), "mode": strProp("Optional mode override (exclude/include)."), "dryRun": boolProp("Preview only (default true).")}, []string{"op", "packages"}), Handler: toolAppFilterPatch},
		{Name: "nb_bench_history", Description: "List, record, or clear DPI benchmark history (mcp_bench_history.jsonl, 0600).", InputSchema: objSchema(map[string]any{"op": strProp("list, record, or clear (default list)."), "limit": intProp("Max entries for list (default 20)."), "netType": strProp("wifi or mobile."), "preset": strProp("Preset filename."), "passed": intProp("Passed targets."), "total": intProp("Total targets."), "avgMs": intProp("Average latency ms."), "ispVerdict": strProp("ISP_RAW verdict."), "note": strProp("Optional note."), "dryRun": boolProp("Preview only for clear (default true).")}, nil), Handler: toolBenchHistory},
		{Name: "nb_ui_prefs_get", Description: "Read ui_prefs.json (favPresets, presetAliases, accentTheme, theme).", InputSchema: objSchema(nil, nil), Handler: toolUiPrefsGet},
		{Name: "nb_ui_prefs_set", Description: "Merge allowed keys into ui_prefs.json (favPresets, presetAliases, accentTheme, theme). Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"prefs": map[string]any{"type": "object", "description": "Keys to update."}, "dryRun": boolProp("Preview only (default true).")}, []string{"prefs"}), Handler: toolUiPrefsSet},
		{Name: "nb_diag_summary", Description: "In-memory sanitized diagnostic summary (status + leaks + bridge + redacted logs; writes nothing to /sdcard).", InputSchema: objSchema(nil, nil), Handler: toolDiagSummary},
		{Name: "nb_backup_export_safe", Description: "Export non-secret Backup v2 JSON (groups, rules, DNS, DPI, toggles, uiPrefs; excludes sub.url, nodes, passwords).", InputSchema: objSchema(nil, nil), Handler: toolBackupExportSafe},
		{Name: "nb_backup_restore_safe", Description: "Restore non-secret Backup v2 JSON (DNS, presets, uiPrefs) with automatic snapshot. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"backup": map[string]any{"type": "object", "description": "Safe backup object."}, "dryRun": boolProp("Preview only (default true).")}, []string{"backup"}), Handler: toolBackupRestoreSafe},

		// v0.4.0: Dead-Man's Switch status, App Profiler, Whitelist Check, Health Timeline, DPI Auto-Tune
		{Name: "nb_deadman_status", Description: "Inspect recent Dead-Man's Switch health checks and any automatic rollbacks.", InputSchema: objSchema(nil, nil), Handler: toolDeadmanStatus},
		{Name: "nb_app_profile", Description: "Profile a game or app (e.g., Roblox) over 2-15s: diffs new TCP/UDP connections, samples AdBlock REJECTs, and suggests domain/app rules (read-only).", InputSchema: objSchema(map[string]any{"query": strProp("Optional host/process substring (e.g. roblox)."), "seconds": intProp("Sample duration 2-15s (default 6)."), "maxEvents": intProp("Max log events (default 100).")}, nil), Handler: toolAppProfile},
		{Name: "nb_whitelist_check", Description: "Check whether the ISP whitelist is still active (ISP_RAW) and advise whether the local SOCKS5 bridge can be disabled.", InputSchema: objSchema(nil, nil), Handler: toolWhitelistCheck},
		{Name: "nb_health_timeline", Description: "Summarize watchdog/service/mihomo logs into net switches, restarts, error counts, recent events, and RSS memory.", InputSchema: objSchema(map[string]any{"limit": intProp("Max timeline events (default 40, max 120).")}, nil), Handler: toolHealthTimeline},
		{Name: "nb_dpi_auto_tune", Description: "One-call DPI tuning orchestrator: checks ISP_RAW (skips on WHITELIST/OFFLINE), verifies BYPASS readiness, shows bench history, and launches test-bg. Defaults to dryRun=true.", InputSchema: objSchema(map[string]any{"mode": strProp("quick or all (default quick)."), "targets": strProp("Optional --targets= categories."), "timeoutSec": intProp("Per-target timeout 2-8s (default 3)."), "dryRun": boolProp("Preview/pre-flight only (default true).")}, nil), Handler: toolDpiAutoTune},

		// v0.5.0: Evidence Bundle, Drift Check, Dual-stack Divergence, Rule Shadow Linter, Strategy Regression, PMTU Probe
		{Name: "nb_evidence_bundle", Description: "Collect one unified, timestamped, evidence-backed diagnostic bundle with transparent Health Score (0-100) and deductions.", InputSchema: objSchema(map[string]any{"detail": strProp("compact or full (default compact)."), "includeProbe": boolProp("Include ISP_RAW probe (~5-15s).")}, nil), Handler: toolEvidenceBundle},
		{Name: "nb_drift_check", Description: "Verify declared config (zapret2.conf, rule files, mcp_tx.json) against live kernel state (PIDs, iptables chains, ip rules, Mihomo /rules).", InputSchema: objSchema(nil, nil), Handler: toolDriftCheck},
		{Name: "nb_dualstack_divergence", Description: "Compare IPv4 vs IPv6 default routes, MetaTun addresses, and MH_BLOCK6 anti-leak posture.", InputSchema: objSchema(nil, nil), Handler: toolDualstackDivergence},
		{Name: "nb_rule_shadow_linter", Description: "Static first-match-wins linter detecting duplicate and shadowed domain/app rules.", InputSchema: objSchema(nil, nil), Handler: toolRuleShadowLinter},
		{Name: "nb_strategy_regression", Description: "Detect DPI strategy pass-rate regressions (>= 15% drop vs best historical score) from mcp_bench_history.jsonl.", InputSchema: objSchema(nil, nil), Handler: toolStrategyRegression},
		{Name: "nb_mtu_path_probe", Description: "Read-only ICMP DF-bit probe up to MetaTun MTU to diagnose PMTU blackholes.", InputSchema: objSchema(map[string]any{"target": strProp("Target IP or host (default 1.1.1.1).")}, nil), Handler: toolMtuPathProbe},
		{Name: "nb_speed_test", Description: "On-demand download throughput test via proof.ovh.net/cloudflare/hetzner (32KB stream, default 5MB, max 25MB). Optional group routes test cleanly via temp rule and auto-removes it.", InputSchema: objSchema(map[string]any{"bytes": intProp("Bytes to download (500000..25000000, default 5000000)."), "timeoutSec": intProp("Timeout seconds (5..45, default 20)."), "group": strProp("Optional group name to measure (never switches group).")}, nil), Handler: toolSpeedTest},
	}

	resources = []resourceDef{
		{URI: "netbypass://status", Name: "NetBypass Live Status", Description: "Sanitized live status of Mihomo, nfqws2, presets, and toggles.", MimeType: "application/json", Read: func() (any, bool) { return toolStatus(nil) }},
		{URI: "netbypass://capabilities", Name: "NetBypass Capabilities", Description: "Detected module version, runtime readiness, and supported subcommands.", MimeType: "application/json", Read: func() (any, bool) { return toolCapabilities(nil) }},
		{URI: "netbypass://zapret2-docs", Name: "Zapret2 (nfqws2) Reference", Description: "Compact bol-van/zapret2 cheatsheet + failure-code tuning table.", MimeType: "text/markdown", Read: func() (any, bool) { return zapret2Cheatsheet, false }},
	}

	prompts = []promptDef{
		{
			Name:        "diagnose-site",
			Description: "Run structured read-only diagnosis for a site or IP.",
			Arguments:   []promptArg{{Name: "host", Description: "Hostname or IP", Required: true}},
			Build: func(args map[string]any) map[string]any {
				h := strArg(args, "host")
				return map[string]any{
					"description": "Diagnose connectivity for " + h,
					"messages": []map[string]any{{
						"role":    "user",
						"content": map[string]any{"type": "text", "text": fmt.Sprintf("Diagnose why %q may be failing using nb_status, nb_explain_host(host=%q, runIspProbe=true), and nb_proxy_groups.", h, h)},
					}},
				}
			},
		},
		{
			Name:        "audit-leaks",
			Description: "Audit DNS, IPv6, and firewall leak guards.",
			Arguments:   []promptArg{},
			Build: func(_ map[string]any) map[string]any {
				return map[string]any{
					"description": "Audit NetBypass leak guards",
					"messages": []map[string]any{{
						"role":    "user",
						"content": map[string]any{"type": "text", "text": "Call nb_capabilities, nb_status, nb_dns_get, and nb_leak_audit. Summarize any missing guards or issues."},
					}},
				}
			},
		},
		{
			Name:        "synthesize-dpi",
			Description: "Closed-loop safe DPI strategy synthesis workflow using bol-van/zapret2 docs and isolated BYPASS benchmark.",
			Arguments:   []promptArg{},
			Build: func(_ map[string]any) map[string]any {
				return map[string]any{
					"description": "Synthesize and validate an improved nfqws2 preset safely",
					"messages": []map[string]any{{
						"role": "user",
						"content": map[string]any{
							"type": "text",
							"text": "Follow the safe closed-loop workflow: 1) Call nb_net_probe — if WHITELIST or OFFLINE, stop and report that nfqws2 cannot bypass it. 2) Call nb_capabilities to verify BYPASS prerequisites (bundledCurl && hasBusybox). 3) Call nb_bench_history and nb_dpi_docs. 4) Compare top presets via nb_preset_compare, draft a custom ai_*.txt candidate, validate with nb_dpi_save_preset(op='validate'), and present rationale BEFORE saving or switching.",
						},
					}},
				}
			},
		},
	}

	toolMap      = map[string]toolDef{}
	resourceMap  = map[string]resourceDef{}
	promptMap    = map[string]promptDef{}
	readOnlyMode = false
)

func init() {
	mutating := map[string]bool{
		"nb_domain_rule_set": true, "nb_app_rule_set": true, "nb_geo_rule_set": true,
		"nb_group_manage": true, "nb_proxy_select": true, "nb_connection_close": true,
		"nb_connections_close_all": true, "nb_client_reset": true, "nb_dpi_set_preset": true,
		"nb_dpi_save_preset": true, "nb_dpi_toggle": true, "nb_daemon_toggle": true,
		"nb_dns_set": true, "nb_adblock_set": true, "nb_app_filter_set": true, "nb_app_filter_patch": true,
		"nb_service_control": true, "nb_dpi_benchmark": true, "nb_dpi_auto_tune": true,
		"nb_logs_clear": true, "nb_rollback": true, "nb_sub_ua_set": true,
		"nb_bridge_set": true, "nb_ui_prefs_set": true, "nb_backup_restore_safe": true,
	}
	destructive := map[string]bool{
		"nb_logs_clear": true, "nb_connections_close_all": true, "nb_client_reset": true,
		"nb_connection_close": true, "nb_rollback": true, "nb_backup_restore_safe": true,
	}
	openWorld := map[string]bool{
		"nb_net_probe": true, "nb_whitelist_check": true, "nb_mtu_path_probe": true,
		"nb_speed_test": true, "nb_proxy_ping": true, "nb_group_benchmark": true,
		"nb_update_check": true, "nb_dpi_benchmark": true, "nb_dpi_auto_tune": true,
		"nb_evidence_bundle": true, "nb_explain_host": true,
	}
	for i := range tools {
		n := tools[i].Name
		isMut := mutating[n]
		tools[i].Annotations = toolAnnotations{
			ReadOnlyHint:    !isMut,
			DestructiveHint: destructive[n],
			IdempotentHint:  !isMut || n == "nb_proxy_select" || n == "nb_dpi_toggle" || n == "nb_daemon_toggle" || n == "nb_dns_set",
			OpenWorldHint:   openWorld[n],
		}
		toolMap[n] = tools[i]
	}
	for _, r := range resources {
		resourceMap[r.URI] = r
	}
	for _, p := range prompts {
		promptMap[p.Name] = p
	}
}

func objSchema(props map[string]any, required []string) map[string]any {
	if props == nil {
		props = map[string]any{}
	}
	s := map[string]any{
		"type":                 "object",
		"properties":           props,
		"additionalProperties": false,
	}
	if len(required) > 0 {
		s["required"] = required
	}
	return s
}

func strProp(desc string) map[string]any    { return map[string]any{"type": "string", "description": desc} }
func boolProp(desc string) map[string]any   { return map[string]any{"type": "boolean", "description": desc} }
func intProp(desc string) map[string]any    { return map[string]any{"type": "integer", "description": desc} }
func strArrProp(desc string) map[string]any { return map[string]any{"type": "array", "items": map[string]any{"type": "string"}, "description": desc} }

type rpcReq struct {
	JSONRPC string         `json:"jsonrpc"`
	ID      any            `json:"id,omitempty"`
	Method  string         `json:"method"`
	Params  map[string]any `json:"params,omitempty"`
}

func rpcResult(id any, result any) map[string]any {
	return map[string]any{"jsonrpc": "2.0", "id": id, "result": result}
}

func rpcError(id any, code int, msg string) map[string]any {
	return map[string]any{"jsonrpc": "2.0", "id": id, "error": map[string]any{"code": code, "message": msg}}
}

func handleRPC(req rpcReq) map[string]any {
	if req.JSONRPC != "2.0" {
		return rpcError(req.ID, -32600, "Invalid Request")
	}
	switch req.Method {
	case "initialize":
		pv := strArg(req.Params, "protocolVersion")
		if pv == "" {
			pv = defaultProtocolVersion
		}
		return rpcResult(req.ID, map[string]any{
			"protocolVersion": pv,
			"capabilities":    map[string]any{"tools": map[string]any{}, "resources": map[string]any{}, "prompts": map[string]any{}},
			"serverInfo":      map[string]any{"name": serverName, "version": serverVersion},
		})
	case "notifications/initialized", "notifications/cancelled":
		return nil
	case "ping":
		return rpcResult(req.ID, map[string]any{})
	case "tools/list":
		out := make([]toolDef, 0, len(tools))
		for _, t := range tools {
			if readOnlyMode && !t.Annotations.ReadOnlyHint {
				continue
			}
			out = append(out, t)
		}
		return rpcResult(req.ID, map[string]any{"tools": out})
	case "tools/call":
		name := strArg(req.Params, "name")
		args := asMap(req.Params["arguments"])
		if args == nil {
			args = map[string]any{}
		}
		t, ok := toolMap[name]
		if !ok {
			return rpcError(req.ID, -32602, "Unknown tool: "+name)
		}
		if readOnlyMode && !t.Annotations.ReadOnlyHint {
			return rpcError(req.ID, -32603, "Tool disabled in --read-only mode: "+name)
		}
		data, isErr := t.Handler(args)
		b, _ := json.MarshalIndent(data, "", "  ")
		return rpcResult(req.ID, map[string]any{
			"content": []map[string]any{{"type": "text", "text": string(b)}},
			"isError": isErr,
		})
	case "resources/list":
		return rpcResult(req.ID, map[string]any{"resources": resources})
	case "resources/read":
		uri := strArg(req.Params, "uri")
		r, ok := resourceMap[uri]
		if !ok {
			return rpcError(req.ID, -32002, "Resource not found: "+uri)
		}
		data, _ := r.Read()
		b, _ := json.MarshalIndent(data, "", "  ")
		return rpcResult(req.ID, map[string]any{
			"contents": []map[string]any{{"uri": uri, "mimeType": r.MimeType, "text": string(b)}},
		})
	case "prompts/list":
		return rpcResult(req.ID, map[string]any{"prompts": prompts})
	case "prompts/get":
		name := strArg(req.Params, "name")
		p, ok := promptMap[name]
		if !ok {
			return rpcError(req.ID, -32602, "Unknown prompt: "+name)
		}
		args := asMap(req.Params["arguments"])
		if args == nil {
			args = map[string]any{}
		}
		return rpcResult(req.ID, p.Build(args))
	default:
		if req.ID == nil {
			return nil
		}
		return rpcError(req.ID, -32601, "Method not found: "+req.Method)
	}
}

func runStdio() {
	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 0, 64*1024), 4*1024*1024)
	enc := json.NewEncoder(os.Stdout)
	enc.SetEscapeHTML(false)

	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		var req rpcReq
		if err := json.Unmarshal([]byte(line), &req); err != nil {
			_ = enc.Encode(rpcError(nil, -32700, "Parse error"))
			continue
		}
		if resp := handleRPC(req); resp != nil {
			_ = enc.Encode(resp)
		}
	}
}

func runHTTP(addr, tokenFile string) error {
	if !strings.HasPrefix(addr, "127.0.0.1:") && !strings.HasPrefix(addr, "[::1]:") {
		return fmt.Errorf("refusing to bind non-loopback address %q", addr)
	}
	tokBytes, err := os.ReadFile(tokenFile)
	if err != nil {
		return fmt.Errorf("read token file: %w", err)
	}
	token := strings.TrimSpace(string(tokBytes))
	if len(token) < 16 {
		return fmt.Errorf("token must be at least 16 characters")
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/mcp", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		// DNS-rebinding & browser cross-origin protection (2026 MCP security baseline).
		if r.Host != addr {
			http.Error(w, "forbidden host", http.StatusForbidden)
			return
		}
		if origin := strings.TrimSpace(r.Header.Get("Origin")); origin != "" {
			http.Error(w, "forbidden origin", http.StatusForbidden)
			return
		}
		got := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
		if subtle.ConstantTimeCompare([]byte(got), []byte(token)) != 1 {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return
		}
		var req rpcReq
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2*1024*1024)).Decode(&req); err != nil {
			w.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(w).Encode(rpcError(nil, -32700, "Parse error"))
			return
		}
		resp := handleRPC(req)
		if resp == nil {
			w.WriteHeader(http.StatusAccepted)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(resp)
	})
	fmt.Fprintf(os.Stderr, "%s v%s listening on http://%s/mcp (loopback-only)\n", serverName, serverVersion, addr)
	return http.ListenAndServe(addr, mux)
}

func main() {
	httpAddr := flag.String("http", "", "Optional loopback-only HTTP bind address (e.g. 127.0.0.1:8791)")
	tokenFile := flag.String("token-file", "", "Path to bearer token file (required with --http)")
	roFlag := flag.Bool("read-only", false, "Expose only read-only tools (Zero-Trust mode)")
	flag.Parse()
	readOnlyMode = *roFlag

	if *httpAddr != "" {
		if *tokenFile == "" {
			fmt.Fprintln(os.Stderr, "--token-file is required when --http is set")
			os.Exit(1)
		}
		if err := runHTTP(*httpAddr, *tokenFile); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		return
	}
	runStdio()
}
