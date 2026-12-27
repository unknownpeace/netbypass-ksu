package main

import (
	"fmt"
	"net/http"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
)

var (
	deadmanMu     sync.Mutex
	deadmanEvents []map[string]any

	reWDLine = regexp.MustCompile(`(?i)(wifi|mobile|lte|switch|restart|recover|crash|start|stop|reload)`)
)

func recordDeadmanEvent(tool, snapID string, triggered bool, reason string) {
	deadmanMu.Lock()
	defer deadmanMu.Unlock()
	deadmanEvents = append(deadmanEvents, map[string]any{
		"ts":         time.Now().UTC().Format(time.RFC3339),
		"tool":       tool,
		"snapshotId": snapID,
		"rolledBack": triggered,
		"reason":     reason,
	})
	if len(deadmanEvents) > 20 {
		deadmanEvents = deadmanEvents[len(deadmanEvents)-20:]
	}
}

func toolDeadmanStatus(_ map[string]any) (any, bool) {
	deadmanMu.Lock()
	defer deadmanMu.Unlock()
	out := make([]map[string]any, len(deadmanEvents))
	copy(out, deadmanEvents)
	return map[string]any{
		"ok":                true,
		"mihomoHealthyNow":  mhHealthy(),
		"recentChecksCount": len(out),
		"events":            out,
	}, false
}

// ---------- App / Game Profiler (nb_app_profile) ----------

func toolAppProfile(args map[string]any) (any, bool) {
	query := strings.ToLower(strings.TrimSpace(strArg(args, "query")))
	secs := clampInt(intArg(args, "seconds", 6), 6, 2, 15)
	maxEvents := clampInt(intArg(args, "maxEvents", 100), 100, 10, 200)
	if !isSafeQuery(query) {
		return map[string]any{"ok": false, "error": "invalid query"}, true
	}

	// Capture baseline connection IDs before sampling window.
	beforeIDs := map[string]bool{}
	if r := mhRequest(http.MethodGet, "/connections", nil, 4*time.Second); r.OK {
		if root := asMap(r.Data); root != nil {
			for _, item := range asSlice(root["connections"]) {
				if c := asMap(item); c != nil {
					beforeIDs[fmt.Sprint(c["id"])] = true
				}
			}
		}
	}

	// Sample live info logs (captures ephemeral AdBlock REJECTs).
	sampleData, _ := toolAnalyzerSample(map[string]any{
		"seconds":   secs,
		"filter":    query,
		"maxEvents": maxEvents,
	})

	// Capture connections after sampling window and collect matching/new ones.
	seenHosts := map[string]map[string]any{}
	seenProcs := map[string]bool{}
	newCount := 0
	if r := mhRequest(http.MethodGet, "/connections", nil, 4*time.Second); r.OK {
		if root := asMap(r.Data); root != nil {
			for _, item := range asSlice(root["connections"]) {
				c := asMap(item)
				if c == nil {
					continue
				}
				id := fmt.Sprint(c["id"])
				isNew := !beforeIDs[id]
				meta := asMap(c["metadata"])
				host := fmt.Sprint(meta["host"])
				dstIP := fmt.Sprint(meta["destinationIP"])
				proc := fmt.Sprint(meta["process"])
				netType := fmt.Sprint(meta["network"])
				port := fmt.Sprint(meta["destinationPort"])
				target := host
				if target == "" {
					target = dstIP
				}
				hay := strings.ToLower(host + " " + dstIP + " " + proc + " " + fmt.Sprint(c["rulePayload"]))
				if query != "" && !strings.Contains(hay, query) {
					continue
				}
				if isNew {
					newCount++
				}
				if proc != "" && proc != "<nil>" {
					seenProcs[proc] = true
				}
				if target != "" && target != "<nil>" {
					if cur, ok := seenHosts[target]; ok {
						cur["count"] = cur["count"].(int) + 1
						cur["bytes"] = cur["bytes"].(float64) + asFloat(c["upload"]) + asFloat(c["download"])
					} else {
						seenHosts[target] = map[string]any{
							"host":    target,
							"network": netType,
							"port":    port,
							"process": proc,
							"rule":    c["rule"],
							"chains":  c["chains"],
							"isNew":   isNew,
							"count":   1,
							"bytes":   asFloat(c["upload"]) + asFloat(c["download"]),
						}
					}
				}
			}
		}
	}

	hosts := make([]map[string]any, 0, len(seenHosts))
	suggestedDomains := []string{}
	for h, info := range seenHosts {
		hosts = append(hosts, info)
		if isSafeHostOrCIDR(h) && len(suggestedDomains) < 25 {
			suggestedDomains = append(suggestedDomains, h)
		}
	}
	sort.Slice(hosts, func(i, j int) bool { return asFloat(hosts[i]["bytes"]) > asFloat(hosts[j]["bytes"]) })
	sort.Strings(suggestedDomains)

	procs := make([]string, 0, len(seenProcs))
	for p := range seenProcs {
		procs = append(procs, p)
	}
	sort.Strings(procs)

	rejects := []string{}
	if sm := asMap(sampleData); sm != nil {
		for _, ev := range asSlice(sm["events"]) {
			em := asMap(ev)
			if em != nil && em["reject"] == true {
				rejects = append(rejects, fmt.Sprint(em["payload"]))
			}
		}
	}

	return map[string]any{
		"ok":                   true,
		"query":                query,
		"sampledSec":           secs,
		"newConnectionsSeen":   newCount,
		"uniqueHosts":          hosts,
		"detectedProcesses":    procs,
		"adblockRejects":       rejects,
		"suggestedDomainRules": suggestedDomains,
		"note":                 "Read-only profile. Use nb_domain_rule_set or nb_app_rule_set with dryRun=true to preview rules.",
	}, false
}

// ---------- Whitelist Watcher Advice (nb_whitelist_check) ----------

func toolWhitelistCheck(_ map[string]any) (any, bool) {
	probe, _ := toolNetProbe(nil)
	uiRes := runAction([]string{"ui-state"}, 8*time.Second)
	kv := map[string]string{}
	if uiRes.OK {
		kv = parseUIState(uiRes.Stdout).KV
	}
	bridgeEnabled := kv["LOCAL_PROXY_ENABLED"] == "1"
	br, _ := toolBridgeCheck(nil)
	bridgeReachable := false
	if bm := asMap(br); bm != nil {
		bridgeReachable = bm["ok"] == true
	}
	verdict := "UNKNOWN"
	if pm := asMap(probe); pm != nil {
		verdict = fmt.Sprint(pm["verdict"])
	}

	canDisableBridge := verdict == "OK" || verdict == "TSPU_16KB" || verdict == "TSPU_RST"
	advice := "Белый список не подтверждён — проверь детали ISP_RAW."
	switch {
	case verdict == "WHITELIST" && bridgeEnabled && bridgeReachable:
		advice = "Провайдер всё ещё держит белый список РФ. Мост доступен и нужен — НЕ отключай."
	case verdict == "WHITELIST" && !bridgeEnabled:
		advice = "Обнаружен белый список РФ, а мост выключен. Включи локальный SOCKS5-мост или переключись на Wi-Fi."
	case verdict == "OFFLINE":
		advice = "Сырой канал недоступен (OFFLINE). Проверь мобильные данные / Wi-Fi."
	case canDisableBridge && bridgeEnabled:
		advice = "Белый список снят (" + verdict + ")! При желании можно отключить мост и экономить батарею (сначала проверь в dryRun=true)."
	case canDisableBridge && !bridgeEnabled:
		advice = "Белого списка нет (" + verdict + "), мост не требуется."
	}

	return map[string]any{
		"ok":               true,
		"ispVerdict":       verdict,
		"bridgeEnabled":    bridgeEnabled,
		"bridgeAddr":       kv["LOCAL_PROXY_ADDR"],
		"bridgeReachable":  bridgeReachable,
		"canDisableBridge": canDisableBridge,
		"advice":           advice,
		"probe":            probe,
	}, false
}

// ---------- Health & Watchdog Timeline (nb_health_timeline) ----------

func toolHealthTimeline(args map[string]any) (any, bool) {
	limit := clampInt(intArg(args, "limit", 40), 40, 5, 120)
	cmd := fmt.Sprintf(
		`echo "===WD==="; tail -n 120 %s 2>/dev/null; echo "===SVC==="; tail -n 60 %s 2>/dev/null; echo "===MH==="; tail -n 60 %s 2>/dev/null`,
		shellQuote(filepath.Join(runDir, "watchdog.log")),
		shellQuote(filepath.Join(runDir, "service.log")),
		shellQuote(filepath.Join(runDir, "mihomo.log")),
	)
	res := runRoot(cmd, 8*time.Second)
	wdPart, rest, _ := strings.Cut(res.Stdout, "===SVC===")
	wdPart = strings.TrimPrefix(wdPart, "===WD===\n")
	svcPart, mhPart, _ := strings.Cut(rest, "===MH===")

	switches, restarts, errorsCnt := 0, 0, 0
	events := []map[string]string{}
	addLines := func(src, body string, importantOnly bool) {
		for _, l := range strings.Split(body, "\n") {
			l = strings.TrimSpace(redactText(l))
			if l == "" {
				continue
			}
			ll := strings.ToLower(l)
			if strings.Contains(ll, "wifi") || strings.Contains(ll, "mobile") || strings.Contains(ll, "switch") {
				switches++
			}
			if strings.Contains(ll, "restart") || strings.Contains(ll, "started") || strings.Contains(ll, "running") {
				restarts++
			}
			if strings.Contains(ll, "error") || strings.Contains(ll, "err]") || strings.Contains(ll, "fail") || strings.Contains(ll, "crash") {
				errorsCnt++
			}
			if importantOnly && !reWDLine.MatchString(l) {
				continue
			}
			events = append(events, map[string]string{"source": src, "line": l})
		}
	}
	addLines("watchdog", wdPart, true)
	addLines("service", svcPart, false)
	addLines("mihomo", mhPart, false)
	if len(events) > limit {
		events = events[len(events)-limit:]
	}

	st, _ := toolStatus(nil)
	var mhRss, z2Rss any = nil, nil
	if sm := asMap(st); sm != nil {
		mhRss = sm["mhRssKb"]
		z2Rss = sm["z2RssKb"]
	}

	return map[string]any{
		"ok": true,
		"counters": map[string]int{
			"netSwitches": switches,
			"restarts":    restarts,
			"errors":      errorsCnt,
		},
		"memoryKb": map[string]any{
			"mihomo": mhRss,
			"nfqws2": z2Rss,
		},
		"events": events,
	}, false
}

// ---------- DPI Auto-Tune Orchestrator (nb_dpi_auto_tune) ----------

func toolDpiAutoTune(args map[string]any) (any, bool) {
	mode := strArg(args, "mode")
	if mode == "" {
		mode = "quick"
	}
	if mode != "quick" && mode != "all" {
		return map[string]any{"ok": false, "error": "mode must be quick or all"}, true
	}
	targets := strings.TrimSpace(strArg(args, "targets"))
	timeoutSec := clampInt(intArg(args, "timeoutSec", 3), 3, 2, 8)
	dryRun := boolArg(args, "dryRun", true)

	// Step 1: Pre-flight ISP_RAW check (never tune nfqws2 under WHITELIST/OFFLINE).
	probe, _ := toolNetProbe(nil)
	verdict := "UNKNOWN"
	if pm := asMap(probe); pm != nil {
		verdict = fmt.Sprint(pm["verdict"])
	}
	if verdict == "WHITELIST" || verdict == "OFFLINE" {
		return map[string]any{
			"ok":         true,
			"skipped":    true,
			"ispVerdict": verdict,
			"reason":     "ISP_RAW returned " + verdict + " — nfqws2 tuning cannot bypass a whitelist or offline state. Use SOCKS5 bridge or Wi-Fi.",
		}, false
	}

	// Step 2: Verify BYPASS isolation prerequisites.
	caps, _ := toolCapabilities(nil)
	bypassOK := false
	if cm := asMap(caps); cm != nil {
		if rt := asMap(cm["runtime"]); rt != nil {
			bypassOK = rt["bundledCurl"] == true && rt["hasBusybox"] == true
		}
	}
	if !bypassOK {
		return map[string]any{"ok": false, "error": "BYPASS mode prerequisites (bundled curl + busybox) missing"}, true
	}

	hist, _ := toolBenchHistory(map[string]any{"op": "list", "limit": 5})
	if dryRun {
		return map[string]any{
			"ok":            true,
			"dryRun":        true,
			"ispVerdict":    verdict,
			"bypassReady":   true,
			"wouldStart":    map[string]any{"mode": mode, "targets": targets, "timeoutSec": timeoutSec},
			"recentHistory": hist,
			"note":          "Set dryRun=false to launch isolated BYPASS benchmark (NFQUEUE 201).",
		}, false
	}

	benchRes, isErr := toolDpiBenchmark(map[string]any{
		"action":     "start",
		"mode":       mode,
		"targets":    targets,
		"timeoutSec": timeoutSec,
		"dryRun":     false,
	})
	return map[string]any{
		"ok":         !isErr,
		"ispVerdict": verdict,
		"started":    benchRes,
		"nextStep":   "Poll nb_test_status until state == IDLE, compare failures with nb_dpi_docs, then validate any candidate ai_*.txt via nb_dpi_save_preset(op='validate').",
	}, isErr
}
