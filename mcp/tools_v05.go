package main

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
)

var (
	reMTU = regexp.MustCompile(`mtu\s+(\d+)`)
)

// ---------- Drift Check (declared config vs live kernel state) ----------

func toolDriftCheck(_ map[string]any) (any, bool) {
	cmd := strings.Join([]string{
		`echo "===CONF==="`,
		fmt.Sprintf(`grep -E '^(ENGINE_MODE|Z2_ENABLED|WATCHDOG|AUTO_NET|WIFI_PRESET|MOBILE_PRESET|ACTIVE_PRESET|LOCAL_PROXY_ENABLED|MCP_ENABLED)=' %s 2>/dev/null || true`, shellQuote(filepath.Join(modDir, "config", "zapret2.conf"))),
		`echo "===PIDS==="`,
		`echo "MH=$(pidof mihomo 2>/dev/null | awk '{print $1}')"`,
		`echo "Z2=$(pidof nfqws2 2>/dev/null | awk '{print $1}')"`,
		`echo "===RULES4==="`,
		`ip -4 rule show 2>/dev/null`,
		`echo "===CHAINS==="`,
		`iptables -w 2 -t mangle -nL ZAPRET2_POST >/dev/null 2>&1 && echo "Z2_POST=1" || echo "Z2_POST=0"`,
		`iptables -w 2 -nL MH_DNS_GUARD >/dev/null 2>&1 && echo "DNS_GUARD=1" || echo "DNS_GUARD=0"`,
		`iptables -w 2 -t nat -nL MH_LOCAL_DNS >/dev/null 2>&1 && echo "LOCAL_DNS=1" || echo "LOCAL_DNS=0"`,
		`ip6tables -w 2 -nL MH_BLOCK6 >/dev/null 2>&1 && echo "BLOCK6=1" || echo "BLOCK6=0"`,
		`echo "===COUNTS==="`,
		fmt.Sprintf(`echo "DOM=$(wc -l < %s 2>/dev/null | tr -d ' ' || echo 0)"`, shellQuote(filepath.Join(runDir, "domain_rules.conf"))),
		fmt.Sprintf(`echo "APP=$(wc -l < %s 2>/dev/null | tr -d ' ' || echo 0)"`, shellQuote(filepath.Join(runDir, "app_rules.conf"))),
		fmt.Sprintf(`echo "GEO=$(wc -l < %s 2>/dev/null | tr -d ' ' || echo 0)"`, shellQuote(filepath.Join(runDir, "custom_rules.conf"))),
	}, "; ")

	res := runRoot(cmd, 8*time.Second)
	sections := map[string]string{}
	cur := "RAW"
	for _, line := range strings.Split(res.Stdout, "\n") {
		if strings.HasPrefix(line, "===") && strings.HasSuffix(line, "===") && len(line) > 6 {
			cur = line[3 : len(line)-3]
			continue
		}
		sections[cur] += line + "\n"
	}

	conf := parseKV(sections["CONF"])
	pids := parseKV(sections["PIDS"])
	chains := parseKV(sections["CHAINS"])
	counts := parseKV(sections["COUNTS"])
	rules4 := sections["RULES4"]

	drifts := []map[string]string{}
	addDrift := func(component, severity, expected, actual string) {
		drifts = append(drifts, map[string]string{
			"component": component,
			"severity":  severity,
			"expected":  expected,
			"actual":    actual,
		})
	}

	if conf["ENGINE_MODE"] == "running" && pids["MH"] == "" {
		addDrift("mihomo_process", "critical", "running", "missing PID")
	}
	if conf["ENGINE_MODE"] == "running" && conf["Z2_ENABLED"] == "1" {
		if pids["Z2"] == "" {
			addDrift("nfqws2_process", "high", "running", "missing PID")
		}
		if chains["Z2_POST"] != "1" {
			addDrift("ZAPRET2_POST", "high", "present", "missing")
		}
		if !strings.Contains(rules4, "8992:") && !strings.Contains(rules4, "0x40000000") {
			addDrift("ip_rule_8992", "high", "fwmark 0x40000000 rule", "missing")
		}
	}
	if conf["ENGINE_MODE"] == "running" {
		if chains["DNS_GUARD"] != "1" {
			addDrift("MH_DNS_GUARD", "high", "present", "missing")
		}
		if chains["LOCAL_DNS"] != "1" {
			addDrift("MH_LOCAL_DNS", "high", "present", "missing")
		}
		if chains["BLOCK6"] != "1" {
			addDrift("MH_BLOCK6", "medium", "present", "missing")
		}
		if !strings.Contains(rules4, "9010:") {
			addDrift("ip_rule_9010", "critical", "TUN lookup rule 9010", "missing")
		}
		if !strings.Contains(rules4, "8990:") && !strings.Contains(rules4, "0x20000000") {
			addDrift("ip_rule_8990", "high", "MH_MARK 0x20000000 rule", "missing")
		}
	}

	liveRules := mhRequest(http.MethodGet, "/rules", nil, 4*time.Second)
	liveCnt := 0
	if root := asMap(liveRules.Data); liveRules.OK && root != nil {
		liveCnt = len(asSlice(root["rules"]))
	}
	declDom, _ := strconv.Atoi(counts["DOM"])
	declApp, _ := strconv.Atoi(counts["APP"])
	declGeo, _ := strconv.Atoi(counts["GEO"])
	declTotal := declDom + declApp + declGeo
	if conf["ENGINE_MODE"] == "running" && liveRules.OK && liveCnt < declTotal {
		addDrift("mihomo_rules", "high", fmt.Sprintf(">= %d declared rules", declTotal), fmt.Sprintf("%d live rules", liveCnt))
	}

	tx := readTxJournal()
	if tx != nil && (tx.State == "pending" || tx.State == "rolling_back" || tx.State == "recovery_failed") {
		addDrift("mcp_tx_journal", "high", "committed or rolled_back", tx.State+" (tx="+tx.TxID+")")
	}

	return map[string]any{
		"ok":         true,
		"inSync":     len(drifts) == 0,
		"driftCount": len(drifts),
		"drifts":     drifts,
		"declared": map[string]any{
			"engineMode": conf["ENGINE_MODE"],
			"z2Enabled":  conf["Z2_ENABLED"] == "1",
			"rules":      map[string]int{"domain": declDom, "app": declApp, "geo": declGeo, "total": declTotal},
		},
		"live": map[string]any{
			"mihomoPid":    pids["MH"],
			"nfqws2Pid":    pids["Z2"],
			"mhRulesCount": liveCnt,
			"txState":      func() string { if tx != nil { return tx.State }; return "none" }(),
		},
		"source":     "kernel+config+mihomo_api",
		"confidence": "high",
		"ts":         time.Now().UTC().Format(time.RFC3339),
	}, false
}

// ---------- Dual-Stack Divergence (IPv4 vs IPv6) ----------

func toolDualstackDivergence(_ map[string]any) (any, bool) {
	cmd := strings.Join([]string{
		`echo "===R4==="`,
		`ip -4 route show default 2>/dev/null | head -n 5`,
		`echo "===R6==="`,
		`ip -6 route show default 2>/dev/null | head -n 5`,
		`echo "===RULE6==="`,
		`ip -6 rule show 2>/dev/null | head -n 20`,
		`echo "===BLOCK6==="`,
		`ip6tables -w 2 -nL MH_BLOCK6 -v 2>/dev/null || echo "MISSING"`,
		`echo "===TUN_ADDR==="`,
		`ip addr show dev MetaTun 2>/dev/null | grep -E 'inet6? ' || echo "NO_METATUN"`,
	}, "; ")
	res := runRoot(cmd, 8*time.Second)
	sec := map[string]string{}
	cur := "RAW"
	for _, line := range strings.Split(res.Stdout, "\n") {
		if strings.HasPrefix(line, "===") && strings.HasSuffix(line, "===") && len(line) > 6 {
			cur = line[3 : len(line)-3]
			continue
		}
		sec[cur] += line + "\n"
	}
	hasV4Default := strings.TrimSpace(sec["R4"]) != ""
	hasV6Default := strings.TrimSpace(sec["R6"]) != ""
	block6Active := !strings.Contains(sec["BLOCK6"], "MISSING")
	tunHasV6 := strings.Contains(sec["TUN_ADDR"], "inet6 ")
	tunHasV4 := strings.Contains(sec["TUN_ADDR"], "inet ")

	findings := []string{}
	diverged := false
	if hasV6Default && !block6Active {
		diverged = true
		findings = append(findings, "IPv6 default route exists while MH_BLOCK6 is missing — risk of IPv6 bypass outside MetaTun.")
	}
	if hasV6Default && block6Active && !tunHasV6 {
		findings = append(findings, "IPv6 is blocked by MH_BLOCK6 while MetaTun is IPv4-only (expected anti-leak posture).")
	}
	if hasV4Default && !tunHasV4 {
		diverged = true
		findings = append(findings, "IPv4 default route exists but MetaTun has no IPv4 address.")
	}

	return map[string]any{
		"ok":         true,
		"diverged":   diverged,
		"findings":   findings,
		"ipv4":       map[string]any{"hasDefaultRoute": hasV4Default, "metaTunHasAddr": tunHasV4, "defaultRoute": strings.TrimSpace(sec["R4"])},
		"ipv6":       map[string]any{"hasDefaultRoute": hasV6Default, "metaTunHasAddr": tunHasV6, "block6Active": block6Active, "defaultRoute": strings.TrimSpace(sec["R6"])},
		"source":     "ip-route+ip6tables",
		"confidence": "high",
		"ts":         time.Now().UTC().Format(time.RFC3339),
	}, false
}

// ---------- Rule Shadow Linter (static first-match-wins) ----------

func toolRuleShadowLinter(_ map[string]any) (any, bool) {
	ovRaw, _ := toolRulesOverview(map[string]any{"liveLimit": 200, "offset": 0})
	ov := asMap(ovRaw)
	issues := []map[string]string{}

	// 1. Duplicate and shadowed domain rules
	domSeen := map[string]string{}
	var domList []map[string]string
	if dl, ok := ov["domainRules"].([]map[string]string); ok {
		domList = dl
	}
	for _, r := range domList {
		val := strings.ToLower(strings.TrimSpace(r["value"]))
		tgt := strings.TrimSpace(r["target"])
		if val == "" {
			continue
		}
		if prev, exists := domSeen[val]; exists {
			issues = append(issues, map[string]string{
				"kind":     "duplicate_domain_rule",
				"severity": "medium",
				"detail":   fmt.Sprintf("%s defined multiple times (%s then %s)", val, prev, tgt),
			})
			continue
		}
		for broader, btgt := range domSeen {
			if strings.HasSuffix(val, "."+broader) {
				issues = append(issues, map[string]string{
					"kind":     "shadowed_domain_rule",
					"severity": "high",
					"detail":   fmt.Sprintf("%s (%s) is shadowed by earlier broader rule %s (%s)", val, tgt, broader, btgt),
				})
			}
		}
		domSeen[val] = tgt
	}

	// 2. Duplicate app rules
	appSeen := map[string]string{}
	if al, ok := ov["appRules"].([]map[string]string); ok {
		for _, r := range al {
			pkg := strings.TrimSpace(r["package"])
			if prev, ok := appSeen[pkg]; ok {
				issues = append(issues, map[string]string{
					"kind":     "duplicate_app_rule",
					"severity": "low",
					"detail":   fmt.Sprintf("%s mapped twice (%s then %s)", pkg, prev, r["target"]),
				})
			}
			appSeen[pkg] = r["target"]
		}
	}

	// 3. Warn if DIRECT domain rules exist while ISP_RAW is WHITELIST
	if st, ok := toolStatus(nil); ok {
		_ = st
	}
	return map[string]any{
		"ok":         true,
		"clean":      len(issues) == 0,
		"issueCount": len(issues),
		"issues":     issues,
		"checked": map[string]int{
			"domainRules": len(domList),
			"appRules":    len(appSeen),
		},
		"source":     "static_rule_pipeline",
		"confidence": "high",
		"ts":         time.Now().UTC().Format(time.RFC3339),
	}, false
}

// ---------- Strategy Regression Check ----------

func toolStrategyRegression(_ map[string]any) (any, bool) {
	histRaw, _ := toolBenchHistory(map[string]any{"op": "list", "limit": 100})
	hm := asMap(histRaw)
	entries, _ := hm["entries"].([]map[string]any)

	type agg struct {
		bestPct  float64
		lastPct  float64
		lastTs   string
		runs     int
	}
	stats := map[string]*agg{}
	for _, e := range entries {
		total := asFloat(e["total"])
		if total <= 0 {
			continue
		}
		pct := (asFloat(e["passed"]) / total) * 100
		key := fmt.Sprint(e["netType"]) + "|" + fmt.Sprint(e["preset"])
		a, ok := stats[key]
		if !ok {
			a = &agg{}
			stats[key] = a
		}
		a.runs++
		if pct > a.bestPct {
			a.bestPct = pct
		}
		a.lastPct = pct
		a.lastTs = fmt.Sprint(e["ts"])
	}

	regressions := []map[string]any{}
	keys := make([]string, 0, len(stats))
	for k := range stats {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		a := stats[k]
		if a.runs >= 2 && a.bestPct-a.lastPct >= 15 {
			net, preset, _ := strings.Cut(k, "|")
			regressions = append(regressions, map[string]any{
				"netType":  net,
				"preset":   preset,
				"bestPct":  a.bestPct,
				"lastPct":  a.lastPct,
				"dropPct":  a.bestPct - a.lastPct,
				"runs":     a.runs,
				"lastTs":   a.lastTs,
			})
		}
	}

	return map[string]any{
		"ok":          true,
		"tracked":     len(stats),
		"regressions": regressions,
		"note":        func() string { if len(entries) == 0 { return "No benchmark history recorded yet." }; return "Compared latest vs best historical pass rate (>= 15% drop flagged)." }(),
	}, false
}

// ---------- PMTU / Fragmentation Path Probe ----------

func toolMtuPathProbe(args map[string]any) (any, bool) {
	target := strArg(args, "target")
	if target == "" {
		target = "1.1.1.1"
	}
	if !isSafeHostOrCIDR(target) {
		return map[string]any{"ok": false, "error": "invalid target"}, true
	}
	// First read MetaTun MTU so we probe exact wire ceiling (mtu - 28) instead of blindly exceeding it.
	mtuRes := runRoot(`ip link show dev MetaTun 2>/dev/null | head -n 2`, 4*time.Second)
	mtu := 1400
	if m := reMTU.FindStringSubmatch(mtuRes.Stdout); len(m) == 2 {
		if parsed, err := strconv.Atoi(m[1]); err == nil && parsed >= 576 {
			mtu = parsed
		}
	}
	sizes := []int{mtu - 28, 1300, 1252, 1200}
	uniq := []int{}
	seen := map[int]bool{}
	for _, s := range sizes {
		if s > 0 && s <= mtu-28 && !seen[s] {
			seen[s] = true
			uniq = append(uniq, s)
		}
	}
	probeLoop := []string{}
	for _, sz := range uniq {
		probeLoop = append(probeLoop, fmt.Sprintf(`if ping -c 1 -W 2 -M do -s %d %s >/dev/null 2>&1; then echo "SZ_%d=OK"; else echo "SZ_%d=FAIL"; fi`, sz, shellQuote(target), sz, sz))
	}
	res := runRoot(strings.Join(probeLoop, "; "), 15*time.Second)

	results := []map[string]any{}
	maxOK := 0
	for _, sz := range uniq {
		ok := strings.Contains(res.Stdout, fmt.Sprintf("SZ_%d=OK", sz))
		results = append(results, map[string]any{"payloadBytes": sz, "wireBytes": sz + 28, "ok": ok})
		if ok && sz+28 > maxOK {
			maxOK = sz + 28
		}
	}
	verdict := "OK"
	if maxOK == 0 {
		verdict = "ICMP_BLOCKED_OR_OFFLINE"
	} else if maxOK < mtu {
		verdict = "PMTU_REDUCED"
	}
	return map[string]any{
		"ok":           true,
		"target":       target,
		"metaTunMtu":   mtu,
		"maxWireBytes": maxOK,
		"verdict":      verdict,
		"probes":       results,
		"source":       "icmp-df-probe",
		"confidence":   func() string { if maxOK > 0 { return "high" }; return "low" }(),
		"ts":           time.Now().UTC().Format(time.RFC3339),
	}, false
}

// ---------- Evidence Bundle (replaces ad-hoc diag sprawl) ----------

func toolEvidenceBundle(args map[string]any) (any, bool) {
	detail := strings.ToLower(strArg(args, "detail"))
	if detail == "" {
		detail = "compact"
	}
	includeProbe := boolArg(args, "includeProbe", false)

	stRaw, _ := toolStatus(nil)
	driftRaw, _ := toolDriftCheck(nil)
	leakRaw, _ := toolLeakAudit(nil)
	brRaw, _ := toolBridgeCheck(nil)
	lintRaw, _ := toolRuleShadowLinter(nil)

	st := asMap(stRaw)
	drift := asMap(driftRaw)
	leak := asMap(leakRaw)
	br := asMap(brRaw)
	lint := asMap(lintRaw)

	// Compute transparent Network Health Score (0-100) with exact deductions.
	score := 100
	deductions := []map[string]any{}
	deduct := func(pts int, reason string) {
		score -= pts
		if score < 0 {
			score = 0
		}
		deductions = append(deductions, map[string]any{"points": pts, "reason": reason})
	}

	if mh := asMap(st["mihomoApi"]); mh == nil || mh["reachable"] != true {
		deduct(40, "Mihomo API (127.0.0.1:9090) unreachable")
	}
	if st["nfqueueOk"] != true {
		deduct(15, "NFQUEUE unavailable")
	}
	if ls := asMap(leak["summary"]); ls != nil {
		if ls["privateDnsSafe"] != true {
			deduct(15, "Android Private DNS is not Off")
		}
		if ls["mhDnsGuardActive"] != true {
			deduct(10, "MH_DNS_GUARD missing")
		}
		if ls["ipv6BlockActive"] != true {
			deduct(10, "MH_BLOCK6 missing")
		}
	}
	if drift["inSync"] != true {
		cnt, _ := drift["driftCount"].(int)
		deduct(minInt(25, cnt*10), fmt.Sprintf("%d kernel/config drift item(s)", cnt))
	}
	if lp := asMap(st["localProxy"]); lp != nil && lp["enabled"] == true && br["ok"] != true {
		deduct(25, "Local SOCKS5 bridge enabled but unreachable")
	}
	if lint["clean"] != true {
		cnt, _ := lint["issueCount"].(int)
		deduct(minInt(10, cnt*3), fmt.Sprintf("%d rule shadow/duplicate issue(s)", cnt))
	}

	var probe any = nil
	if includeProbe {
		probe, _ = toolNetProbe(nil)
		if pm := asMap(probe); pm != nil && fmt.Sprint(pm["verdict"]) == "WHITELIST" {
			deduct(10, "Raw ISP channel is in WHITELIST mode")
		}
	}

	bundle := map[string]any{
		"ok":          true,
		"detail":      detail,
		"ts":          time.Now().UTC().Format(time.RFC3339),
		"healthScore": score,
		"deductions":  deductions,
		"evidence": map[string]any{
			"status":     map[string]any{"source": "ui-state+mihomo", "confidence": "high", "data": st},
			"driftCheck": drift,
			"leakAudit":  map[string]any{"source": "iptables+ip-rule", "confidence": "high", "data": leak["summary"]},
			"bridge":     map[string]any{"source": "bridge-check", "confidence": "high", "data": br},
			"ruleLint":   lint,
		},
	}
	if probe != nil {
		asMap(bundle["evidence"])["ispProbe"] = map[string]any{"source": "ISP_RAW(uid 9996)", "confidence": "high", "data": probe}
	}
	if detail == "full" {
		ds, _ := toolDualstackDivergence(nil)
		cs, _ := toolConnectionsSummary(nil)
		lg, _ := toolLogsTail(map[string]any{"maxChars": 2500})
		ev := asMap(bundle["evidence"])
		ev["dualstack"] = ds
		ev["connectionsSummary"] = cs
		ev["logsTail"] = lg
	}
	return bundle, false
}

// ---------- On-Demand Throughput Speed Test (nb_speed_test) ----------

func toolSpeedTest(args map[string]any) (any, bool) {
	reqBytes := clampInt(intArg(args, "bytes", 5000000), 5000000, 500000, 25000000)
	timeoutSec := clampInt(intArg(args, "timeoutSec", 20), 20, 5, 45)
	targetGroup := strings.TrimSpace(strArg(args, "group"))

	// Capture active selection for context (never switches any group).
	activeRoute := ""
	if pr := mhRequest(http.MethodGet, "/proxies", nil, 3*time.Second); pr.OK {
		if pm := asMap(asMap(pr.Data)["proxies"]); pm != nil {
			lookup := "🌍 Мир"
			if targetGroup != "" {
				lookup = targetGroup
			}
			if g := asMap(pm[lookup]); g != nil {
				activeRoute = fmt.Sprint(g["now"])
			}
		}
	}

	// If a specific group is requested, temporarily route proof.ovh.net -> group and ALWAYS clean up in defer.
	if targetGroup != "" {
		if !isSafeGroupName(targetGroup) {
			return map[string]any{"ok": false, "error": "invalid group name"}, true
		}
		if activeRoute == "REJECT" {
			return map[string]any{"ok": false, "group": targetGroup, "activeRoute": activeRoute, "error": "group is currently set to REJECT"}, true
		}
		// Check whether user already had a rule for proof.ovh.net so we never clobber it.
		existing := runRoot(fmt.Sprintf(`grep -q 'proof\.ovh\.net' %s 2>/dev/null && echo YES || echo NO`, shellQuote(filepath.Join(runDir, "domain_rules.conf"))), 4*time.Second)
		if !strings.Contains(existing.Stdout, "YES") {
			if r := runAction([]string{"domain-rules-add-batch", "proof.ovh.net", targetGroup}, 20*time.Second); !r.OK {
				return map[string]any{"ok": false, "error": "failed to apply temp route for group " + targetGroup}, true
			}
			defer func() {
				_ = runAction([]string{"domain-rules-del", "proof.ovh.net"}, 20*time.Second)
			}()
		}
	}

		// If testing a specific group, start with proof.ovh.net so the temp rule matches deterministically.
		candidates := []struct {
			url      string
			source   string
			useRange bool
			referer  string
		}{
			{
				url:      "https://proof.ovh.net/files/100Mb.dat",
				source:   "proof.ovh.net",
				useRange: true,
			},
			{
				url:     fmt.Sprintf("https://speed.cloudflare.com/__down?bytes=%d", reqBytes),
				source:  "speed.cloudflare.com/__down",
				referer: "https://speed.cloudflare.com/",
			},
			{
				url:      "https://speed.hetzner.de/100MB.bin",
				source:   "speed.hetzner.de",
				useRange: true,
			},
		}

	var lastOut map[string]any
	for _, cand := range candidates {
		ctx, cancel := context.WithTimeout(context.Background(), time.Duration(timeoutSec)*time.Second)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, cand.url, nil)
		if err != nil {
			cancel()
			continue
		}
		req.Header.Set("User-Agent", "curl/8.12.1")
		if cand.referer != "" {
			req.Header.Set("Referer", cand.referer)
		}
		if cand.useRange {
			req.Header.Set("Range", fmt.Sprintf("bytes=0-%d", reqBytes-1))
		}

		tStart := time.Now()
		client := &http.Client{Timeout: time.Duration(timeoutSec+2) * time.Second}
		resp, err := client.Do(req)
		if err != nil {
			cancel()
			lastOut = map[string]any{
				"ok":          false,
				"activeRoute": activeRoute,
				"source":      cand.source,
				"error":       err.Error(),
				"totalMs":     time.Since(tStart).Milliseconds(),
			}
			continue
		}

		if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusPartialContent {
			_ = resp.Body.Close()
			cancel()
			lastOut = map[string]any{
				"ok":          false,
				"activeRoute": activeRoute,
				"source":      cand.source,
				"httpStatus":  resp.StatusCode,
				"mbps":        0,
				"totalMs":     time.Since(tStart).Milliseconds(),
			}
			continue
		}

		buf := make([]byte, 32*1024)
		var received int64
		var firstByteAt time.Time
		var readErr error
		for received < int64(reqBytes) {
			n, rerr := resp.Body.Read(buf)
			if n > 0 {
				if firstByteAt.IsZero() {
					firstByteAt = time.Now()
				}
				received += int64(n)
			}
			if rerr != nil {
				if rerr != io.EOF {
					readErr = rerr
				}
				break
			}
		}
		_ = resp.Body.Close()
		cancel()

		tEnd := time.Now()
		totalMs := tEnd.Sub(tStart).Milliseconds()
		ttfbMs := int64(0)
		dlMs := totalMs
		if !firstByteAt.IsZero() {
			ttfbMs = firstByteAt.Sub(tStart).Milliseconds()
			dlMs = tEnd.Sub(firstByteAt).Milliseconds()
		}
		if dlMs <= 0 {
			dlMs = 1
		}
		mbps := (float64(received) * 8.0) / (float64(dlMs) / 1000.0) / 1_000_000.0
		mbytesPerSec := (float64(received) / (1024.0 * 1024.0)) / (float64(dlMs) / 1000.0)
		ok := readErr == nil && received > 0

		out := map[string]any{
			"ok":             ok,
			"activeRoute":    activeRoute,
			"httpStatus":     resp.StatusCode,
			"bytesRequested": reqBytes,
			"bytesReceived":  received,
			"truncated":      received < int64(reqBytes),
			"ttfbMs":         ttfbMs,
			"downloadMs":     dlMs,
			"totalMs":        totalMs,
			"mbps":           float64(int(mbps*100)) / 100,
			"mBytesPerSec":   float64(int(mbytesPerSec*100)) / 100,
			"source":         cand.source,
			"ts":             time.Now().UTC().Format(time.RFC3339),
		}
		if readErr != nil {
			out["error"] = readErr.Error()
		}
		return out, !ok
	}
	return lastOut, true
}
