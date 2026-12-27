<div align="center">

# NetBypass KSU

**Modular policy-based routing, encrypted DNS, `nfqws2` packet processing & native OLED dashboard for KernelSU / APatch**

**English** · [Русский](README.ru.md)

<br>

[![Release](https://img.shields.io/github/v/release/unknownpeace/netbypass-ksu?style=for-the-badge&color=7c3aed&label=Release)](https://github.com/unknownpeace/netbypass-ksu/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/unknownpeace/netbypass-ksu/latest/netbypass_ksu.zip?style=for-the-badge&color=0ea5e9&label=Downloads)](https://github.com/unknownpeace/netbypass-ksu/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/unknownpeace/netbypass-ksu/ci.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/unknownpeace/netbypass-ksu/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/Android-KernelSU%20%7C%20APatch-3ddc84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/tiann/KernelSU)
[![License](https://img.shields.io/github/license/unknownpeace/netbypass-ksu?style=for-the-badge&color=64748b)](LICENSE)

<br>

[Overview](#architecture) · [Features](#features) · [vs. Zashboard](#native-panel-vs-zashboard) · [Install](#installation) · [Bridge](#local-socks5-bridge) · [Roadmap](#roadmap)

</div>

---

**NetBypass KSU** wraps [`Mihomo`](https://github.com/MetaCubeX/mihomo) (`TUN` policy router), [`nfqws2`](https://github.com/bol-van/zapret2) (`NFQUEUE` packet processor), and a **zero-dependency native dashboard (`443 KB`)** into a single self-contained KernelSU / APatch module — with hot-reload configuration, live AdBlock tracking, 4-layer ISP whitelist detection, and **0% background WebUI overhead**.

> [!IMPORTANT]
> This project is intended strictly for networking research, diagnostics, and personal traffic management on devices you own. It ships with **no** credentials, subscriptions, or preconfigured regional target lists. You are solely responsible for complying with local laws and network policies.

---

## Architecture

```mermaid
flowchart LR
    A["Android Apps\n(198.18.0.1)"] --> TUN["Mihomo TUN\n(MetaTun)"]
    B["Hotspot / USB\n(ap0 · rndis0)"] --> TUN
    TUN --> F{"Rule Pipeline"}
    F -->|"Private / Direct"| D["DIRECT"]
    F -->|"hagezi-pro"| R["AdBlock\n(REJECT / PASS)"]
    F -->|"Domains · Apps · .mrs"| P["Proxy Groups\n(url-test / select)"]
    D --> Z["nfqws2\n(NFQUEUE 200)"]
    P --> S["Upstream / Local\nSOCKS5 Bridge"]
    PROBE["ISP_RAW Probe\n(uid 9996 · pref 8988)"] -.->|"bypasses TUN & nfqws2"| NET(("Raw ISP"))
    BENCH["Strategy Bench\n(uid 9998 · NFQUEUE 201)"] -.->|"isolated test"| NET
    Z --> NET
    S --> NET
```

---

## Native Panel vs. Zashboard

The native **Tactical Aurora OLED** dashboard lives directly in `webroot/dashboard/` — buildless vanilla HTML/CSS/JS with crisp inline SVG icons and zero external CDN requests.

| Metric | Legacy (with Zashboard) | Native Panel (`feat/native-dashboard`) | Delta |
| :--- | :---: | :---: | :---: |
| **WebUI size** | `9.14 MB` (`dist.zip`) | **`443 KB`** | **−95%** |
| **Release ZIP** | `38.10 MB` (`v2.59`) | **`28.77 MB`** | **−9.33 MB (−24.5%)** |
| **Release CI build** | `~29 s` | **`~15 s`** | **−48%** |
| **Background CPU / WS** | Always-on tab polling | **`0%`** (paused on hide) | Auto-pause |
| **AdBlock / DPI / Bridge UX** | External UI split | **Unified 3-tab Panel** | Built-in |

---

## Features

### Routing, DNS & Tethering
- **Hybrid Split-Tunneling (`Mihomo TUN` + `nfqws2`)** — Routes traffic by domain, IP/CIDR, `.mrs` geo-databases, or Android package name via `Mihomo`, while applying `nfqws2` (`NFQUEUE 200`) to `DIRECT` traffic. Kernel-level operation with no system VPN key icon.
- **Custom Proxy & Direct DoH/DoT** — Separate encrypted DNS settings for proxied and direct traffic (`127.0.0.1:10553`), strict validation, and automatic rollback on failure.
- **Minimal Clean Defaults** — Ships only with `geoip-private`, `geosite-private`, `hagezi-pro` ad-blocker, and `MATCH` fallback.
- **Local SOCKS5 Upstream Bridge (`dialer-proxy`)** — Chains outbound traffic through an external local SOCKS5 listener (e.g. `127.0.0.1:1080`) with connectivity check, automatic `exclude-package` loop prevention, and warnings for UDP transports (`hysteria2`, `tuic`, `wireguard`).
- **4-Layer ISP Whitelist Detector (`MODE=ISP_RAW`)** — Isolated probe (`uid 9996:3003`, `ip rule pref 8988`) checks raw cellular/Wi-Fi even while the tunnel is UP: RU reachability, L3 raw IP, 40 KB payload test, and RST/TLS analysis → `OK`, `TSPU_16KB`, `TSPU_RST`, `WHITELIST`, `OFFLINE`, or `PARTIAL`.
- **Smart Hotspot & USB Tethering** — Tracks `ap0` / `rndis0` by active IPv4 address, preserves real client `sourceIP`s (no `MASQUERADE -o MetaTun`), shows live connection counts, and cleans up rules automatically when sharing stops.
- **IPv6 & DNS Leak Protection** — `MH_BLOCK6`, `MH_LOCAL_DNS`, `MH_DNS_GUARD`, and strict `0700`/`0600` runtime permissions.

### Built-in Dashboard (`Обзор · Панель · Система`)
- **Обзор (Overview)** — Live status orb for `Mihomo`, `nfqws2`, `TUN`, and RSS memory; optimistic toggles for `Watchdog`, `Auto-Net`, and boot autostart; quick-link rows.
- **Панель (Panel)** — 8 modular subtabs:
  - **Группы** — Selector / `url-test` / `fallback` cards, live search, dead-node warning badge, one-tap switching, provider healthchecks.
  - **Анализатор** — Toggleable `WS /connections` + live `WS /logs` AdBlock tracker (`Блок` view), 3-color traffic split bar (`РФ / Зарубеж / Блок`), schematic & list views, `process` + matched `rule` display, inline brand SVGs (AI, global & RU services, banks), one-tap `+ В правило` and `Закрыть`.
  - **Клиенты** — Phone (`198.18.0.1`) + Hotspot/USB clients with offline SVG platform detection (phone, PC, console, TV, SBC), active service chips, expandable host breakdown, and session reset.
  - **Правила** — Visual priority pipeline, SVG quick-search chips, live `GET /rules` viewer, custom groups, `.mrs` catalog, app rules (`find-process-mode: off ↔ strict`), and batch domain/IP editor.
  - **Узлы** — Provider KPIs, protocol pills, subscription URL with selectable `User-Agent`, custom URIs, and Xray JSON importer.
  - **DPI** — Glassmorphism `nfqws2` manager with separate `Wi-Fi` / `Mobile` profiles, packet-flow SVG diagram, custom SVG status indicators (`Прошёл` / `ТСПУ` / `Разрыв` / `DNS`), favorites (`★`), aliases (`✎`), and **isolated `BYPASS` benchmark (`NFQUEUE 201`)**.
  - **Мост** — Local SOCKS5 configuration + live 4-layer **Whitelist Detector** card.
  - **Приложения** — `MetaTun` filter (`Все` / `В обход` / `Только эти`), Work Profile support, SVG mode flow, and one-tap **RU Banks bypass**.
- **Система (System)** — Split into `Статус` / `Настройки` / `Логи`: telemetry, diagnostics, log viewer, safe backup restore with confirmation modal (`Экспорт` / `Импорт` / `Из SD`), and self-contained component/script updater.

### Reliability & Self-Contained Updates
- **Hot-Reload (`PUT /configs?force=true`)** — Applies rules, groups, apps, DNS, and filters in ~1.5–2.5 s without restarting `mihomo` or `nfqws2`.
- **Live KernelSU Card Status** — Updates module description dynamically via `ksud module config set override.description`.
- **Event-Driven `watchdog.sh`** — Uses `ip monitor` for Wi-Fi ↔ Mobile preset switching, core recovery, and safe tether handling during benchmarks (`test.bypass`).
- **Hardened Standalone `update.sh`** — Verifies `scriptsSha256`, downloads presets *before* stopping services, and performs atomic `webroot/` swaps (`webroot.new` → `webroot.bak` → `webroot`). No external KernelSU `updateJson=` dependency.

### Optional AI / MCP Control Plane (`netbypass-mcp`)
- **Zero-Dependency Static Go Binary (`bin/netbypass-mcp`)** — Runs via `stdio` (0% background overhead, 0 open ports) or optional **off-by-default** loopback HTTP (`127.0.0.1:8791`, Bearer token `0600`) managed via `action.sh mcp-enabled {0|1}` / `mcp-status` / `mcp-token-rotate` / `mcp-port`.
- **`67` tools (`43` read-only) · `3` resources · `3` prompts** covering every tab: `nb_evidence_bundle` (0–100 Health Score), `nb_drift_check`, `nb_dualstack_divergence`, `nb_rule_shadow_linter`, `nb_mtu_path_probe`, `nb_speed_test`, `ISP_RAW`, live Analyzer & app profiler, rules/groups/apps/bridge/clients/nodes, non-secret backups, live `bol-van/zapret2` docs (`nb_dpi_docs`), and closed-loop `BYPASS`-isolated DPI tuning.
- **Safety Built In** — Standard MCP `ToolAnnotations`, `--read-only` Zero-Trust mode, loopback `Origin`/`Host` DNS-rebinding guard, strict secret redaction, `dryRun: true` defaults, `manifest.sha256` snapshots (ring buffer of 10), `mcp_tx.json` 2-phase commit journal with boot recovery, `mcp_audit.log` (`0600`), and **Dead-Man's Switch** auto-rollback. See [`mcp/README.md`](mcp/README.md) and [`mcp/SKILL.md`](mcp/SKILL.md).

---

## Requirements

- Rooted Android device with **KernelSU** (or **APatch** / compatible manager).
- Kernel support for `xt_NFQUEUE` (required for `nfqws2` packet profiles).
- Android **Private DNS** set to **Off** so DNS resolves through `127.0.0.1:10553`.

## Installation

1. Download `netbypass_ksu.zip` (and optional `netbypass_ksu.zip.sha256`) from [Releases](https://github.com/unknownpeace/netbypass-ksu/releases/latest).
2. Flash in **KernelSU Manager** (or **APatch**) → **Modules → Install**.
3. Reboot your device.
4. Disable Android **Private DNS** (**Settings → Network & internet → Private DNS → Off**).
5. Open **NetBypass KSU** WebUI from the manager and configure your nodes, rules, or DPI profiles.

> [!TIP]
> Rolling builds with the latest upstream cores and presets are published every Monday under the [`weekly`](https://github.com/unknownpeace/netbypass-ksu/releases/tag/weekly) prerelease tag.

<details>
<summary><b>Local SOCKS5 Bridge Setup</b></summary>

<br>

1. Start an external local proxy app in SOCKS5 listener mode (no VPN interface, e.g. `127.0.0.1:1080`).
2. Open **Панель → Мост** in the WebUI, enter host/port (and optional credentials), and select the donor package.
3. Tap **Проверить** to verify connectivity, then **Применить**.

</details>

<details>
<summary><b>Repository Structure</b></summary>

<br>

```text
netbypass-ksu/
├── action.sh                  # Central CLI/WebUI dispatcher
├── service.sh                 # Boot starter
├── update.sh                  # Self-contained OTA & preset updater (scriptsSha256 + atomic swap)
├── scripts/
│   ├── common.sh              # Shared helpers & ksud override.description
│   ├── diag.sh                # 4-layer ISP_RAW probe, diag, logs, tether-info
│   ├── mihomo.sh              # Config rendering, hot-reload, rule/group CRUD
│   ├── firewall.sh            # ZAPRET2_POST, DNS guard, IPv6 block, tether rules
│   ├── watchdog.sh            # Event-driven Wi-Fi/LTE switching & recovery
│   ├── test_strategies.sh     # Isolated BYPASS DPI benchmark (NFQUEUE 201)
│   └── zapret2.sh             # nfqws2 lifecycle & profiles
├── config/                    # config.template.yaml, zapret2.conf, test_domains.conf
├── webroot/                   # Buildless Tactical Aurora OLED WebUI
│   ├── index.html, styles.css, app.js, mihomo-api.js, xray.js, dpi.js, apps.js, rules.js, tether.js
│   └── dashboard/             # Native panel (icons, device-detect, groups, clients, analyzer, *-fx.js)
├── mcp/                       # Optional zero-dependency Go MCP server (v0.5.0) + SKILL.md
│   ├── main.go, safety.go, tools_read.go, tools_write.go, tools_v03.go, tools_v04.go, tools_v05.go
│   └── zapret2_docs.md, README.md, SKILL.md
├── .github/workflows/         # ci.yml & release.yml
└── AGENTS.md                  # Architecture & gotchas for contributors and AI agents
```

</details>

<details>
<summary><b>CI & Release Pipeline</b></summary>

<br>

- **`.github/workflows/ci.yml`** — Validates LF endings, `sh -n`, `module.prop`, non-blocking `shellcheck`, recursive `node --check` across `webroot/`, and `mihomo -t` on `config/config.template.yaml`.
- **`.github/workflows/release.yml`** — Triggered on `v*` tags, Monday schedule (`03:00 UTC`), or `workflow_dispatch`. Bundles latest `mihomo`, `nfqws2`, `static-curl`, static `netbypass-mcp` (`GOOS=android GOARCH=arm64`), and presets; records versions in `config/versions.env`; publishes `netbypass_ksu.zip`, `.sha256`, `netbypass_scripts.tar.gz`, and `update.json` (with `scriptsSha256`).

</details>

---

## Roadmap

Tracked in GitHub Issues:
- [#15](https://github.com/unknownpeace/netbypass-ksu/issues/15) — Port concept to **OpenWrt 25.12+** (`apk` + `nftables/fw4`).
- [#16](https://github.com/unknownpeace/netbypass-ksu/issues/16) — Built-in offline `action.sh selftest` + expanded CI unit tests.

---

## Credits & License

Built on top of:
- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) — MIT License
- [bol-van/zapret2](https://github.com/bol-van/zapret2) — MIT License
- [stunnel/static-curl](https://github.com/stunnel/static-curl) — MIT License
- [zapret2-youtube-discord](https://git.zapret.moe/zapretdiscordyoutube/zapret2-youtube-discord) — community presets & lists

Released under the [MIT License](LICENSE).
