package main

import (
	"encoding/base64"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"
)

func guardMutation(tool string, args map[string]any, dryRun bool, fn func() (any, bool)) (any, bool) {
	if dryRun {
		res, isErr := fn()
		appendAudit(tool, args, true, !isErr, "dry-run")
		return res, isErr
	}
	autoRollback := boolArg(args, "autoRollback", true)
	if tool == "nb_service_control" || tool == "nb_rollback" || tool == "nb_ui_prefs_set" {
		autoRollback = false
	}

	preHash := computeConfigHash()
	snapID, snapErr := createSnapshot("before " + tool)
	now := time.Now().UTC().Unix()
	tx := txRecord{
		TxID:         snapID,
		Tool:         tool,
		State:        "pending",
		SnapID:       snapID,
		PreHash:      preHash,
		Attempts:     0,
		CreatedAt:    now,
		DeadlineUnix: now + 30,
	}
	if snapID != "" {
		writeTxJournal(tx)
	}

	res, isErr := fn()
	tx.State = "verifying"
	if snapID != "" {
		writeTxJournal(tx)
	}

	healthyAfter, healthReason := verifyHealthL1L2()
	rolledBack := false
	recoveryFailed := false

	if autoRollback && snapID != "" && !healthyAfter {
		// Dead-Man's Switch: give Mihomo/nfqws2 up to 8s to settle after hot-reload before rolling back.
		deadline := time.Now().Add(8 * time.Second)
		for time.Now().Before(deadline) {
			time.Sleep(1500 * time.Millisecond)
			if ok, r := verifyHealthL1L2(); ok {
				healthyAfter, healthReason = true, r
				break
			} else {
				healthReason = r
			}
		}
		if !healthyAfter {
			tx.State = "rolling_back"
			tx.Attempts++
			tx.LastError = healthReason
			writeTxJournal(tx)
			if rbErr := restoreSnapshot(snapID); rbErr == nil {
				rolledBack = true
				tx.State = "rolled_back"
				healthyAfter, _ = verifyHealthL1L2()
				recordDeadmanEvent(tool, snapID, true, healthReason)
			} else {
				recoveryFailed = true
				tx.State = "recovery_failed"
				tx.LastError = rbErr.Error()
				recordDeadmanEvent(tool, snapID, false, "recovery_failed: "+rbErr.Error())
			}
			writeTxJournal(tx)
		}
	} else {
		tx.State = "committed"
		if !healthyAfter {
			tx.LastError = healthReason
		}
		if snapID != "" {
			writeTxJournal(tx)
		}
		recordDeadmanEvent(tool, snapID, false, healthReason)
	}

	note := "applied"
	if snapID != "" {
		note += " tx=" + snapID + " state=" + tx.State
	} else if snapErr != nil {
		note += " snapErr=" + snapErr.Error()
	}
	if rolledBack {
		note += " auto_rolled_back=true"
	} else if recoveryFailed {
		note += " recovery_failed=true"
	} else if !healthyAfter {
		note += " unhealthy=" + healthReason
	}
	appendAudit(tool, args, false, !isErr && healthyAfter && !rolledBack && !recoveryFailed, note)

	if m, ok := res.(map[string]any); ok {
		if snapID != "" {
			m["snapshotId"] = snapID
			m["txState"] = tx.State
		}
		m["mihomoHealthyAfter"] = healthyAfter
		if rolledBack {
			m["autoRolledBack"] = true
			m["ok"] = false
			m["error"] = "Dead-Man's Switch triggered (" + healthReason + "): snapshot verified and auto-restored."
		} else if recoveryFailed {
			m["recoveryFailed"] = true
			m["ok"] = false
			m["error"] = "Transaction Guard recovery failed: " + tx.LastError
		}
		return m, isErr || rolledBack || recoveryFailed
	}
	return res, isErr || rolledBack || recoveryFailed
}

// nb_domain_rule_set: add or delete domain/IP/CIDR rules (e.g. whoer.net -> DIRECT).
func toolDomainRuleSet(args map[string]any) (any, bool) {
	op := strArg(args, "op")
	if op == "" {
		op = "add"
	}
	target := strArg(args, "target")
	values := strSliceArg(args, "values")
	dryRun := boolArg(args, "dryRun", true)

	if len(values) == 0 {
		return map[string]any{"ok": false, "error": "values must be a non-empty list of domains or CIDRs"}, true
	}
	for _, v := range values {
		if !isSafeHostOrCIDR(v) {
			return map[string]any{"ok": false, "error": "invalid domain/IP/CIDR: " + v}, true
		}
	}
	if op == "add" {
		if !isSafeGroupName(target) {
			return map[string]any{"ok": false, "error": "invalid target group name"}, true
		}
		cmdArgs := []string{"domain-rules-add-batch", strings.Join(values, ","), target}
		if dryRun {
			return map[string]any{
				"ok":            true,
				"dryRun":        true,
				"wouldExecute":  append([]string{"action.sh"}, cmdArgs...),
				"note":          "Set dryRun=false to apply with automatic snapshot and mihomo -t validation.",
			}, false
		}
		return guardMutation("nb_domain_rule_set", args, false, func() (any, bool) {
			r := runAction(cmdArgs, 25*time.Second)
			return map[string]any{
				"ok":       r.OK,
				"exitCode": r.ExitCode,
				"output":   redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr)),
			}, !r.OK
		})
	}
	if op == "delete" {
		if dryRun {
			return map[string]any{
				"ok":           true,
				"dryRun":       true,
				"wouldDelete":  values,
				"note":         "Set dryRun=false to delete these domain rules.",
			}, false
		}
		return guardMutation("nb_domain_rule_set", args, false, func() (any, bool) {
			results := []map[string]any{}
			allOK := true
			for _, v := range values {
				r := runAction([]string{"domain-rules-del", v}, 20*time.Second)
				if !r.OK {
					allOK = false
				}
				results = append(results, map[string]any{"value": v, "ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + r.Stderr))})
			}
			return map[string]any{"ok": allOK, "results": results}, !allOK
		})
	}
	if op == "update" {
		if !isSafeGroupName(target) {
			return map[string]any{"ok": false, "error": "invalid target group name"}, true
		}
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldUpdate": values, "newTarget": target}, false
		}
		return guardMutation("nb_domain_rule_set", args, false, func() (any, bool) {
			for _, v := range values {
				_ = runAction([]string{"domain-rules-del", v}, 15*time.Second)
			}
			r := runAction([]string{"domain-rules-add-batch", strings.Join(values, ","), target}, 25*time.Second)
			return map[string]any{"ok": r.OK, "updated": values, "target": target, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
		})
	}
	return map[string]any{"ok": false, "error": "op must be 'add', 'update', or 'delete'"}, true
}

func toolAppRuleSet(args map[string]any) (any, bool) {
	op := strArg(args, "op")
	if op == "" {
		op = "add"
	}
	target := strArg(args, "target")
	pkgs := strSliceArg(args, "packages")
	dryRun := boolArg(args, "dryRun", true)

	if len(pkgs) == 0 {
		return map[string]any{"ok": false, "error": "packages must be non-empty"}, true
	}
	for _, p := range pkgs {
		if !isSafePkg(p) {
			return map[string]any{"ok": false, "error": "invalid package name: " + p}, true
		}
	}
	if op == "add" {
		if !isSafeGroupName(target) {
			return map[string]any{"ok": false, "error": "invalid target group name"}, true
		}
		cmdArgs := []string{"app-rules-add-batch", strings.Join(pkgs, ","), target}
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
		}
		return guardMutation("nb_app_rule_set", args, false, func() (any, bool) {
			r := runAction(cmdArgs, 25*time.Second)
			return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
		})
	}
	if op == "delete" {
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldDelete": pkgs}, false
		}
		return guardMutation("nb_app_rule_set", args, false, func() (any, bool) {
			results := []map[string]any{}
			allOK := true
			for _, p := range pkgs {
				r := runAction([]string{"app-rules-del", p}, 20*time.Second)
				if !r.OK {
					allOK = false
				}
				results = append(results, map[string]any{"package": p, "ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + r.Stderr))})
			}
			return map[string]any{"ok": allOK, "results": results}, !allOK
		})
	}
	if op == "update" {
		if !isSafeGroupName(target) {
			return map[string]any{"ok": false, "error": "invalid target group name"}, true
		}
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldUpdate": pkgs, "newTarget": target}, false
		}
		return guardMutation("nb_app_rule_set", args, false, func() (any, bool) {
			for _, p := range pkgs {
				_ = runAction([]string{"app-rules-del", p}, 15*time.Second)
			}
			r := runAction([]string{"app-rules-add-batch", strings.Join(pkgs, ","), target}, 25*time.Second)
			return map[string]any{"ok": r.OK, "updated": pkgs, "target": target, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
		})
	}
	return map[string]any{"ok": false, "error": "op must be 'add', 'update', or 'delete'"}, true
}

func toolGeoRuleSet(args map[string]any) (any, bool) {
	op := strArg(args, "op")
	if op == "" {
		op = "add"
	}
	target := strArg(args, "target")
	tags := strSliceArg(args, "tags") // e.g. ["geosite:youtube", "geoip:ru"]
	dryRun := boolArg(args, "dryRun", true)

	if len(tags) == 0 {
		return map[string]any{"ok": false, "error": "tags must be non-empty (format: geosite:tag or geoip:tag)"}, true
	}
	for _, t := range tags {
		kind, name, ok := strings.Cut(t, ":")
		if !ok || (kind != "geosite" && kind != "geoip") || !isSafeTag(name) {
			return map[string]any{"ok": false, "error": "invalid geo tag (expected geosite:<tag> or geoip:<tag>): " + t}, true
		}
	}
	if op == "add" {
		if !isSafeGroupName(target) {
			return map[string]any{"ok": false, "error": "invalid target group name"}, true
		}
		cmdArgs := []string{"rules-add-batch", strings.Join(tags, ","), target}
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
		}
		return guardMutation("nb_geo_rule_set", args, false, func() (any, bool) {
			r := runAction(cmdArgs, 25*time.Second)
			return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
		})
	}
	if op == "delete" {
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldDelete": tags}, false
		}
		return guardMutation("nb_geo_rule_set", args, false, func() (any, bool) {
			results := []map[string]any{}
			allOK := true
			for _, t := range tags {
				kind, name, _ := strings.Cut(t, ":")
				r := runAction([]string{"rules-del", kind, name}, 20*time.Second)
				if !r.OK {
					allOK = false
				}
				results = append(results, map[string]any{"tag": t, "ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + r.Stderr))})
			}
			return map[string]any{"ok": allOK, "results": results}, !allOK
		})
	}
	if op == "update" {
		if !isSafeGroupName(target) {
			return map[string]any{"ok": false, "error": "invalid target group name"}, true
		}
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldUpdate": tags, "newTarget": target}, false
		}
		return guardMutation("nb_geo_rule_set", args, false, func() (any, bool) {
			for _, t := range tags {
				kind, name, _ := strings.Cut(t, ":")
				_ = runAction([]string{"rules-del", kind, name}, 15*time.Second)
			}
			r := runAction([]string{"rules-add-batch", strings.Join(tags, ","), target}, 25*time.Second)
			return map[string]any{"ok": r.OK, "updated": tags, "target": target, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
		})
	}
	return map[string]any{"ok": false, "error": "op must be 'add', 'update', or 'delete'"}, true
}

func toolGroupManage(args map[string]any) (any, bool) {
	op := strArg(args, "op")
	name := strArg(args, "name")
	gType := strArg(args, "type")
	if gType == "" {
		gType = "select"
	}
	filter := strArg(args, "filter")
	cascade := boolArg(args, "cascade", false)
	dryRun := boolArg(args, "dryRun", true)

	if !isSafeGroupName(name) {
		return map[string]any{"ok": false, "error": "invalid group name"}, true
	}
	if op == "add" {
		if gType != "select" && gType != "url-test" && gType != "fallback" {
			return map[string]any{"ok": false, "error": "type must be select, url-test, or fallback"}, true
		}
		cmdArgs := []string{"groups-add", name, gType}
		if filter != "" {
			cmdArgs = append(cmdArgs, filter)
		}
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
		}
		return guardMutation("nb_group_manage", args, false, func() (any, bool) {
			r := runAction(cmdArgs, 25*time.Second)
			return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
		})
	}
	if op == "delete" {
		cmdArgs := []string{"groups-del", name}
		if cascade {
			cmdArgs = append(cmdArgs, "--cascade")
		}
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
		}
		return guardMutation("nb_group_manage", args, false, func() (any, bool) {
			r := runAction(cmdArgs, 25*time.Second)
			return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
		})
	}
	return map[string]any{"ok": false, "error": "op must be 'add' or 'delete'"}, true
}

func toolProxySelect(args map[string]any) (any, bool) {
	group := strArg(args, "group")
	node := strArg(args, "node")
	dryRun := boolArg(args, "dryRun", false)

	if !isSafeGroupName(group) || !isSafeGroupName(node) {
		return map[string]any{"ok": false, "error": "invalid group or node name"}, true
	}
	encGroup := url.PathEscape(group)
	if dryRun {
		return map[string]any{
			"ok":           true,
			"dryRun":       true,
			"wouldRequest": "PUT /proxies/" + encGroup,
			"payload":      map[string]string{"name": node},
		}, false
	}
	return guardMutation("nb_proxy_select", args, false, func() (any, bool) {
		r := mhRequest(http.MethodPut, "/proxies/"+encGroup, map[string]string{"name": node}, 6*time.Second)
		if !r.OK {
			return map[string]any{"ok": false, "error": r.Error}, true
		}
		return map[string]any{"ok": true, "group": group, "selected": node}, false
	})
}

func toolProxyPing(args map[string]any) (any, bool) {
	name := strArg(args, "name")
	provider := strArg(args, "provider")
	testURL := strArg(args, "url")
	if testURL == "" {
		testURL = "https://www.gstatic.com/generate_204"
	}
	timeoutMs := clampInt(intArg(args, "timeoutMs", 5000), 5000, 1000, 15000)
	if !isSafeGroupName(name) {
		return map[string]any{"ok": false, "error": "invalid proxy name"}, true
	}
	q := url.Values{}
	q.Set("url", testURL)
	q.Set("timeout", fmt.Sprintf("%d", timeoutMs))

	path := "/proxies/" + url.PathEscape(name) + "/delay?" + q.Encode()
	if provider != "" {
		if !isSafeGroupName(provider) {
			return map[string]any{"ok": false, "error": "invalid provider name"}, true
		}
		path = "/providers/proxies/" + url.PathEscape(provider) + "/" + url.PathEscape(name) + "/healthcheck?" + q.Encode()
	}
	r := mhRequest(http.MethodGet, path, nil, time.Duration(timeoutMs+3000)*time.Millisecond)
	if !r.OK {
		return map[string]any{"ok": false, "error": r.Error}, true
	}
	return map[string]any{"ok": true, "name": name, "result": r.Data}, false
}

func toolConnectionClose(args map[string]any) (any, bool) {
	id := strArg(args, "id")
	if id == "" || strings.ContainsAny(id, `/\?#`) {
		return map[string]any{"ok": false, "error": "invalid connection id"}, true
	}
	r := mhRequest(http.MethodDelete, "/connections/"+url.PathEscape(id), nil, 5*time.Second)
	appendAudit("nb_connection_close", args, false, r.OK, "id="+id)
	if !r.OK {
		return map[string]any{"ok": false, "error": r.Error}, true
	}
	return map[string]any{"ok": true, "closedId": id}, false
}

func toolDpiSetPreset(args map[string]any) (any, bool) {
	scope := strArg(args, "scope") // active | wifi | mobile | both
	if scope == "" {
		scope = "active"
	}
	preset := strArg(args, "preset")
	wifiPreset := strArg(args, "wifiPreset")
	mobilePreset := strArg(args, "mobilePreset")
	dryRun := boolArg(args, "dryRun", false)

	var cmdArgs []string
	switch scope {
	case "active":
		if !isSafePresetName(preset) {
			return map[string]any{"ok": false, "error": "invalid preset .txt filename"}, true
		}
		cmdArgs = []string{"preset", preset}
	case "wifi", "mobile":
		if !isSafePresetName(preset) {
			return map[string]any{"ok": false, "error": "invalid preset .txt filename"}, true
		}
		cmdArgs = []string{"netpreset", scope, preset}
	case "both":
		if !isSafePresetName(wifiPreset) || !isSafePresetName(mobilePreset) {
			return map[string]any{"ok": false, "error": "wifiPreset and mobilePreset must be valid .txt filenames"}, true
		}
		cmdArgs = []string{"netpreset-both", wifiPreset, mobilePreset}
	default:
		return map[string]any{"ok": false, "error": "scope must be active, wifi, mobile, or both"}, true
	}
	if dryRun {
		return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
	}
	return guardMutation("nb_dpi_set_preset", args, false, func() (any, bool) {
		r := runAction(cmdArgs, 20*time.Second)
		return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolDpiSavePreset(args map[string]any) (any, bool) {
	op := strArg(args, "op")
	if op == "" {
		op = "save"
	}
	name := strArg(args, "name")
	content := strArg(args, "content")
	dryRun := boolArg(args, "dryRun", true)

	if !isSafePresetName(name) {
		return map[string]any{"ok": false, "error": "name must be a safe .txt filename"}, true
	}
	if op == "delete" {
		if dryRun {
			return map[string]any{"ok": true, "dryRun": true, "wouldExecute": []string{"action.sh", "preset-delete", name}}, false
		}
		return guardMutation("nb_dpi_save_preset", args, false, func() (any, bool) {
			r := runAction([]string{"preset-delete", name}, 10*time.Second)
			return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
		})
	}
	if strings.TrimSpace(content) == "" {
		return map[string]any{"ok": false, "error": "content is required for save/validate"}, true
	}
	b64 := base64.StdEncoding.EncodeToString([]byte(content))
	valRes := runAction([]string{"preset-validate", b64}, 15*time.Second)
	if op == "validate" || dryRun {
		return map[string]any{
			"ok":     valRes.OK,
			"dryRun": true,
			"name":   name,
			"output": redactText(strings.TrimSpace(valRes.Stdout + "\n" + valRes.Stderr)),
		}, !valRes.OK
	}
	if !valRes.OK {
		return map[string]any{"ok": false, "error": "nfqws2 --dry-run failed", "output": redactText(strings.TrimSpace(valRes.Stdout + "\n" + valRes.Stderr))}, true
	}
	return guardMutation("nb_dpi_save_preset", args, false, func() (any, bool) {
		r := runAction([]string{"preset-save", name, b64}, 15*time.Second)
		return map[string]any{"ok": r.OK, "name": name, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolDpiToggle(args map[string]any) (any, bool) {
	key := strArg(args, "setting") // z2-enabled | voice-udp | quic-block
	enabled := boolArg(args, "enabled", true)
	if key != "z2-enabled" && key != "voice-udp" && key != "quic-block" {
		return map[string]any{"ok": false, "error": "setting must be z2-enabled, voice-udp, or quic-block"}, true
	}
	val := "0"
	if enabled {
		val = "1"
	}
	return guardMutation("nb_dpi_toggle", args, false, func() (any, bool) {
		r := runAction([]string{key, val}, 20*time.Second)
		return map[string]any{"ok": r.OK, "setting": key, "enabled": enabled, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolDaemonToggle(args map[string]any) (any, bool) {
	key := strArg(args, "setting") // watchdog | autonet | boot
	val := strArg(args, "value")
	switch key {
	case "watchdog", "autonet":
		if val != "0" && val != "1" {
			return map[string]any{"ok": false, "error": "value must be '0' or '1'"}, true
		}
	case "boot":
		if val != "auto" && val != "none" {
			return map[string]any{"ok": false, "error": "value must be 'auto' or 'none'"}, true
		}
	default:
		return map[string]any{"ok": false, "error": "setting must be watchdog, autonet, or boot"}, true
	}
	return guardMutation("nb_daemon_toggle", args, false, func() (any, bool) {
		r := runAction([]string{key, val}, 15*time.Second)
		return map[string]any{"ok": r.OK, "setting": key, "value": val, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolDnsSet(args map[string]any) (any, bool) {
	proxyDoh := strArg(args, "proxyDoh")
	directDoh := strArg(args, "directDoh")
	dryRun := boolArg(args, "dryRun", true)
	if !isSafeDoH(proxyDoh) || !isSafeDoH(directDoh) {
		return map[string]any{"ok": false, "error": "DoH URLs must start with https://, tls://, or quic://"}, true
	}
	cmdArgs := []string{"dns-set", proxyDoh, directDoh}
	if dryRun {
		return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
	}
	return guardMutation("nb_dns_set", args, false, func() (any, bool) {
		r := runAction(cmdArgs, 25*time.Second)
		return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolAdblockSet(args map[string]any) (any, bool) {
	list := strings.TrimSpace(strArg(args, "list"))
	force := boolArg(args, "force", false)
	dryRun := boolArg(args, "dryRun", true)
	valid := map[string]bool{
		"off": true, "hagezi-pro": true, "hagezi-proplus": true, "hagezi-ultimate": true,
		"adblock-full": true, "adblock-lite": true, "oisd-big": true, "adguard-dns": true, "1hosts-lite": true,
	}
	if !valid[list] {
		return map[string]any{"ok": false, "error": "invalid AdBlock preset ID"}, true
	}
	cmdArgs := []string{"adblock-set", list}
	if force {
		cmdArgs = append(cmdArgs, "force")
	}
	if dryRun {
		return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
	}
	timeout := 40 * time.Second
	if list == "oisd-big" || list == "adguard-dns" || list == "1hosts-lite" {
		timeout = 120 * time.Second
	}
	return guardMutation("nb_adblock_set", args, false, func() (any, bool) {
		r := runAction(cmdArgs, timeout)
		return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolAppFilterSet(args map[string]any) (any, bool) {
	mode := strArg(args, "mode")
	pkgs := strSliceArg(args, "packages")
	dryRun := boolArg(args, "dryRun", true)
	if mode != "off" && mode != "exclude" && mode != "include" {
		return map[string]any{"ok": false, "error": "mode must be off, exclude, or include"}, true
	}
	for _, p := range pkgs {
		if !isSafePkg(p) {
			return map[string]any{"ok": false, "error": "invalid package: " + p}, true
		}
	}
	cmdArgs := []string{"app-filter", mode, strings.Join(pkgs, ",")}
	if dryRun {
		return map[string]any{"ok": true, "dryRun": true, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
	}
	return guardMutation("nb_app_filter_set", args, false, func() (any, bool) {
		r := runAction(cmdArgs, 25*time.Second)
		return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolServiceControl(args map[string]any) (any, bool) {
	action := strArg(args, "action")
	switch action {
	case "start", "stop", "restart", "reload-z2", "reload-sub", "fwmark-sync", "geo-sync":
	default:
		return map[string]any{"ok": false, "error": "action must be start, stop, restart, reload-z2, reload-sub, fwmark-sync, or geo-sync"}, true
	}
	dryRun := boolArg(args, "dryRun", false)
	if dryRun {
		return map[string]any{"ok": true, "dryRun": true, "wouldExecute": []string{"action.sh", action}}, false
	}
	return guardMutation("nb_service_control", args, false, func() (any, bool) {
		r := runAction([]string{action}, 30*time.Second)
		return map[string]any{"ok": r.OK, "action": action, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	})
}

func toolDpiBenchmark(args map[string]any) (any, bool) {
	action := strArg(args, "action") // start | stop
	if action == "stop" {
		r := runAction([]string{"test-stop"}, 45*time.Second)
		appendAudit("nb_dpi_benchmark", args, false, r.OK, "stop")
		return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	}
	if action == "start" {
		mode := strArg(args, "mode")
		if mode == "" {
			mode = "quick"
		}
		if mode != "quick" && mode != "all" {
			return map[string]any{"ok": false, "error": "mode must be 'quick' or 'all'"}, true
		}
		timeoutSec := clampInt(intArg(args, "timeoutSec", 3), 3, 2, 8)
		targets := strings.TrimSpace(strArg(args, "targets"))
		domains := strings.TrimSpace(strArg(args, "domains"))
		cmdArgs := []string{"test-bg", "--" + mode, fmt.Sprintf("--timeout=%d", timeoutSec)}
		if targets != "" {
			if !isSafeQuery(targets) {
				return map[string]any{"ok": false, "error": "invalid targets"}, true
			}
			cmdArgs = append(cmdArgs, "--targets="+targets)
		}
		if domains != "" {
			if !isSafeQuery(domains) {
				return map[string]any{"ok": false, "error": "invalid domains"}, true
			}
			cmdArgs = append(cmdArgs, "--domains", domains)
		}
		// Pre-flight: refuse non-isolated fallback benchmark (prevents stopping Mihomo).
		caps, _ := toolCapabilities(nil)
		bypassOK := false
		if cm := asMap(caps); cm != nil {
			if rt := asMap(cm["runtime"]); rt != nil {
				bypassOK = rt["bundledCurl"] == true && rt["hasBusybox"] == true
			}
		}
		if boolArg(args, "dryRun", true) {
			return map[string]any{"ok": true, "dryRun": true, "bypassReady": bypassOK, "wouldExecute": append([]string{"action.sh"}, cmdArgs...)}, false
		}
		if !bypassOK {
			return map[string]any{"ok": false, "error": "refusing benchmark: BYPASS prerequisites (bundled curl + busybox) missing"}, true
		}
		r := runAction(cmdArgs, 15*time.Second)
		appendAudit("nb_dpi_benchmark", args, false, r.OK, "start")
		return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
	}
	return map[string]any{"ok": false, "error": "action must be 'start' or 'stop'"}, true
}

func toolUpdateCheck(_ map[string]any) (any, bool) {
	r := runAction([]string{"update-bg", "--check"}, 12*time.Second)
	appendAudit("nb_update_check", nil, false, r.OK, "check")
	return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
}

func toolLogsClear(_ map[string]any) (any, bool) {
	r := runAction([]string{"logs-clear"}, 8*time.Second)
	appendAudit("nb_logs_clear", nil, false, r.OK, "cleared")
	return map[string]any{"ok": r.OK, "output": redactText(strings.TrimSpace(r.Stdout + "\n" + r.Stderr))}, !r.OK
}

func toolRollback(args map[string]any) (any, bool) {
	id := strArg(args, "snapshotId")
	if id == "" {
		return map[string]any{"ok": false, "error": "snapshotId is required"}, true
	}
	if boolArg(args, "dryRun", true) {
		return map[string]any{"ok": true, "dryRun": true, "wouldRestore": id}, false
	}
	err := restoreSnapshot(id)
	healthy := mhHealthy()
	appendAudit("nb_rollback", args, false, err == nil && healthy, id)
	if err != nil {
		return map[string]any{"ok": false, "error": err.Error(), "mihomoHealthyAfter": healthy}, true
	}
	return map[string]any{"ok": true, "restored": id, "mihomoHealthyAfter": healthy}, false
}
