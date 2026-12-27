package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode"
)

var (
	modDir   = envOr("NETBYPASS_MOD_DIR", "/data/adb/modules/netbypass_ksu")
	runDir   = envOr("NETBYPASS_RUN_DIR", "/data/adb/netbypass_ksu")
	actionSh = filepath.Join(modDir, "action.sh")
	mhAPI    = strings.TrimRight(envOr("NETBYPASS_MH_API", "http://127.0.0.1:9090"), "/")
	snapDir  = filepath.Join(runDir, "mcp_snapshots")
	auditLog = filepath.Join(runDir, "mcp_audit.log")
	txFile   = filepath.Join(runDir, "mcp_tx.json")

	secretMu     sync.Mutex
	cachedSecret string
	secretLoaded bool

	httpClient = &http.Client{Timeout: 8 * time.Second}

	reProxyURI = regexp.MustCompile(`(?i)\b(vless|vmess|trojan|ss|ssr|hysteria2|hy2|tuic|wireguard|wg|socks5|http|https)://[^\s"'<>]+`)
	reQueryTok = regexp.MustCompile(`(?i)([?&](?:token|key|pass|password|secret|auth|uuid|sig|signature)=)[^&\s"'<>]+`)
	reKVSecret = regexp.MustCompile(`(?i)((?:LOCAL_PROXY_PASS|LOCAL_PROXY_USER|SUB|secret|password|token|authorization)[=:]\s*)([^\s"',}]+)`)
	reSafeHost = regexp.MustCompile(`^[a-zA-Z0-9._:/-]+$`)
	reSafeAddr = regexp.MustCompile(`^[a-zA-Z0-9.\[\]-]+:\d{1,5}$`)
	reSafePkg  = regexp.MustCompile(`^(\d+:)?[a-zA-Z0-9._-]+$`)
	reSafeTag  = regexp.MustCompile(`^[a-zA-Z0-9._!@+-]+$`)
	reSafeURL  = regexp.MustCompile(`^(https|tls|quic)://[^\s"'<>]+$`)
)

func envOr(k, def string) string {
	if v := strings.TrimSpace(os.Getenv(k)); v != "" {
		return v
	}
	return def
}

func shellQuote(s string) string {
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}

type cmdResult struct {
	OK       bool
	ExitCode int
	Stdout   string
	Stderr   string
}

func runRoot(shellCmd string, timeout time.Duration) cmdResult {
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()

	// If already running as root (uid 0), execute sh directly without su overhead.
	var cmd *exec.Cmd
	if os.Geteuid() == 0 {
		cmd = exec.CommandContext(ctx, "sh", "-c", shellCmd)
	} else {
		cmd = exec.CommandContext(ctx, "su", "-c", shellCmd)
	}

	var outBuf, errBuf bytes.Buffer
	cmd.Stdout = &outBuf
	cmd.Stderr = &errBuf
	err := cmd.Run()

	code := 0
	if err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			code = ee.ExitCode()
		} else {
			code = 1
		}
	}
	return cmdResult{
		OK:       err == nil,
		ExitCode: code,
		Stdout:   strings.ReplaceAll(outBuf.String(), "\r", ""),
		Stderr:   strings.ReplaceAll(errBuf.String(), "\r", ""),
	}
}

func runAction(args []string, timeout time.Duration) cmdResult {
	parts := make([]string, 0, len(args)+2)
	parts = append(parts, "sh", shellQuote(actionSh))
	for _, a := range args {
		parts = append(parts, shellQuote(a))
	}
	return runRoot(strings.Join(parts, " "), timeout)
}

func redactText(s string) string {
	if s == "" {
		return ""
	}
	out := reProxyURI.ReplaceAllStringFunc(s, func(m string) string {
		u, err := url.Parse(m)
		if err != nil {
			parts := strings.SplitN(m, "://", 2)
			return parts[0] + "://<redacted>"
		}
		host := u.Hostname()
		if host == "" {
			host = "<redacted>"
		}
		port := ""
		if u.Port() != "" {
			port = ":" + u.Port()
		}
		return u.Scheme + "://" + host + port + "/<redacted>"
	})
	out = reQueryTok.ReplaceAllString(out, "${1}<redacted>")
	out = reKVSecret.ReplaceAllString(out, "${1}<redacted>")
	return out
}

func maskMAC(mac string, redact bool) string {
	if mac == "" || !redact {
		return mac
	}
	parts := strings.Split(mac, ":")
	if len(parts) != 6 {
		return "<redacted>"
	}
	return parts[0] + ":" + parts[1] + ":" + parts[2] + ":xx:xx:xx"
}

func isSafePresetName(name string) bool {
	if name == "" || len(name) > 160 {
		return false
	}
	if strings.ContainsAny(name, `/\`+"\x00") || strings.Contains(name, "..") {
		return false
	}
	return strings.HasSuffix(strings.ToLower(name), ".txt")
}

// isSafeGroupName permits Unicode letters (including Cyrillic), digits, spaces,
// hyphens, underscores, and common emojis/symbols while blocking shell/control chars.
func isSafeGroupName(name string) bool {
	name = strings.TrimSpace(name)
	if name == "" || len(name) > 80 {
		return false
	}
	for _, r := range name {
		if r < 0x20 || strings.ContainsRune("|'\"`$;<>\\\n\r\t", r) {
			return false
		}
		if unicode.IsControl(r) {
			return false
		}
	}
	return true
}

func isSafeHostOrCIDR(s string) bool {
	return s != "" && len(s) <= 253 && reSafeHost.MatchString(s) && !strings.Contains(s, "..")
}

func isSafePkg(s string) bool {
	return s != "" && len(s) <= 160 && reSafePkg.MatchString(s)
}

func isSafeTag(s string) bool {
	return s != "" && len(s) <= 100 && reSafeTag.MatchString(s)
}

func isSafeAddr(s string) bool {
	return s != "" && len(s) <= 128 && reSafeAddr.MatchString(s)
}

func isSafeDoH(s string) bool {
	return s == "" || (len(s) <= 256 && reSafeURL.MatchString(s))
}

func isSafeQuery(s string) bool {
	if len(s) > 128 {
		return false
	}
	for _, r := range s {
		if unicode.IsControl(r) || strings.ContainsRune("'\"`$;<>\\|", r) {
			return false
		}
	}
	return true
}

func clampInt(val int, fallback, minV, maxV int) int {
	if val == 0 {
		val = fallback
	}
	if val < minV {
		return minV
	}
	if val > maxV {
		return maxV
	}
	return val
}

func getMihomoSecret() string {
	if v := strings.TrimSpace(os.Getenv("NETBYPASS_MH_SECRET")); v != "" {
		return v
	}
	secretMu.Lock()
	defer secretMu.Unlock()
	if secretLoaded {
		return cachedSecret
	}
	res := runRoot(
		fmt.Sprintf(`sed -n 's/^secret:[[:space:]]*//p' %s 2>/dev/null | head -n 1`, shellQuote(filepath.Join(runDir, "config.yaml"))),
		4*time.Second,
	)
	cachedSecret = strings.Trim(strings.TrimSpace(res.Stdout), `"'`)
	secretLoaded = true
	return cachedSecret
}

type mhResp struct {
	OK     bool
	Status int
	Data   any
	Error  string
}

func mhRequest(method, path string, body any, timeout time.Duration) mhResp {
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()

	var reader io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			return mhResp{OK: false, Error: err.Error()}
		}
		reader = bytes.NewReader(b)
	}
	req, err := http.NewRequestWithContext(ctx, method, mhAPI+path, reader)
	if err != nil {
		return mhResp{OK: false, Error: err.Error()}
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if sec := getMihomoSecret(); sec != "" {
		req.Header.Set("Authorization", "Bearer "+sec)
	}

	resp, err := httpClient.Do(req)
	if err != nil {
		return mhResp{OK: false, Error: err.Error()}
	}
	defer resp.Body.Close()

	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 4*1024*1024))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return mhResp{OK: false, Status: resp.StatusCode, Error: fmt.Sprintf("HTTP %d: %s", resp.StatusCode, redactText(string(raw)))}
	}
	if len(bytes.TrimSpace(raw)) == 0 {
		return mhResp{OK: true, Status: resp.StatusCode}
	}
	var parsed any
	if err := json.Unmarshal(raw, &parsed); err != nil {
		return mhResp{OK: true, Status: resp.StatusCode, Data: string(raw)}
	}
	return mhResp{OK: true, Status: resp.StatusCode, Data: parsed}
}

func mhHealthy() bool {
	r := mhRequest(http.MethodGet, "/version", nil, 3*time.Second)
	return r.OK
}

// ---------- Audit log & Non-secret snapshots ----------

func appendAudit(tool string, args any, dryRun bool, ok bool, note string) {
	rec := map[string]any{
		"ts":     time.Now().UTC().Format(time.RFC3339),
		"tool":   tool,
		"dryRun": dryRun,
		"ok":     ok,
		"note":   redactText(note),
	}
	if args != nil {
		b, err := json.Marshal(args)
		if err == nil {
			rec["args"] = redactText(string(b))
		}
	}
	line, err := json.Marshal(rec)
	if err != nil {
		return
	}
	b64 := base64.StdEncoding.EncodeToString(append(line, '\n'))
	cmd := fmt.Sprintf(
		`umask 077; mkdir -p %s; printf '%%s' %s | base64 -d >> %s; chmod 600 %s 2>/dev/null || true`,
		shellQuote(runDir), shellQuote(b64), shellQuote(auditLog), shellQuote(auditLog),
	)
	_ = runRoot(cmd, 5*time.Second)
}

func computeConfigHash() string {
	cmd := fmt.Sprintf(`
for f in custom_groups.conf custom_rules.conf app_rules.conf domain_rules.conf ui_prefs.json; do
  [ -f %s/"$f" ] && { echo "F:$f"; cat %s/"$f"; } || true
done | sha256sum 2>/dev/null | awk '{print $1}'
`, shellQuote(runDir), shellQuote(runDir))
	res := runRoot(cmd, 5*time.Second)
	return strings.TrimSpace(res.Stdout)
}

type txRecord struct {
	TxID         string `json:"txId"`
	Tool         string `json:"tool"`
	State        string `json:"state"`
	SnapID       string `json:"snapId"`
	PreHash      string `json:"preHash"`
	Attempts     int    `json:"attempts"`
	CreatedAt    int64  `json:"createdAt"`
	DeadlineUnix int64  `json:"deadlineUnix"`
	UpdatedAt    int64  `json:"updatedAt"`
	LastError    string `json:"lastError,omitempty"`
}

func writeTxJournal(rec txRecord) {
	rec.UpdatedAt = time.Now().UTC().Unix()
	b, err := json.Marshal(rec)
	if err != nil {
		return
	}
	b64 := base64.StdEncoding.EncodeToString(b)
	cmd := fmt.Sprintf(
		`umask 077; _t=%s.tmp.$$; printf '%%s' %s | base64 -d > "$_t" && chmod 600 "$_t" && mv "$_t" %s`,
		shellQuote(txFile), shellQuote(b64), shellQuote(txFile),
	)
	_ = runRoot(cmd, 5*time.Second)
}

func readTxJournal() *txRecord {
	res := runRoot(fmt.Sprintf(`cat %s 2>/dev/null`, shellQuote(txFile)), 4*time.Second)
	s := strings.TrimSpace(res.Stdout)
	if !strings.HasPrefix(s, "{") {
		return nil
	}
	var rec txRecord
	if json.Unmarshal([]byte(s), &rec) != nil {
		return nil
	}
	return &rec
}

// verifyHealthL1L2 checks Control Plane (Mihomo /version + /connections)
// and Data Plane (nfqws2 process when Z2_ENABLED=1).
func verifyHealthL1L2() (bool, string) {
	v := mhRequest(http.MethodGet, "/version", nil, 3*time.Second)
	if !v.OK {
		return false, "mihomo /version unreachable: " + v.Error
	}
	c := mhRequest(http.MethodGet, "/connections", nil, 3*time.Second)
	if !c.OK {
		return false, "mihomo /connections unreachable: " + c.Error
	}
	// Check if Z2 is expected to be running
	z2Res := runRoot(fmt.Sprintf(`
_z2e=$(sed -n 's/^Z2_ENABLED=//p' %s 2>/dev/null | head -n 1)
if [ "${_z2e:-1}" = "1" ]; then
  pidof nfqws2 >/dev/null 2>&1 && echo "OK" || echo "Z2_DOWN"
else
  echo "OK"
fi
`, shellQuote(filepath.Join(modDir, "config", "zapret2.conf"))), 4*time.Second)
	if strings.Contains(z2Res.Stdout, "Z2_DOWN") {
		return false, "nfqws2 expected running but PID missing"
	}
	return true, "ok"
}

func createSnapshot(reason string) (string, error) {
	var rnd [2]byte
	_, _ = rand.Read(rnd[:])
	id := time.Now().UTC().Format("20060102-150405") + "-" + hex.EncodeToString(rnd[:])
	tmpDest := filepath.Join(snapDir, ".tmp-"+id)
	dest := filepath.Join(snapDir, id)
	metaObj := map[string]string{
		"id":     id,
		"ts":     time.Now().UTC().Format(time.RFC3339),
		"reason": reason,
	}
	metaBytes, _ := json.Marshal(metaObj)
	metaB64 := base64.StdEncoding.EncodeToString(metaBytes)

	// Copies ONLY non-secret files atomically into .tmp-<id>, writes manifest.sha256, then renames to <id>.
	confPath := filepath.Join(modDir, "config", "zapret2.conf")
	cmd := fmt.Sprintf(`
umask 077
mkdir -p %s
chmod 700 %s
rm -rf %s
mkdir -p %s
for f in custom_groups.conf custom_rules.conf app_rules.conf domain_rules.conf ui_prefs.json; do
  [ -f %s/"$f" ] && cp %s/"$f" %s/"$f" || true
done
if [ -f %s ]; then
  grep -E '^(WIFI_PRESET|MOBILE_PRESET|ACTIVE_PRESET|Z2_ENABLED|Z2_VOICE_UDP|Z2_QUIC_BLOCK|WATCHDOG|AUTO_NET|BOOT_MODE|PROXY_DOH|DIRECT_DOH|APP_FILTER_MODE|APP_FILTER_LIST)=' %s > %s/zapret2_safe.conf 2>/dev/null || true
fi
printf '%%s' %s | base64 -d > %s/meta.json
(cd %s && sha256sum *.conf *.json 2>/dev/null > manifest.sha256)
mv %s %s
# Keep latest 10 completed snapshots (skip dot dirs)
ls -1 %s 2>/dev/null | grep -v '^\.' | sort | head -n -10 | while read old; do
  [ -n "$old" ] && rm -rf %s/"$old"
done
echo "SNAP_OK"
`,
		shellQuote(snapDir), shellQuote(snapDir),
		shellQuote(tmpDest), shellQuote(tmpDest),
		shellQuote(runDir), shellQuote(runDir), shellQuote(tmpDest),
		shellQuote(confPath), shellQuote(confPath), shellQuote(tmpDest),
		shellQuote(metaB64), shellQuote(tmpDest),
		shellQuote(tmpDest),
		shellQuote(tmpDest), shellQuote(dest),
		shellQuote(snapDir), shellQuote(snapDir),
	)
	res := runRoot(cmd, 8*time.Second)
	if !res.OK || !strings.Contains(res.Stdout, "SNAP_OK") {
		return "", fmt.Errorf("snapshot failed: %s", redactText(res.Stderr+res.Stdout))
	}
	return id, nil
}

func listSnapshots() []map[string]any {
	cmd := fmt.Sprintf(`
for d in $(ls -1r %s 2>/dev/null | head -n 10); do
  if [ -f %s/"$d"/meta.json ]; then
    cat %s/"$d"/meta.json
    echo ""
  fi
done
`, shellQuote(snapDir), shellQuote(snapDir), shellQuote(snapDir))
	res := runRoot(cmd, 5*time.Second)
	out := []map[string]any{}
	for _, line := range strings.Split(res.Stdout, "\n") {
		line = strings.TrimSpace(line)
		if !strings.HasPrefix(line, "{") {
			continue
		}
		var m map[string]any
		if json.Unmarshal([]byte(line), &m) == nil {
			out = append(out, m)
		}
	}
	return out
}

func restoreSnapshot(id string) error {
	if id == "" || strings.ContainsAny(id, `/\`+"\x00") || strings.Contains(id, "..") {
		return fmt.Errorf("invalid snapshot id")
	}
	src := filepath.Join(snapDir, id)
	// Step 1: Verify manifest.sha256 integrity BEFORE touching any live file!
	verifyCmd := fmt.Sprintf(`
[ -d %s ] || { echo "MISSING"; exit 1; }
if [ -s %s/manifest.sha256 ]; then
  (cd %s && sha256sum -c manifest.sha256 >/dev/null 2>&1) || { echo "CORRUPT"; exit 2; }
fi
echo "VERIFIED"
`, shellQuote(src), shellQuote(src), shellQuote(src))
	vRes := runRoot(verifyCmd, 6*time.Second)
	if strings.Contains(vRes.Stdout, "CORRUPT") {
		return fmt.Errorf("snapshot integrity check failed (manifest.sha256 mismatch)")
	}
	if !vRes.OK || !strings.Contains(vRes.Stdout, "VERIFIED") {
		return fmt.Errorf("snapshot missing or unreadable: %s", redactText(vRes.Stderr+vRes.Stdout))
	}

	// Step 2: Atomic idempotent file-by-file restore (cp -> chmod 600 -> mv).
	cmd := fmt.Sprintf(`
for f in custom_groups.conf custom_rules.conf app_rules.conf domain_rules.conf ui_prefs.json; do
  if [ -f %s/"$f" ]; then
    cp %s/"$f" %s/"$f".tmp.$$ && chmod 600 %s/"$f".tmp.$$ && mv %s/"$f".tmp.$$ %s/"$f"
  fi
done
echo "RESTORED"
`, shellQuote(src), shellQuote(src), shellQuote(runDir), shellQuote(runDir), shellQuote(runDir), shellQuote(runDir))
	res := runRoot(cmd, 8*time.Second)
	if !res.OK || !strings.Contains(res.Stdout, "RESTORED") {
		return fmt.Errorf("restore failed: %s", redactText(res.Stderr+res.Stdout))
	}
	// Restore safe non-secret zapret2.conf keys via action.sh
	safeConf := runRoot(fmt.Sprintf(`cat %s/zapret2_safe.conf 2>/dev/null`, shellQuote(src)), 5*time.Second)
	kv := parseKV(safeConf.Stdout)
	if kv["WIFI_PRESET"] != "" && kv["MOBILE_PRESET"] != "" {
		_ = runAction([]string{"netpreset-both", kv["WIFI_PRESET"], kv["MOBILE_PRESET"]}, 12*time.Second)
	}
	if kv["PROXY_DOH"] != "" || kv["DIRECT_DOH"] != "" {
		_ = runAction([]string{"dns-set", kv["PROXY_DOH"], kv["DIRECT_DOH"]}, 12*time.Second)
	}
	// Trigger safe hot-reload via mihomo.sh
	_ = runRoot(fmt.Sprintf(`MODDIR=%s; . %s/scripts/common.sh; . %s/scripts/mihomo.sh; render_mh_cfg && mh_hot_reload --skip-render`,
		shellQuote(modDir), shellQuote(modDir), shellQuote(modDir)), 20*time.Second)
	return nil
}

// ---------- Parsing helpers ----------

func parseKV(text string) map[string]string {
	out := make(map[string]string)
	for _, line := range strings.Split(text, "\n") {
		idx := strings.IndexByte(line, '=')
		if idx <= 0 {
			continue
		}
		out[strings.TrimSpace(line[:idx])] = strings.TrimSpace(line[idx+1:])
	}
	return out
}

type uiStateParsed struct {
	KV            map[string]string
	Presets       []string
	CustomPresets []string
	TestLog       string
}

func parseUIState(stdout string) uiStateParsed {
	head, rest1, _ := strings.Cut(stdout, "\n===PRESETS===\n")
	presetsPart, rest2, _ := strings.Cut(rest1, "\n===CUSTOM_PRESETS===\n")
	customPart, testPart, _ := strings.Cut(rest2, "\n===TESTLOG===\n")
	splitClean := func(s string) []string {
		out := []string{}
		for _, l := range strings.Split(s, "\n") {
			l = strings.TrimSpace(l)
			if l != "" {
				out = append(out, l)
			}
		}
		return out
	}
	return uiStateParsed{
		KV:            parseKV(head),
		Presets:       splitClean(presetsPart),
		CustomPresets: splitClean(customPart),
		TestLog:       redactText(strings.TrimSpace(testPart)),
	}
}

func parsePipeLines(text string, cols []string) []map[string]string {
	out := []map[string]string{}
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "[") || strings.HasPrefix(line, "#") {
			continue
		}
		parts := strings.Split(line, "|")
		row := make(map[string]string, len(cols))
		for i, c := range cols {
			if i < len(parts) {
				row[c] = strings.TrimSpace(parts[i])
			} else {
				row[c] = ""
			}
		}
		out = append(out, row)
	}
	return out
}

func strArg(args map[string]any, key string) string {
	v, ok := args[key]
	if !ok || v == nil {
		return ""
	}
	if s, ok := v.(string); ok {
		return s
	}
	return fmt.Sprintf("%v", v)
}

func boolArg(args map[string]any, key string, def bool) bool {
	v, ok := args[key]
	if !ok || v == nil {
		return def
	}
	if b, ok := v.(bool); ok {
		return b
	}
	return def
}

func intArg(args map[string]any, key string, def int) int {
	v, ok := args[key]
	if !ok || v == nil {
		return def
	}
	switch n := v.(type) {
	case float64:
		return int(n)
	case int:
		return n
	case string:
		if p, err := strconv.Atoi(n); err == nil {
			return p
		}
	}
	return def
}

func strSliceArg(args map[string]any, key string) []string {
	v, ok := args[key]
	if !ok || v == nil {
		return nil
	}
	switch arr := v.(type) {
	case []string:
		return arr
	case []any:
		out := make([]string, 0, len(arr))
		for _, item := range arr {
			if s, ok := item.(string); ok && strings.TrimSpace(s) != "" {
				out = append(out, strings.TrimSpace(s))
			}
		}
		return out
	case string:
		if strings.TrimSpace(arr) == "" {
			return nil
		}
		parts := strings.Split(arr, ",")
		out := make([]string, 0, len(parts))
		for _, p := range parts {
			if s := strings.TrimSpace(p); s != "" {
				out = append(out, s)
			}
		}
		return out
	}
	return nil
}

func sortedKeys(m map[string]int) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}

func asMap(v any) map[string]any {
	if m, ok := v.(map[string]any); ok {
		return m
	}
	return nil
}

func asSlice(v any) []any {
	if s, ok := v.([]any); ok {
		return s
	}
	return nil
}

func asFloat(v any) float64 {
	if f, ok := v.(float64); ok {
		return f
	}
	return 0
}
