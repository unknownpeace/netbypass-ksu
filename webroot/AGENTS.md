# AGENTS.md — WebUI (`webroot/`)

Buildless vanilla HTML/CSS/JS running inside KernelSU / APatch WebView (no bundler, no `npm`).

## Module Map
- `index.html` — layout shell and script load order (`xray.js`, `mihomo-api.js`, `app.js`, `dpi.js`, `apps.js`, `rules.js`, `tether.js`).
- `styles.css` — Tactical Aurora OLED theme variables and component styles.
- `xray.js` — pure `window.convertXrayJsonToUris()` helper (zero DOM deps).
- `mihomo-api.js` — `window.MihomoAPI` wrapper for `http://127.0.0.1:9090` (REST + `WS /connections`).
- `app.js` — core runtime (`$`, `ksuExec`, `state`, `runToggleOptimistic`), refresh/polling, DNS settings, theme, backup v2.
- `dpi.js` — Zapret2 DPI presets, favorites, custom presets modal, and benchmark runner/UI.
- `apps.js` — installed apps loader, App Filter UI, and Bridge app picker.
- `rules.js` — unified Groups, `.mrs` tags, apps & domains/IP rules editor (`initRulesEditor`).
- `tether.js` — `tetherCard` polling (`action.sh tether-info` + `MH_API=1`/`MH_CONN=`).
- `dashboard/` — modular native replacement for Zashboard (see `dashboard/AGENTS.md`).

## Conventions & Safety Checks
- Keep JS files **flat inside `webroot/`** (or ensure `update.sh` preserves `0755` on subdirs) so OTA updates from older releases never lose directory `+x` permissions.
- Use classic ordered `<script src="...">` for full Android WebView compatibility; check every `.js` file with `node --check webroot/*.js`.
- Keep all `id="..."` referenced by `$("...")` in sync with `index.html`.
- Quick toggles must use `runToggleOptimistic()` (no global `setBusy(true)` or full `refresh()`).
- Subscription proxies (`main-sub`) return `404` on `/proxies/{name}/delay` — use `MihomoAPI.testProviderProxyDelay(provider, name)` for provider nodes.
