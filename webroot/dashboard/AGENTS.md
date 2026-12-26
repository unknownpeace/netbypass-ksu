# AGENTS.md — Native Dashboard (`webroot/dashboard/`)

Buildless feature-folder replacement for Zashboard (loaded as classic ordered scripts from `webroot/index.html`).

## Module Map
- `dashboard.css` — isolated styles for groups, latency badges, client cards, analyzer list, and schematic flow view.
- `icons.js` — `window.DashIcons`: local domain/rule → service classifier with crisp inline SVG marks (zero external CDN).
- `device-detect.js` — `window.DashDevice`: lightweight offline platform classifier (traffic fingerprint + OUI + randomized MAC) with inline SVGs (`phone`, `pc`, `console`, `tv`, `sbc`).
- `groups.js` — `window.DashGroups`: selector/URLTest/Fallback groups, one-tap switching (`PUT /proxies/{group}`), latency tests (`testProviderProxyDelay` for provider nodes, `testProxyDelay` otherwise), jump to `Сеть → Правила`.
- `clients.js` — `window.DashClients`: phone (`198.18.0.1`) + tethered clients (`ap0`/`rndis0`), live counts, top services, `Анализ`, `Сбросить сессии`.
- `analyzer.js` — `window.DashAnalyzer`: OFF/ON toggle (0% load when OFF), `WS /connections?interval=1000` with HTTP fallback, client/group/protocol/search filters, `Список / Схема`, `Закрыть`, `+ В правило`.
- `index.js` — `window.NetBypassDashboard`: subtab switcher and navigation bridges (`openAnalyzer(ip)`, `openGroups()`, `openClients()`).

## Safety Rules
- Never auto-switch active proxy groups (especially `Свобода нейросетям`, `YouTube`, or `Мультимедиа`) during background polling or tests.
- When Analyzer toggle is OFF, keep `WebSocket` closed and stop all connection polling.
