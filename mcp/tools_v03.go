package main

import (
	"bufio"
	"context"
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
)

//go:embed zapret2_docs.md
var zapret2Cheatsheet string

var (
	benchHistFile = filepath.Join(runDir, "mcp_bench_history.jsonl")
	reLuaFunc     = regexp.MustCompile(`^function\s+([a-zA-Z0-9_]+)\s*\(`)
	reRuHost      = regexp.MustCompile(`(?i)\.(ru|su|xn--p1ai|by|kz)$|yandex|vk\.com|vkuser|mail\.ru|gosuslugi|sber|tbank|tinkoff|ozon|wildberries|avito|2gis`)
)

// ---------- DPI Docs & Lua Index ----------

func toolDpiDocs(args map[string]any) (any, bool) {
	query := strings.ToLower(strings.TrimSpace(strArg(args, "query")))
	section := strings.ToLower(strings.TrimSpace(strArg(args, "section")))
	if section == "" {
		section = "all"
	}
	if !isSafeQuery(query) {
		return map[string]any{"ok": false, "error": "invalid query"}, true
	}

	out := map[string]any{"ok": true, "section": section, "query": query}

	if section == "all" || section == "cheatsheet" {
		if query == "" {
			out["cheatsheet"] = zapret2Cheatsheet
		} else {
			matched := []string{}
			for _, line := range strings.Split(zapret2Cheatsheet, "\n") {
				if strings.Contains(strings.ToLower(line), query) {
					matched = append(matched, line)
				}
			}
			out["cheatsheetMatches"] = matched
		}
	}

	if section == "all" || section == "help" {
		nfq := filepath.Join(modDir, "bin", "nfqws2")
		res := runRoot(fmt.Sprintf(`%s --help 2>&1`, shellQuote(nfq)), 6*time.Second)
		lines := []string{}
		for _, line := range strings.Split(res.Stdout, "\n") {
			if query == "" || strings.Contains(strings.ToLower(line), query) {
				lines = append(lines, line)
			}
		}
		if len(lines) > 120 {
			lines = lines[:120]
		}
		out["nfqws2HelpLines"] = lines
	}

	if section == "all" || section == "lua" {
		luaDir := filepath.Join(modDir, "zapret2", "lua")
		res := runRoot(fmt.Sprintf(`grep -HnE '^function[[:space:]]+[a-zA-Z0-9_]+[[:space:]]*\(' %s/*.lua 2>/dev/null | head -n 250`, shellQuote(luaDir)), 6*time.Second)
		funcs := []map[string]string{}
		for _, line := range strings.Split(res.Stdout, "\n") {
			line = strings.TrimSpace(line)
			if line == "" {
				continue
			}
			if query != "" && !strings.Contains(strings.ToLower(line), query) {
				continue
			}
			parts := strings.SplitN(line, ":", 3)
			if len(parts) < 3 {
				continue
			}
			fnName := parts[2]
			if m := reLuaFunc.FindStringSubmatch(parts[2]); len(m) == 2 {
				fnName = m[1]
			}
			funcs = append(funcs, map[string]string{
				"file": filepath.Base(parts[0]),
				"line": parts[1],
				"name": fnName,
			})
			if len(funcs) >= 80 {
				break
			}
		}
		out["luaFunctions"] = funcs
	}
	return out, false
}

// ---------- Live Analyzer Sample (GET /logs?level=info) ----------

func toolAnalyzerSample(args map[string]any) (any, bool) {
	secs := clampInt(intArg(args, "seconds", 5), 5, 2, 10)
	filter := strings.ToLower(strings.TrimSpace(strArg(args, "filter")))
	onlyReject := boolArg(args, "onlyReject", false)
	maxEvents := clampInt(intArg(args, "maxEvents", 80), 80, 1, 200)

	ctx, cancel := context.WithTimeout(context.Background(), time.Duration(secs)*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, mhAPI+"/logs?level=info", nil)
	if err != nil {
		return map[string]any{"ok": false, "error": err.Error()}, true
	}
	if sec := getMihomoSecret(); sec != "" {
		req.Header.Set("Authorization", "Bearer "+sec)
	}
	client := &http.Client{Timeout: time.Duration(secs+2) * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		if ctx.Err() == context.DeadlineExceeded {
			return map[string]any{
				"ok":           true,
				"sampledSec":   secs,
				"rejectCount":  0,
				"matchedCount": 0,
				"events":       []map[string]any{},
				"note":         "No info-level log events arrived during the sample window (Mihomo sends headers on first event).",
			}, false
		}
		return map[string]any{"ok": false, "error": err.Error()}, true
	}
	defer resp.Body.Close()

	events := []map[string]any{}
	rejectCnt := 0
	scanner := bufio.NewScanner(resp.Body)
	scanner.Buffer(make([]byte, 0, 16*1024), 256*1024)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		var item map[string]any
		if json.Unmarshal([]byte(line), &item) != nil {
			continue
		}
		payload := redactText(fmt.Sprint(item["payload"]))
		lower := strings.ToLower(payload)
		isReject := strings.Contains(lower, "reject") || strings.Contains(lower, "drop")
		if isReject {
			rejectCnt++
		}
		if onlyReject && !isReject {
			continue
		}
		if filter != "" && !strings.Contains(lower, filter) {
			continue
		}
		events = append(events, map[string]any{
			"type":    item["type"],
			"payload": payload,
			"reject":  isReject,
		})
		if len(events) >= maxEvents {
			break
		}
	}
	return map[string]any{
		"ok":           true,
		"sampledSec":   secs,
		"rejectCount":  rejectCnt,
		"matchedCount": len(events),
		"events":       events,
	}, false
}

// ---------- Connections Summary & Close All ----------

func toolConnectionsSummary(args map[string]any) (any, bool) {
	clientIP := strArg(args, "clientIp")
	r := mhRequest(http.MethodGet, "/connections", nil, 5*time.Second)
	if !r.OK {
		return map[string]any{"ok": false, "error": r.Error}, true
	}
	root := asMap(r.Data)
	raw := asSlice(root["connections"])
	ruCnt, foreignCnt, blockedCnt := 0, 0, 0
	hostBytes := map[string]float64{}
	clientCnt := map[string]int{}

	for _, item := range raw {
		c := asMap(item)
		if c == nil {
			continue
		}
		meta := asMap(c["metadata"])
		src := fmt.Sprint(meta["sourceIP"])
		if clientIP != "" && src != clientIP {
			continue
		}
		clientCnt[src]++
		host := fmt.Sprint(meta["host"])
		if host == "" {
			host = fmt.Sprint(meta["destinationIP"])
		}
		bytes := asFloat(c["upload"]) + asFloat(c["download"])
		hostBytes[host] += bytes
		chains := fmt.Sprint(c["chains"])
		lowerChains := strings.ToLower(chains)
		switch {
		case strings.Contains(lowerChains, "reject"):
			blockedCnt++
		case strings.Contains(lowerChains, "direct") && reRuHost.MatchString(host):
			ruCnt++
		default:
			foreignCnt++
		}
	}

	type kv struct {
		Host  string  `json:"host"`
		Bytes float64 `json:"bytes"`
	}
	top := make([]kv, 0, len(hostBytes))
	for h, b := range hostBytes {
		top = append(top, kv{Host: h, Bytes: b})
	}
	sort.Slice(top, func(i, j int) bool { return top[i].Bytes > top[j].Bytes })
	if len(top) > 15 {
		top = top[:15]
	}

	return map[string]any{
		"ok":          true,
		"total":       ruCnt + foreignCnt + blockedCnt,
		"split":       map[string]int{"ru": ruCnt, "foreign": foreignCnt, "blocked": blockedCnt},
		"byClientIp":  clientCnt,
		"topHosts":    top,
		"uploadTotal": root["uploadTotal"],
		"downTotal":   root["downloadTotal"],
	}, false
}

func toolConnectionsCloseAll(args map[string]any) (any, bool) {
	dryRun := boolArg(args, "dryRun", true)
	if dryRun {
		r := mhRequest(http.MethodGet, "/connections", nil, 5*time.Second)
		cnt := 0
		if m := asMap(r.Data); m != nil {
			cnt = len(asSlice(m["connections"]))
		}
		return map[string]any{"ok": true, "dryRun": true, "wouldCloseCount": cnt}, false
	}
	r := mhRequest(http.MethodDelete, "/connections", nil, 5*time.Second)
	appendAudit("nb_connections_close_all", args, false, r.OK, "closed all")
	if !r.OK {
		return map[string]any{"ok": false, "error": r.Error}, true
	}
	return map[string]any{"ok": true, "closedAll": true}, false
}

// ---------- Client Summary & Client Reset ----------

func toolClientSummary(args map[string]any) (any, bool) {
	ip := strArg(args, "clientIp")
	if ip == "" || !isSafeHostOrCIDR(ip) {
		return map[string]any{"ok": false, "error": "clientIp is required"}, true
	}
	return toolConnectionsSummary(map[string]any{"clientIp": ip})
}

func toolClientReset(args map[string]any) (any, bool) {
	ip := strArg(args, "clientIp")
	dryRun := boolArg(args, "dryRun", true)
	if ip == "" || !isSafeHostOrCIDR(ip) {
		return map[string]any{"ok": false, "error": "clientIp is required"}, true
	}
	r := mhRequest(http.MethodGet, "/connections", nil, 5*time.Second)
	if !r.OK {
		return map[string]any{"ok": false, "error": r.Error}, true
	}
	ids := []string{}
	if root := asMap(r.Data); root != nil {
		for _, item := range asSlice(root["connections"]) {
			c := asMap(item)
			meta := asMap(c["metadata"])
			if fmt.Sprint(meta["sourceIP"]) == ip {
				if id := fmt.Sprint(c["id"]); id != "" {
					ids = append(ids, id)
				}
			}
		}
	}
	if dryRun {
		return map[string]any{"ok": true, "dryRun": true, "clientIp": ip, "wouldCloseCount": len(ids)}, false
	}
	closed := 0
	for _, id := range ids {
		if mhRequest(http.MethodDelete, "/connections/"+url.PathEscape(id), nil, 4*time.Second).OK {
			closed++
		}
	}
	appendAudit("nb_client_reset", args, false, true, fmt.Sprintf("ip=%s closed=%d", ip, closed))
	return map[string]any{"ok": true, "clientIp": ip, "closedCount": closed}, false
}

// ---------- Group Benchmark & Nodes Health ----------

func toolGroupBenchmark(args map[string]any) (any, bool) {
	group := strArg(args, "group")
	if !isSafeGroupName(group) {
		return map[string]any{"ok": false, "error": "group is required"}, true
	}
	timeoutMs := clampInt(intArg(args, "timeoutMs", 4000), 4000, 1000, 10000)
	maxNodes := clampInt(intArg(args, "maxNodes", 15), 15, 1, 30)

	gr := mhRequest(http.MethodGet, "/proxies/"+url.PathEscape(group), nil, 5*time.Second)
	if !gr.OK {
		return map[string]any{"ok": false, "error": gr.Error}, true
	}
	gm := asMap(gr.Data)
	all := asSlice(gm["all"])
	if len(all) > maxNodes {
		all = all[:maxNodes]
	}

	type resItem struct {
		Name  string `json:"name"`
		Delay int    `json:"delayMs"`
		Alive bool   `json:"alive"`
	}
	results := make([]resItem, 0, len(all))
	q := url.Values{}
	q.Set("url", "https://www.gstatic.com/generate_204")
	q.Set("timeout", fmt.Sprintf("%d", timeoutMs))
	for _, n := range all {
		name := fmt.Sprint(n)
		if name == "REJECT" || name == "PASS" {
			continue
		}
		pr := mhRequest(http.MethodGet, "/proxies/"+url.PathEscape(name)+"/delay?"+q.Encode(), nil, time.Duration(timeoutMs+1500)*time.Millisecond)
		delay := 0
		if pm := asMap(pr.Data); pr.OK && pm != nil {
			delay = int(asFloat(pm["delay"]))
		}
		results = append(results, resItem{Name: name, Delay: delay, Alive: delay > 0})
	}
	sort.Slice(results, func(i, j int) bool {
		if results[i].Alive != results[j].Alive {
			return results[i].Alive
		}
		if !results[i].Alive {
			return results[i].Name < results[j].Name
		}
		return results[i].Delay < results[j].Delay
	})
	best := ""
	if len(results) > 0 && results[0].Alive {
		best = results[0].Name
	}
	return map[string]any{
		"ok":          true,
		"group":       group,
		"current":     gm["now"],
		"recommended": best,
		"results":     results,
		"note":        "Read-only benchmark. Call nb_proxy_select explicitly if you want to switch.",
	}, false
}

func toolNodesHealth(_ map[string]any) (any, bool) {
	pv := mhRequest(http.MethodGet, "/providers/proxies", nil, 5*time.Second)
	if !pv.OK {
		return map[string]any{"ok": false, "error": pv.Error}, true
	}
	type nodeDelay struct {
		Provider string `json:"provider"`
		Name     string `json:"name"`
		Type     string `json:"type"`
		Delay    int    `json:"delayMs"`
	}
	aliveNodes := []nodeDelay{}
	total, alive, dead := 0, 0, 0
	protos := map[string]int{}
	if root := asMap(pv.Data); root != nil {
		for pName, raw := range asMap(root["providers"]) {
			pm := asMap(raw)
			if pm == nil || fmt.Sprint(pm["vehicleType"]) == "Compatible" {
				continue
			}
			for _, ni := range asSlice(pm["proxies"]) {
				nm := asMap(ni)
				if nm == nil {
					continue
				}
				total++
				pt := fmt.Sprint(nm["type"])
				protos[pt]++
				d := 0
				if hist := asSlice(nm["history"]); len(hist) > 0 {
					if hm := asMap(hist[len(hist)-1]); hm != nil {
						d = int(asFloat(hm["delay"]))
					}
				}
				if d > 0 {
					alive++
					aliveNodes = append(aliveNodes, nodeDelay{Provider: pName, Name: fmt.Sprint(nm["name"]), Type: pt, Delay: d})
				} else {
					dead++
				}
			}
		}
	}
	sort.Slice(aliveNodes, func(i, j int) bool { return aliveNodes[i].Delay < aliveNodes[j].Delay })
	if len(aliveNodes) > 10 {
		aliveNodes = aliveNodes[:10]
	}
	return map[string]any{
		"ok":        true,
		"total":     total,
		"alive":     alive,
		"dead":      dead,
		"protocols": protos,
		"fastest":   aliveNodes,
	}, false
}

func toolSubUASet(args map[string]any) (any, bool) {
	ua := strings.TrimSpace(strArg(args, "userAgent"))
	dryRun := boolArg(args, "dryRun", true)
	if ua == "" || len(ua) > 128 || strings.ContainsAny(ua, "'\"`$;<>\\\n\r") {
		return map[string]any{"ok": false, "error": "invalid userAgent"}, true
	}
	if dryRun {
		return map[string]any{"ok": true, "dryRun": true, "wouldExecute": []string{"action.sh", "sub-ua", ua}}, false
	}
	return guardMutation("nb_sub_ua_set", args, false, func() (any, bool) {
		r := runAction([]string{"sub-ua", ua}, 20*time.Second)
		return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

// ---------- Bridge Set & App Filter Add/Remove ----------

func toolBridgeSet(args map[string]any) (any, bool) {
	enabled := boolArg(args, "enabled", false)
	addr := strArg(args, "addr")
	pkg := strArg(args, "pkg")
	dryRun := boolArg(args, "dryRun", true)

	if addr != "" && !isSafeAddr(addr) {
		return map[string]any{"ok": false, "error": "invalid host:port address"}, true
	}
	if pkg != "" && !isSafePkg(pkg) {
		return map[string]any{"ok": false, "error": "invalid package name"}, true
	}
	en := "0"
	if enabled {
		en = "1"
	}
	cmdArgs := []string{"local-proxy", en, addr, pkg}
	if dryRun {
		var check any = nil
		if enabled && addr != "" {
			cr := runAction([]string{"bridge-check", addr}, 6*time.Second)
			check = map[string]any{"reachable": cr.OK, "message": redactText(strings.TrimSpace(cr.Stdout + cr.Stderr))}
		}
		return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...), "preCheck": check}, false
	}
	// Mandatory pre-flight reachability check before enabling bridge (whitelist safety!).
	if enabled {
		checkArgs := []string{"bridge-check"}
		if addr != "" {
			checkArgs = append(checkArgs, addr)
		}
		cr := runAction(checkArgs, 6*time.Second)
		if !cr.OK {
			return map[string]any{"ok": false, "error": "refusing to enable unreachable SOCKS5 bridge", "detail": redactText(strings.TrimSpace(cr.Stdout + cr.Stderr))}, true
		}
	}
	return guardMutation("nb_bridge_set", map[string]any{"enabled": enabled, "addr": addr, "pkg": pkg}, false, func() (any, bool) {
		r := runAction(cmdArgs, 25*time.Second)
		return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolAppFilterPatch(args map[string]any) (any, bool) {
	op := strArg(args, "op") // add | remove
	pkgs := strSliceArg(args, "packages")
	mode := strArg(args, "mode") // optional override for add (default current or exclude)
	dryRun := boolArg(args, "dryRun", true)
	if op != "add" && op != "remove" {
		return map[string]any{"ok": false, "error": "op must be add or remove"}, true
	}
	if len(pkgs) == 0 {
		return map[string]any{"ok": false, "error": "packages must be non-empty"}, true
	}
	for _, p := range pkgs {
		if !isSafePkg(p) {
			return map[string]any{"ok": false, "error": "invalid package: " + p}, true
		}
	}
	ui := runAction([]string{"ui-state"}, 8*time.Second)
	if !ui.OK {
		return map[string]any{"ok": false, "error": "failed to read current app filter"}, true
	}
	kv := parseUIState(ui.Stdout).KV
	curMode := kv["APP_FILTER_MODE"]
	if mode != "" {
		curMode = mode
	}
	if curMode == "" || curMode == "off" {
		if op == "add" {
			curMode = "exclude"
		}
	}
	curSet := map[string]bool{}
	for _, p := range strings.Split(kv["APP_FILTER_LIST"], ",") {
		if s := strings.TrimSpace(p); s != "" {
			curSet[s] = true
		}
	}
	if op == "add" {
		for _, p := range pkgs {
			curSet[p] = true
		}
	} else {
		for _, p := range pkgs {
			delete(curSet, p)
		}
	}
	next := make([]string, 0, len(curSet))
	for p := range curSet {
		next = append(next, p)
	}
	sort.Strings(next)
	return toolAppFilterSet(map[string]any{"mode": curMode, "packages": next, "dryRun": dryRun})
}

// ---------- Bench History (JSONL, 0600, max 100) ----------

func toolBenchHistory(args map[string]any) (any, bool) {
	op := strArg(args, "op")
	if op == "" {
		op = "list"
	}
	switch op {
	case "list":
		limit := clampInt(intArg(args, "limit", 20), 20, 1, 100)
		res := runRoot(fmt.Sprintf(`tail -n %d %s 2>/dev/null || true`, limit, shellQuote(benchHistFile)), 5*time.Second)
		items := []map[string]any{}
		for _, line := range strings.Split(res.Stdout, "\n") {
			line = strings.TrimSpace(line)
			if !strings.HasPrefix(line, "{") {
				continue
			}
			var m map[string]any
			if json.Unmarshal([]byte(line), &m) == nil {
				items = append(items, m)
			}
		}
		return map[string]any{"ok": true, "count": len(items), "entries": items}, false
	case "record":
		entry := map[string]any{
			"ts":         time.Now().UTC().Format(time.RFC3339),
			"netType":    strArg(args, "netType"),
			"preset":     strArg(args, "preset"),
			"passed":     intArg(args, "passed", 0),
			"total":      intArg(args, "total", 0),
			"avgMs":      intArg(args, "avgMs", 0),
			"ispVerdict": strArg(args, "ispVerdict"),
			"note":       redactText(strArg(args, "note")),
		}
		b, _ := json.Marshal(entry)
		b64 := base64.StdEncoding.EncodeToString(append(b, '\n'))
		cmd := fmt.Sprintf(
			`umask 077; printf '%%s' %s | base64 -d >> %s; tail -n 100 %s > %s.tmp && mv %s.tmp %s; chmod 600 %s`,
			shellQuote(b64), shellQuote(benchHistFile),
			shellQuote(benchHistFile), shellQuote(benchHistFile),
			shellQuote(benchHistFile), shellQuote(benchHistFile),
			shellQuote(benchHistFile),
		)
		res := runRoot(cmd, 6*time.Second)
		return map[string]any{"ok": res.OK, "recorded": entry}, !res.OK
	case "clear":
		if boolArg(args, "dryRun", true) {
			return map[string]any{"ok": true, "dryRun": true, "wouldClear": benchHistFile}, false
		}
		res := runRoot(fmt.Sprintf(`rm -f %s`, shellQuote(benchHistFile)), 5*time.Second)
		return map[string]any{"ok": res.OK, "cleared": true}, !res.OK
	default:
		return map[string]any{"ok": false, "error": "op must be list, record, or clear"}, true
	}
}

// ---------- UI Prefs, Diag Summary & Non-Secret Backup v2 ----------

func toolUiPrefsGet(_ map[string]any) (any, bool) {
	res := runAction([]string{"ui-prefs-get"}, 5*time.Second)
	prefs := map[string]any{}
	if res.OK && strings.HasPrefix(strings.TrimSpace(res.Stdout), "{") {
		_ = json.Unmarshal([]byte(strings.TrimSpace(res.Stdout)), &prefs)
	}
	return map[string]any{"ok": true, "prefs": prefs}, false
}

func toolUiPrefsSet(args map[string]any) (any, bool) {
	prefs := asMap(args["prefs"])
	dryRun := boolArg(args, "dryRun", true)
	if prefs == nil {
		return map[string]any{"ok": false, "error": "prefs object is required"}, true
	}
	// Merge with existing ui_prefs so callers can update a single key safely.
	curRes := runAction([]string{"ui-prefs-get"}, 5*time.Second)
	merged := map[string]any{}
	if curRes.OK && strings.HasPrefix(strings.TrimSpace(curRes.Stdout), "{") {
		_ = json.Unmarshal([]byte(strings.TrimSpace(curRes.Stdout)), &merged)
	}
	for k, v := range prefs {
		switch k {
		case "favPresets", "presetAliases", "accentTheme", "theme":
			merged[k] = v
		default:
			return map[string]any{"ok": false, "error": "unsupported pref key: " + k}, true
		}
	}
	if dryRun {
		return map[string]any{"ok": true, "dryRun": true, "wouldSave": merged}, false
	}
	b, _ := json.Marshal(merged)
	b64 := base64.StdEncoding.EncodeToString(b)
	return guardMutation("nb_ui_prefs_set", merged, false, func() (any, bool) {
		r := runAction([]string{"ui-prefs-set", b64}, 8*time.Second)
		return map[string]any{"ok": r.OK, "prefs": merged, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolDiagSummary(_ map[string]any) (any, bool) {
	st, _ := toolStatus(nil)
	lk, _ := toolLeakAudit(nil)
	br, _ := toolBridgeCheck(nil)
	lg, _ := toolLogsTail(map[string]any{"maxChars": 2500})
	return map[string]any{
		"ok":     true,
		"status": st,
		"leaks":  lk,
		"bridge": br,
		"logs":   lg,
		"note":   "In-memory sanitized summary; nothing written to /sdcard/Download.",
	}, false
}

func toolBackupExportSafe(_ map[string]any) (any, bool) {
	uiRes := runAction([]string{"ui-state"}, 8*time.Second)
	if !uiRes.OK {
		return map[string]any{"ok": false, "error": "ui-state failed"}, true
	}
	u := parseUIState(uiRes.Stdout)
	kv := u.KV
	gRes := runAction([]string{"groups-list"}, 6*time.Second)
	rRes := runAction([]string{"rules-list"}, 6*time.Second)
	aRes := runAction([]string{"app-rules-list"}, 6*time.Second)
	dRes := runAction([]string{"domain-rules-list"}, 6*time.Second)
	dnsRes := runAction([]string{"dns-get"}, 6*time.Second)
	dnsKV := parseKV(dnsRes.Stdout)
	prefsData, _ := toolUiPrefsGet(nil)

	backup := map[string]any{
		"schema":          "netbypass-ksu-backup-v2-safe",
		"exportedAt":      time.Now().UTC().Format(time.RFC3339),
		"secretsExcluded": true,
		"customGroups":    parsePipeLines(gRes.Stdout, []string{"name", "type", "filter"}),
		"customRules":     parsePipeLines(rRes.Stdout, []string{"type", "tag", "target"}),
		"appRules":        parsePipeLines(aRes.Stdout, []string{"package", "target"}),
		"domainRules":     parsePipeLines(dRes.Stdout, []string{"type", "value", "target"}),
		"proxyDoh":        dnsKV["PROXY_DOH"],
		"directDoh":       dnsKV["DIRECT_DOH"],
		"bootMode":        kv["BOOT_MODE"],
		"autoNet":         kv["AUTO_NET"] == "1",
		"watchdog":        kv["WATCHDOG"] == "1",
		"z2Enabled":       kv["Z2_ENABLED"] != "0",
		"voiceUdp":        kv["Z2_VOICE_UDP"] == "1",
		"quicBlock":       kv["Z2_QUIC_BLOCK"] == "1",
		"wifiPreset":      kv["WIFI_PRESET"],
		"mobilePreset":    kv["MOBILE_PRESET"],
		"appFilter": map[string]any{
			"mode": kv["APP_FILTER_MODE"],
			"list": kv["APP_FILTER_LIST"],
		},
		"uiPrefs": asMap(prefsData)["prefs"],
	}
	return map[string]any{"ok": true, "backup": backup}, false
}

func toolBackupRestoreSafe(args map[string]any) (any, bool) {
	backup := asMap(args["backup"])
	dryRun := boolArg(args, "dryRun", true)
	if backup == nil {
		return map[string]any{"ok": false, "error": "backup object is required"}, true
	}
	schema := fmt.Sprint(backup["schema"])
	if schema != "netbypass-ksu-backup-v2-safe" {
		return map[string]any{"ok": false, "error": "only netbypass-ksu-backup-v2-safe is accepted (secrets never restored via MCP)"}, true
	}
	if dryRun {
		return map[string]any{
			"ok":           true,
			"dryRun":       true,
			"wouldRestore": []string{"dns", "wifiPreset/mobilePreset", "uiPrefs", "appFilter"},
			"note":         "Set dryRun=false to apply with automatic pre-restore snapshot.",
		}, false
	}
	return guardMutation("nb_backup_restore_safe", map[string]any{"schema": schema}, false, func() (any, bool) {
		applied := []string{}
		if p, d := strArg(backup, "proxyDoh"), strArg(backup, "directDoh"); p != "" || d != "" {
			if isSafeDoH(p) && isSafeDoH(d) {
				if runAction([]string{"dns-set", p, d}, 20*time.Second).OK {
					applied = append(applied, "dns")
				}
			}
		}
		if w, m := strArg(backup, "wifiPreset"), strArg(backup, "mobilePreset"); isSafePresetName(w) && isSafePresetName(m) {
			if runAction([]string{"netpreset-both", w, m}, 20*time.Second).OK {
				applied = append(applied, "presets")
			}
		}
		if up := asMap(backup["uiPrefs"]); up != nil {
			_, isErr := toolUiPrefsSet(map[string]any{"prefs": up, "dryRun": false})
			if !isErr {
				applied = append(applied, "uiPrefs")
			}
		}
		return map[string]any{"ok": true, "applied": applied}, false
	})
}
