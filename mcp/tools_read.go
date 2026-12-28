package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
)

var (
	reNetLine  = regexp.MustCompile(`^(NET_[A-Z]+):\s*(.*)$`)
	reScheme   = regexp.MustCompile(`^([a-zA-Z0-9+.-]+)://`)
	reProgress = regexp.MustCompile(`\[\d+/\d+\]`)
	reReject   = regexp.MustCompile(`(?i)reject|block`)
)

func toolCapabilities(_ map[string]any) (any, bool) {
	propCmd := fmt.Sprintf(
		`cat %s 2>/dev/null; echo "---CASES---"; sed -n 's/^[[:space:]]*\([a-z0-9][a-z0-9-]*\))[[:space:]]*$/\1/p; s/^[[:space:]]*\([a-z0-9][a-z0-9-]*\)).*/\1/p' %s 2>/dev/null | sort -u`,
		shellQuote(filepath.Join(modDir, "module.prop")), shellQuote(actionSh),
	)
	propRes := runRoot(propCmd, 6*time.Second)
	propPart, casesPart, _ := strings.Cut(propRes.Stdout, "---CASES---")
	prop := parseKV(propPart)
	caseSet := map[string]bool{}
	for _, l := range strings.Split(casesPart, "\n") {
		l = strings.TrimSpace(l)
		if l != "" {
			caseSet[l] = true
		}
	}

	binCmd := fmt.Sprintf(
		`[ -x %s ] && echo BUNDLED_CURL=1 || echo BUNDLED_CURL=0; `+
			`[ -e %s ] && echo TEST_PID=1 || echo TEST_PID=0; `+
			`[ -e %s ] && echo TEST_BYPASS=1 || echo TEST_BYPASS=0; `+
			`[ -f %s ] && echo HAS_DIAG_SH=1 || echo HAS_DIAG_SH=0; `+
			`[ -f %s ] && echo HAS_MIHOMO_SH=1 || echo HAS_MIHOMO_SH=0; `+
			`(command -v busybox >/dev/null 2>&1 || [ -x /data/adb/ksu/bin/busybox ] || [ -x /data/adb/ap/bin/busybox ]) && echo HAS_BUSYBOX=1 || echo HAS_BUSYBOX=0`,
		shellQuote(filepath.Join(modDir, "bin", "curl")),
		shellQuote(filepath.Join(runDir, "test.pid")),
		shellQuote(filepath.Join(runDir, "test.bypass")),
		shellQuote(filepath.Join(modDir, "scripts", "diag.sh")),
		shellQuote(filepath.Join(modDir, "scripts", "mihomo.sh")),
	)
	binKV := parseKV(runRoot(binCmd, 5*time.Second).Stdout)
	mhVer := mhRequest(http.MethodGet, "/version", nil, 3*time.Second)
	uiRes := runAction([]string{"ui-state"}, 10*time.Second)
	nfqOk := false
	if uiRes.OK {
		nfqOk = parseUIState(uiRes.Stdout).KV["NFQUEUE_OK"] == "1"
	}
	vCode, _ := strconv.Atoi(prop["versionCode"])
	mhVerStr := ""
	if m := asMap(mhVer.Data); m != nil {
		mhVerStr = fmt.Sprint(m["version"])
	}

	return map[string]any{
		"module": map[string]any{
			"id":          envOr("NETBYPASS_MOD_ID", prop["id"]),
			"version":     prop["version"],
			"versionCode": vCode,
			"modDir":      modDir,
			"runDir":      runDir,
		},
		"runtime": map[string]any{
			"mihomoApiReachable":     mhVer.OK,
			"mihomoVersion":          mhVerStr,
			"mihomoSecretConfigured": getMihomoSecret() != "",
			"nfqueueOk":              nfqOk,
			"bundledCurl":            binKV["BUNDLED_CURL"] == "1",
			"hasBusybox":             binKV["HAS_BUSYBOX"] == "1",
			"benchmarkRunning":       binKV["TEST_PID"] == "1",
			"benchmarkBypassActive":  binKV["TEST_BYPASS"] == "1",
			"modularScripts": map[string]bool{
				"diagSh":   binKV["HAS_DIAG_SH"] == "1",
				"mihomoSh": binKV["HAS_MIHOMO_SH"] == "1",
			},
		},
		"supportedSubcommands": map[string]bool{
			"netProbe":        caseSet["net-probe"],
			"tetherInfo":      caseSet["tether-info"],
			"uiPrefsGet":      caseSet["ui-prefs-get"],
			"dnsGet":          caseSet["dns-get"],
			"dnsSet":          caseSet["dns-set"],
			"bridgeCheck":     caseSet["bridge-check"],
			"geoSearch":       caseSet["geo-search"],
			"groupsList":      caseSet["groups-list"],
			"rulesList":       caseSet["rules-list"],
			"appRulesList":    caseSet["app-rules-list"],
			"domainRulesList": caseSet["domain-rules-list"],
			"domainRulesAdd":  caseSet["domain-rules-add-batch"],
			"presetRead":      caseSet["preset-read"],
		},
		"totalActionSubcommands": len(caseSet),
		"mode":                   "read+guarded-write",
	}, false
}

func toolStatus(_ map[string]any) (any, bool) {
	uiRes := runAction([]string{"ui-state"}, 10*time.Second)
	if !uiRes.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("ui-state failed (code %d)", uiRes.ExitCode), "detail": redactText(uiRes.Stderr + uiRes.Stdout)}, true
	}
	u := parseUIState(uiRes.Stdout)
	kv := u.KV
	mhVer := mhRequest(http.MethodGet, "/version", nil, 3*time.Second)
	mhConns := mhRequest(http.MethodGet, "/connections", nil, 3*time.Second)

	var activeConns any = nil
	var upTotal, downTotal any = nil, nil
	if m := asMap(mhConns.Data); m != nil {
		if arr := asSlice(m["connections"]); arr != nil {
			activeConns = len(arr)
		}
		upTotal = m["uploadTotal"]
		downTotal = m["downloadTotal"]
	}
	mhVerStr := ""
	if m := asMap(mhVer.Data); m != nil {
		mhVerStr = fmt.Sprint(m["version"])
	}
	mhRss, _ := strconv.Atoi(kv["MH_RSS_KB"])
	z2Rss, _ := strconv.Atoi(kv["Z2_RSS_KB"])
	dnsPort, _ := strconv.Atoi(kv["DNS_PORT"])
	nodesCnt, _ := strconv.Atoi(kv["NODES_CNT"])
	pkgs := []string{}
	for _, p := range strings.Split(kv["APP_FILTER_LIST"], ",") {
		if s := strings.TrimSpace(p); s != "" {
			pkgs = append(pkgs, s)
		}
	}

	return map[string]any{
		"ok":                 true,
		"status":             kv["STATUS"],
		"mhRssKb":            mhRss,
		"z2RssKb":            z2Rss,
		"dnsPort":            dnsPort,
		"hasSubscription":    strings.TrimSpace(kv["SUB"]) != "",
		"subUa":              kv["SUB_UA"],
		"nodesCount":         nodesCnt,
		"presetsCount":       len(u.Presets),
		"customPresetsCount": len(u.CustomPresets),
		"localProxy": map[string]any{
			"enabled": kv["LOCAL_PROXY_ENABLED"] == "1",
			"addr":    kv["LOCAL_PROXY_ADDR"],
			"pkg":     kv["LOCAL_PROXY_PKG"],
			"hasAuth": strings.TrimSpace(kv["LOCAL_PROXY_USER"]) != "" || strings.TrimSpace(kv["LOCAL_PROXY_PASS"]) != "",
		},
		"appFilter": map[string]any{
			"mode":     kv["APP_FILTER_MODE"],
			"packages": pkgs,
		},
		"privateDns":   kv["PRIVATE_DNS"],
		"nfqueueOk":    kv["NFQUEUE_OK"] == "1",
		"watchdog":     kv["WATCHDOG"] == "1",
		"autoNet":      kv["AUTO_NET"] == "1",
		"z2Enabled":    kv["Z2_ENABLED"] != "0",
		"z2VoiceUdp":   kv["Z2_VOICE_UDP"] == "1",
		"z2QuicBlock":  kv["Z2_QUIC_BLOCK"] == "1",
		"wifiPreset":   kv["WIFI_PRESET"],
		"mobilePreset": kv["MOBILE_PRESET"],
		"mihomoApi": map[string]any{
			"reachable":         mhVer.OK,
			"version":           mhVerStr,
			"activeConnections": activeConns,
			"uploadTotal":       upTotal,
			"downloadTotal":     downTotal,
		},
	}, false
}

func toolNetProbe(_ map[string]any) (any, bool) {
	res := runAction([]string{"net-probe"}, 30*time.Second)
	if !res.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("net-probe failed (code %d)", res.ExitCode), "raw": redactText(res.Stdout + "\n" + res.Stderr)}, true
	}
	details := map[string]string{}
	for _, line := range strings.Split(res.Stdout, "\n") {
		line = strings.TrimSpace(line)
		if m := reNetLine.FindStringSubmatch(line); len(m) == 3 {
			details[strings.ToLower(m[1])] = m[2]
		}
	}
	verdict := "UNKNOWN"
	if p := strings.Fields(details["net_probe"]); len(p) > 0 {
		verdict = p[0]
	}
	return map[string]any{"ok": true, "verdict": verdict, "details": details, "raw": redactText(strings.TrimSpace(res.Stdout))}, false
}

func toolTetherInfo(args map[string]any) (any, bool) {
	redactMac := boolArg(args, "redactMac", true)
	res := runAction([]string{"tether-info"}, 10*time.Second)
	if !res.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("tether-info failed (code %d)", res.ExitCode)}, true
	}
	active, mhApi := false, false
	ifaces := []map[string]string{}
	clients := []map[string]any{}
	mhConn := map[string]int{}
	var traffic map[string]int64
	for _, line := range strings.Split(res.Stdout, "\n") {
		line = strings.TrimSpace(line)
		switch {
		case line == "ACTIVE=1":
			active = true
		case line == "MH_API=1":
			mhApi = true
		case strings.HasPrefix(line, "IFACE="):
			parts := strings.Split(line[6:], "|")
			name, addr := parts[0], ""
			if len(parts) > 1 {
				addr = parts[1]
			}
			ifaces = append(ifaces, map[string]string{"name": name, "addr": addr})
		case strings.HasPrefix(line, "CLIENT="):
			parts := strings.Split(line[7:], "|")
			ip, mac, st := "", "", ""
			if len(parts) > 1 {
				ip = parts[1]
			}
			if len(parts) > 2 {
				mac = maskMAC(parts[2], redactMac)
			}
			if len(parts) > 3 {
				st = parts[3]
			}
			clients = append(clients, map[string]any{"iface": parts[0], "ip": ip, "mac": mac, "state": st})
		case strings.HasPrefix(line, "TRAFFIC="):
			parts := strings.Split(line[8:], "|")
			tx, rx := int64(0), int64(0)
			if len(parts) > 0 {
				tx, _ = strconv.ParseInt(parts[0], 10, 64)
			}
			if len(parts) > 1 {
				rx, _ = strconv.ParseInt(parts[1], 10, 64)
			}
			traffic = map[string]int64{"tx": tx, "rx": rx}
		case strings.HasPrefix(line, "MH_CONN="):
			parts := strings.Split(line[8:], "|")
			if len(parts) >= 2 && parts[0] != "" {
				c, _ := strconv.Atoi(parts[1])
				mhConn[parts[0]] = c
			}
		}
	}
	for _, c := range clients {
		ip, _ := c["ip"].(string)
		if cnt, ok := mhConn[ip]; ok {
			c["activeConnections"] = cnt
		}
	}
	return map[string]any{
		"ok":                   true,
		"active":               active,
		"mhApi":                mhApi,
		"interfaces":           ifaces,
		"clients":              clients,
		"traffic":              traffic,
		"connectionCountsByIp": mhConn,
	}, false
}

func toolConnections(args map[string]any) (any, bool) {
	clientIP := strArg(args, "clientIp")
	hostFilter := strings.ToLower(strArg(args, "host"))
	limit := clampInt(intArg(args, "limit", 50), 50, 1, 200)

	r := mhRequest(http.MethodGet, "/connections", nil, 5*time.Second)
	if !r.OK {
		return map[string]any{"ok": false, "error": r.Error}, true
	}
	root := asMap(r.Data)
	rawList := asSlice(root["connections"])
	filtered := make([]map[string]any, 0, len(rawList))
	for _, item := range rawList {
		c := asMap(item)
		if c == nil {
			continue
		}
		meta := asMap(c["metadata"])
		src := fmt.Sprint(meta["sourceIP"])
		h := fmt.Sprint(meta["host"])
		dst := fmt.Sprint(meta["destinationIP"])
		if clientIP != "" && src != clientIP {
			continue
		}
		if hostFilter != "" && !strings.Contains(strings.ToLower(h), hostFilter) && !strings.Contains(strings.ToLower(dst), hostFilter) {
			continue
		}
		filtered = append(filtered, map[string]any{
			"id":              c["id"],
			"network":         meta["network"],
			"sourceIP":        src,
			"host":            h,
			"destinationIP":   dst,
			"destinationPort": meta["destinationPort"],
			"process":         meta["process"],
			"rule":            c["rule"],
			"rulePayload":     c["rulePayload"],
			"chains":          c["chains"],
			"upload":          asFloat(c["upload"]),
			"download":        asFloat(c["download"]),
		})
	}
	sort.Slice(filtered, func(i, j int) bool {
		ti := asFloat(filtered[i]["upload"]) + asFloat(filtered[i]["download"])
		tj := asFloat(filtered[j]["upload"]) + asFloat(filtered[j]["download"])
		return ti > tj
	})
	total := len(filtered)
	if len(filtered) > limit {
		filtered = filtered[:limit]
	}
	return map[string]any{
		"ok":            true,
		"totalMatched":  total,
		"returned":      len(filtered),
		"truncated":     total > limit,
		"uploadTotal":   root["uploadTotal"],
		"downloadTotal": root["downloadTotal"],
		"connections":   filtered,
	}, false
}

func toolProxyGroups(_ map[string]any) (any, bool) {
	pr := mhRequest(http.MethodGet, "/proxies", nil, 5*time.Second)
	if !pr.OK {
		return map[string]any{"ok": false, "error": pr.Error}, true
	}
	pv := mhRequest(http.MethodGet, "/providers/proxies", nil, 5*time.Second)
	groupTypes := map[string]bool{"Selector": true, "URLTest": true, "Fallback": true, "LoadBalance": true}
	groups := []map[string]any{}
	if root := asMap(pr.Data); root != nil {
		if pm := asMap(root["proxies"]); pm != nil {
			for name, raw := range pm {
				p := asMap(raw)
				if p == nil {
					continue
				}
				t := fmt.Sprint(p["type"])
				if !groupTypes[t] {
					continue
				}
				allSlice := asSlice(p["all"])
				allOut := make([]any, 0, minInt(len(allSlice), 60))
				for i := 0; i < len(allSlice) && i < 60; i++ {
					allOut = append(allOut, allSlice[i])
				}
				var lastDelay any = nil
				if hist := asSlice(p["history"]); len(hist) > 0 {
					if hm := asMap(hist[len(hist)-1]); hm != nil {
						lastDelay = hm["delay"]
					}
				}
				groups = append(groups, map[string]any{
					"name":      name,
					"type":      t,
					"now":       p["now"],
					"count":     len(allSlice),
					"all":       allOut,
					"lastDelay": lastDelay,
				})
			}
		}
	}
	sort.Slice(groups, func(i, j int) bool {
		return fmt.Sprint(groups[i]["name"]) < fmt.Sprint(groups[j]["name"])
	})

	providers := []map[string]any{}
	if root := asMap(pv.Data); pv.OK && root != nil {
		if pm := asMap(root["providers"]); pm != nil {
			for name, raw := range pm {
				p := asMap(raw)
				if p == nil || fmt.Sprint(p["vehicleType"]) == "Compatible" {
					continue
				}
				list := asSlice(p["proxies"])
				alive := 0
				protos := map[string]int{}
				for _, ni := range list {
					nm := asMap(ni)
					if nm == nil {
						continue
					}
					if hist := asSlice(nm["history"]); len(hist) > 0 {
						if hm := asMap(hist[len(hist)-1]); hm != nil && asFloat(hm["delay"]) > 0 {
							alive++
						}
					}
					pt := fmt.Sprint(nm["type"])
					if pt == "" {
						pt = "unknown"
					}
					protos[pt]++
				}
				providers = append(providers, map[string]any{
					"name":        name,
					"vehicleType": p["vehicleType"],
					"updatedAt":   p["updatedAt"],
					"total":       len(list),
					"alive":       alive,
					"protocols":   protos,
				})
			}
		}
	}
	return map[string]any{"ok": true, "groups": groups, "providers": providers}, false
}

func toolSubSummary(_ map[string]any) (any, bool) {
	sub := mhRequest(http.MethodGet, "/providers/proxies/main-sub", nil, 5*time.Second)
	nodesRes := runAction([]string{"nodes-read"}, 6*time.Second)
	uiRes := runAction([]string{"ui-state"}, 8*time.Second)

	protos := map[string]int{}
	customCnt := 0
	if nodesRes.OK {
		for _, line := range strings.Split(nodesRes.Stdout, "\n") {
			s := strings.TrimSpace(line)
			if s == "" || strings.HasPrefix(s, "#") {
				continue
			}
			if m := reScheme.FindStringSubmatch(s); len(m) == 2 {
				customCnt++
				protos[strings.ToLower(m[1])]++
			}
		}
	}
	kv := map[string]string{}
	if uiRes.OK {
		kv = parseUIState(uiRes.Stdout).KV
	}

	var subInfo map[string]any
	if sub.OK {
		root := asMap(sub.Data)
		info := asMap(root["subscriptionInfo"])
		var quota any = nil
		if info != nil {
			quota = map[string]any{
				"uploadBytes":   info["Upload"],
				"downloadBytes": info["Download"],
				"totalBytes":    info["Total"],
				"expireUnix":    info["Expire"],
			}
		}
		subInfo = map[string]any{
			"totalNodes": len(asSlice(root["proxies"])),
			"updatedAt":  root["updatedAt"],
			"quota":      quota,
		}
	} else {
		subInfo = map[string]any{"reachable": false, "error": sub.Error}
	}

	return map[string]any{
		"ok":                   true,
		"hasSubscription":      strings.TrimSpace(kv["SUB"]) != "",
		"subUa":                kv["SUB_UA"],
		"subscriptionProvider": subInfo,
		"customNodes": map[string]any{
			"count":     customCnt,
			"protocols": protos,
			"note":      "Raw node URIs and subscription URL are intentionally redacted.",
		},
	}, false
}

func toolRulesOverview(args map[string]any) (any, bool) {
	liveLimit := clampInt(intArg(args, "liveLimit", 60), 60, 1, 200)
	offset := intArg(args, "offset", 0)
	if offset < 0 {
		offset = 0
	}

	gRes := runAction([]string{"groups-list"}, 6*time.Second)
	rRes := runAction([]string{"rules-list"}, 6*time.Second)
	aRes := runAction([]string{"app-rules-list"}, 6*time.Second)
	dRes := runAction([]string{"domain-rules-list"}, 6*time.Second)
	live := mhRequest(http.MethodGet, "/rules", nil, 5*time.Second)

	liveItems := []map[string]any{}
	totalLive := 0
	if root := asMap(live.Data); live.OK && root != nil {
		arr := asSlice(root["rules"])
		totalLive = len(arr)
		end := minInt(totalLive, offset+liveLimit)
		for i := offset; i < end; i++ {
			rm := asMap(arr[i])
			if rm != nil {
				liveItems = append(liveItems, map[string]any{
					"type":    rm["type"],
					"payload": rm["payload"],
					"proxy":   rm["proxy"],
				})
			}
		}
	}

	return map[string]any{
		"ok":             true,
		"customGroups":   parsePipeLines(gRes.Stdout, []string{"name", "type", "filter"}),
		"customGeoRules": parsePipeLines(rRes.Stdout, []string{"type", "tag", "target"}),
		"appRules":       parsePipeLines(aRes.Stdout, []string{"package", "target"}),
		"domainRules":    parsePipeLines(dRes.Stdout, []string{"type", "value", "target"}),
		"liveRules": map[string]any{
			"reachable": live.OK,
			"total":     totalLive,
			"offset":    offset,
			"returned":  len(liveItems),
			"items":     liveItems,
		},
	}, false
}

func toolGeoSearch(args map[string]any) (any, bool) {
	q := strArg(args, "query")
	if !isSafeQuery(q) {
		return map[string]any{"ok": false, "error": "invalid query characters"}, true
	}
	res := runAction([]string{"geo-search", q}, 6*time.Second)
	if !res.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("geo-search failed (code %d)", res.ExitCode)}, true
	}
	tags := []string{}
	for _, l := range strings.Split(res.Stdout, "\n") {
		l = strings.TrimSpace(l)
		if strings.Contains(l, ":") {
			tags = append(tags, l)
		}
	}
	return map[string]any{"ok": true, "query": q, "count": len(tags), "tags": tags}, false
}

func toolAppsList(args map[string]any) (any, bool) {
	q := strings.ToLower(strArg(args, "query"))
	if !isSafeQuery(q) {
		return map[string]any{"ok": false, "error": "invalid query characters"}, true
	}
	includeSys := boolArg(args, "includeSystem", false)
	limit := clampInt(intArg(args, "limit", 100), 100, 1, 300)

	appsRes := runAction([]string{"app-list"}, 12*time.Second)
	if !appsRes.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("app-list failed (code %d)", appsRes.ExitCode)}, true
	}
	uiRes := runAction([]string{"ui-state"}, 6*time.Second)
	kv := map[string]string{}
	if uiRes.OK {
		kv = parseUIState(uiRes.Stdout).KV
	}
	rows := parsePipeLines(appsRes.Stdout, []string{"userId", "uid", "package", "isSys"})
	out := []map[string]any{}
	for _, row := range rows {
		isSys := row["isSys"] == "1"
		if !includeSys && isSys {
			continue
		}
		if q != "" && !strings.Contains(strings.ToLower(row["package"]), q) {
			continue
		}
		uid, _ := strconv.Atoi(row["uid"])
		userID, _ := strconv.Atoi(row["userId"])
		out = append(out, map[string]any{
			"userId":   userID,
			"uid":      uid,
			"package":  row["package"],
			"isSystem": isSys,
		})
	}
	total := len(out)
	if len(out) > limit {
		out = out[:limit]
	}
	return map[string]any{
		"ok":           true,
		"filterMode":   kv["APP_FILTER_MODE"],
		"totalMatched": total,
		"returned":     len(out),
		"truncated":    total > limit,
		"apps":         out,
	}, false
}

func toolDpiPresets(args map[string]any) (any, bool) {
	presetName := strArg(args, "presetName")
	if presetName != "" && !isSafePresetName(presetName) {
		return map[string]any{"ok": false, "error": "invalid presetName (must be safe .txt filename)"}, true
	}
	uiRes := runAction([]string{"ui-state"}, 8*time.Second)
	if !uiRes.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("ui-state failed (code %d)", uiRes.ExitCode)}, true
	}
	u := parseUIState(uiRes.Stdout)
	prefsRes := runAction([]string{"ui-prefs-get"}, 5*time.Second)
	uiPrefs := map[string]any{}
	if prefsRes.OK && strings.HasPrefix(strings.TrimSpace(prefsRes.Stdout), "{") {
		_ = json.Unmarshal([]byte(strings.TrimSpace(prefsRes.Stdout)), &uiPrefs)
	}
	resp := map[string]any{
		"ok":            true,
		"z2Enabled":     u.KV["Z2_ENABLED"] != "0",
		"z2VoiceUdp":    u.KV["Z2_VOICE_UDP"] == "1",
		"z2QuicBlock":   u.KV["Z2_QUIC_BLOCK"] == "1",
		"wifiPreset":    u.KV["WIFI_PRESET"],
		"mobilePreset":  u.KV["MOBILE_PRESET"],
		"presets":       u.Presets,
		"customPresets": u.CustomPresets,
		"uiPrefs":       uiPrefs,
	}
	if presetName != "" {
		pr := runAction([]string{"preset-read", presetName}, 6*time.Second)
		if !pr.OK {
			return map[string]any{"ok": false, "error": "cannot read preset " + presetName}, true
		}
		resp["presetName"] = presetName
		resp["content"] = pr.Stdout
	}
	return resp, false
}

func toolPresetCompare(args map[string]any) (any, bool) {
	a, b := strArg(args, "presetA"), strArg(args, "presetB")
	if !isSafePresetName(a) || !isSafePresetName(b) {
		return map[string]any{"ok": false, "error": "presetA and presetB must be safe .txt filenames"}, true
	}
	aRes := runAction([]string{"preset-read", a}, 6*time.Second)
	bRes := runAction([]string{"preset-read", b}, 6*time.Second)
	if !aRes.OK {
		return map[string]any{"ok": false, "error": "cannot read " + a}, true
	}
	if !bRes.OK {
		return map[string]any{"ok": false, "error": "cannot read " + b}, true
	}
	norm := func(s string) ([]string, map[string]bool) {
		out := []string{}
		set := map[string]bool{}
		for _, l := range strings.Split(s, "\n") {
			l = strings.TrimSpace(l)
			if l != "" && !strings.HasPrefix(l, "#") {
				out = append(out, l)
				set[l] = true
			}
		}
		return out, set
	}
	la, sa := norm(aRes.Stdout)
	lb, sb := norm(bRes.Stdout)
	onlyA, onlyB := []string{}, []string{}
	common := 0
	for _, l := range la {
		if sb[l] {
			common++
		} else {
			onlyA = append(onlyA, l)
		}
	}
	for _, l := range lb {
		if !sa[l] {
			onlyB = append(onlyB, l)
		}
	}
	identical := len(la) == len(lb) && len(onlyA) == 0 && len(onlyB) == 0
	return map[string]any{
		"ok":          true,
		"presetA":     a,
		"presetB":     b,
		"identical":   identical,
		"onlyInA":     onlyA,
		"onlyInB":     onlyB,
		"commonCount": common,
	}, false
}

func toolDnsGet(_ map[string]any) (any, bool) {
	res := runAction([]string{"dns-get"}, 6*time.Second)
	if !res.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("dns-get failed (code %d)", res.ExitCode)}, true
	}
	kv := parseKV(res.Stdout)
	return map[string]any{"ok": true, "proxyDoh": kv["PROXY_DOH"], "directDoh": kv["DIRECT_DOH"]}, false
}

func toolAdblockGet(_ map[string]any) (any, bool) {
	res := runAction([]string{"adblock-get"}, 6*time.Second)
	if !res.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("adblock-get failed (code %d)", res.ExitCode)}, true
	}
	kv := parseKV(res.Stdout)
	cached := []string{}
	if kv["CACHED"] != "" {
		for _, p := range strings.Split(kv["CACHED"], ",") {
			p = strings.TrimSpace(p)
			if p != "" {
				cached = append(cached, p)
			}
		}
	}
	return map[string]any{
		"ok":     true,
		"active": kv["ADBLOCK_LIST"],
		"cached": cached,
	}, false
}

func toolBridgeCheck(args map[string]any) (any, bool) {
	addr := strArg(args, "addr")
	if addr != "" && !isSafeAddr(addr) {
		return map[string]any{"ok": false, "error": "invalid host:port address"}, true
	}
	cmdArgs := []string{"bridge-check"}
	if addr != "" {
		cmdArgs = append(cmdArgs, addr)
	}
	res := runAction(cmdArgs, 8*time.Second)
	msg := strings.TrimSpace(res.Stdout)
	if msg == "" {
		msg = strings.TrimSpace(res.Stderr)
	}
	return map[string]any{"ok": res.OK, "exitCode": res.ExitCode, "message": redactText(msg)}, false
}

func toolLogsTail(args map[string]any) (any, bool) {
	maxChars := clampInt(intArg(args, "maxChars", 6000), 6000, 500, 24000)
	logName := strings.ToLower(strings.TrimSpace(strArg(args, "logName")))
	if logName == "" || logName == "all" {
		res := runAction([]string{"logs-tail"}, 10*time.Second)
		if !res.OK {
			return map[string]any{"ok": false, "error": fmt.Sprintf("logs-tail failed (code %d)", res.ExitCode)}, true
		}
		safe := redactText(res.Stdout)
		trunc := len(safe) > maxChars
		if trunc {
			safe = safe[len(safe)-maxChars:]
		}
		return map[string]any{"ok": true, "logName": "all", "truncated": trunc, "text": safe}, false
	}
	allowed := map[string]string{
		"mihomo":   "mihomo.log",
		"zapret2":  "zapret2.log",
		"watchdog": "watchdog.log",
		"service":  "service.log",
		"update":   "update.log",
		"test":     "test.log",
		"dryrun":   "dryrun.log",
	}
	fname, ok := allowed[logName]
	if !ok {
		return map[string]any{"ok": false, "error": "logName must be all, mihomo, zapret2, watchdog, service, update, test, or dryrun"}, true
	}
	res := runRoot(fmt.Sprintf(`tail -n 120 %s 2>/dev/null || true`, shellQuote(filepath.Join(runDir, fname))), 6*time.Second)
	safe := redactText(res.Stdout)
	trunc := len(safe) > maxChars
	if trunc {
		safe = safe[len(safe)-maxChars:]
	}
	return map[string]any{"ok": true, "logName": logName, "truncated": trunc, "text": safe}, false
}

func toolJobStatus(kind string) (any, bool) {
	cmd := "test-status"
	if kind == "update" {
		cmd = "update-status"
	}
	res := runAction([]string{cmd}, 8*time.Second)
	if !res.OK {
		return map[string]any{"ok": false, "error": fmt.Sprintf("%s failed (code %d)", cmd, res.ExitCode)}, true
	}
	state, body, _ := strings.Cut(res.Stdout, "\n")
	state = strings.TrimSpace(state)
	body = redactText(strings.TrimSpace(body))
	var lastProg any = nil
	if m := reProgress.FindAllString(body, -1); len(m) > 0 {
		lastProg = m[len(m)-1]
	}
	if len(body) > 6000 {
		body = body[len(body)-6000:]
	}
	return map[string]any{
		"ok":           true,
		"running":      state == "RUNNING",
		"state":        state,
		"lastProgress": lastProg,
		"logTail":      body,
	}, false
}

func toolLeakAudit(_ map[string]any) (any, bool) {
	cmd := strings.Join([]string{
		`echo "===PRIVATE_DNS==="`,
		`settings get global private_dns_mode 2>/dev/null || echo unknown`,
		`echo "===IP_RULE==="`,
		`ip -4 rule show 2>/dev/null | head -n 40`,
		`echo "===FILTER_GUARD==="`,
		`iptables -w 3 -nL MH_DNS_GUARD -v 2>/dev/null || echo MISSING`,
		`echo "===NAT_LOCAL_DNS==="`,
		`iptables -w 3 -t nat -nL MH_LOCAL_DNS -v 2>/dev/null || echo MISSING`,
		`echo "===MANGLE_Z2==="`,
		`iptables -w 3 -t mangle -nL ZAPRET2_POST -v 2>/dev/null || echo MISSING`,
		`echo "===IP6_BLOCK==="`,
		`ip6tables -w 3 -nL MH_BLOCK6 -v 2>/dev/null || echo MISSING`,
	}, "; ")
	res := runRoot(cmd, 10*time.Second)
	sections := map[string][]string{}
	cur := "RAW"
	for _, line := range strings.Split(res.Stdout, "\n") {
		if strings.HasPrefix(line, "===") && strings.HasSuffix(line, "===") && len(line) > 6 {
			cur = line[3 : len(line)-3]
			continue
		}
		sections[cur] = append(sections[cur], line)
	}
	privateDns := strings.TrimSpace(strings.Join(sections["PRIVATE_DNS"], ""))
	ipRuleText := strings.Join(sections["IP_RULE"], "\n")
	present := func(k string) bool { return !strings.Contains(strings.Join(sections[k], "\n"), "MISSING") }

	return map[string]any{
		"ok": res.OK,
		"summary": map[string]any{
			"privateDnsMode":    privateDns,
			"privateDnsSafe":    privateDns == "off" || privateDns == "null" || privateDns == "",
			"mhDnsGuardActive":  present("FILTER_GUARD"),
			"mhLocalDnsActive":  present("NAT_LOCAL_DNS"),
			"zapret2PostActive": present("MANGLE_Z2"),
			"ipv6BlockActive":   present("IP6_BLOCK"),
			"hasTunRule9010":    strings.Contains(ipRuleText, "9010:"),
			"hasFwmarkRule8992": strings.Contains(ipRuleText, "8992:") || strings.Contains(ipRuleText, "0x40000000"),
			"hasMhMarkRule8990": strings.Contains(ipRuleText, "8990:") || strings.Contains(ipRuleText, "0x20000000"),
		},
		"details": map[string]any{
			"ipRules":      nonEmptySlice(sections["IP_RULE"], 40),
			"mhDnsGuard":   nonEmptySlice(sections["FILTER_GUARD"], 12),
			"mhLocalDns":   nonEmptySlice(sections["NAT_LOCAL_DNS"], 12),
			"zapret2Post":  nonEmptySlice(sections["MANGLE_Z2"], 15),
			"ipv6Block":    nonEmptySlice(sections["IP6_BLOCK"], 12),
		},
	}, false
}

func toolExplainHost(args map[string]any) (any, bool) {
	host := strArg(args, "host")
	if !isSafeHostOrCIDR(host) {
		return map[string]any{"ok": false, "error": "invalid hostname or IP"}, true
	}
	needle := strings.ToLower(host)
	runProbe := boolArg(args, "runIspProbe", false)

	connsData, _ := toolConnections(map[string]any{"host": needle, "limit": 20})
	rulesData, _ := toolRulesOverview(map[string]any{"liveLimit": 150, "offset": 0})
	logsData, _ := toolLogsTail(map[string]any{"maxChars": 6000})

	matchingDomain := []map[string]string{}
	if rm, ok := rulesData.(map[string]any); ok {
		if dr, ok := rm["domainRules"].([]map[string]string); ok {
			for _, r := range dr {
				v := strings.ToLower(r["value"])
				if v != "" && (strings.Contains(needle, v) || strings.Contains(v, needle)) {
					matchingDomain = append(matchingDomain, r)
				}
			}
		}
	}
	matchingLive := []map[string]any{}
	if rm, ok := rulesData.(map[string]any); ok {
		if lr, ok := rm["liveRules"].(map[string]any); ok {
			if items, ok := lr["items"].([]map[string]any); ok {
				for _, it := range items {
					if strings.Contains(strings.ToLower(fmt.Sprint(it["payload"])), needle) {
						matchingLive = append(matchingLive, it)
					}
				}
			}
		}
	}
	adblockHits := []string{}
	if lm, ok := logsData.(map[string]any); ok {
		for _, line := range strings.Split(fmt.Sprint(lm["text"]), "\n") {
			if strings.Contains(strings.ToLower(line), needle) && reReject.MatchString(line) {
				adblockHits = append(adblockHits, line)
			}
		}
	}
	if len(adblockHits) > 10 {
		adblockHits = adblockHits[len(adblockHits)-10:]
	}

	activeConns := []map[string]any{}
	if cm, ok := connsData.(map[string]any); ok {
		if arr, ok := cm["connections"].([]map[string]any); ok {
			activeConns = arr
		}
	}

	var ispProbe any = nil
	if runProbe {
		ispProbe, _ = toolNetProbe(nil)
	}
	hints := []string{}
	if len(adblockHits) > 0 {
		hints = append(hints, "Found REJECT/block log entries — check hagezi-pro / AdBlock filter.")
	}
	if len(matchingDomain) > 0 {
		hints = append(hints, "Host matches explicit user domain rule(s).")
	}
	if len(activeConns) == 0 {
		hints = append(hints, "No active live connections currently match this host.")
	}

	return map[string]any{
		"ok":                  true,
		"host":                host,
		"activeConnections":   activeConns,
		"matchingDomainRules": matchingDomain,
		"matchingLiveRules":   matchingLive,
		"adblockLogHits":      adblockHits,
		"ispProbe":            ispProbe,
		"hints":               hints,
	}, false
}

func toolSnapshotsList(_ map[string]any) (any, bool) {
	return map[string]any{"ok": true, "snapshots": listSnapshots()}, false
}

func nonEmptySlice(in []string, max int) []string {
	out := []string{}
	for _, s := range in {
		if strings.TrimSpace(s) != "" {
			out = append(out, s)
			if len(out) >= max {
				break
			}
		}
	}
	return out
}

func minInt(a, b int) int {
	if a < b {
		return a
	}
	return b
}
