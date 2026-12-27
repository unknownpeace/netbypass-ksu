# AGENTS.md — Native Dashboard (`webroot/dashboard/`)

Buildless feature-folder replacement for Zashboard (loaded as classic ordered scripts from `webroot/index.html`).

## Module Map
- `dashboard.css` — isolated styles for groups, latency badges, client cards, analyzer list, schematic flow, and glassmorphism subtab cards.
- `icons.js` — `window.DashIcons`: local domain/rule → service classifier with crisp inline SVG marks (AI brands, global & RU services, banks, AdBlock; zero external CDN).
- `device-detect.js` — `window.DashDevice`: lightweight offline platform classifier (traffic fingerprint + curated OUI + randomized MAC) with inline SVGs (`phone`, `pc`, `console`, `tv`, `sbc`).
- `groups.js` — `window.DashGroups`: selector/URLTest/Fallback groups, search, dead-node warning, one-tap switching (`PUT /proxies/{group}`), latency tests (`testProviderProxyDelay` for provider nodes, `testProxyDelay` otherwise), jump to `Панель → Правила`.
- `clients.js` — `window.DashClients`: phone (`198.18.0.1`) + tethered clients (`ap0`/`rndis0`), live counts, top service chips, expandable host list, `Анализ`, `Сбросить сессии`.
- `analyzer.js` — `window.DashAnalyzer`: OFF/ON toggle (0% load when OFF), `WS /connections?interval=1000` with HTTP fallback, live `WS /logs?level=info` AdBlock tracker (`Блок`), 3-color traffic split bar (`РФ / Зарубеж / Блок`), filters, `Список / Схема / Блок`, `Закрыть`, `+ В правило`.
- `rules-fx.js`, `nodes-fx.js`, `dpi-fx.js`, `bridge-fx.js`, `system-fx.js`, `apps-fx.js` — UI enhancement modules for `Правила` (priority pipeline + live `GET /rules`), `Узлы` (provider KPIs), `DPI` (glassmorphism + packet-flow SVG), `Мост` (4-layer `ISP_RAW` whitelist detector card), `Система` (3 subtabs), and `Приложения` (SVG mode flow + RU banks preset).
- `index.js` — `window.NetBypassDashboard`: subtab switcher, `visibilitychange`/`pagehide` lifecycle pause, and navigation bridges (`openAnalyzer(ip)`, `openGroups()`, `openClients()`).

## Safety Rules
- Never auto-switch active proxy groups (especially `Свобода нейросетям`, `YouTube`, or `Мультимедиа`) during background polling or tests.
- When Analyzer toggle is OFF or the page is hidden, keep WebSockets closed and stop all connection polling.
