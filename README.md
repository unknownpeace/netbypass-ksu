# NetBypass KSU

**English** | [Русский](README.ru.md)

[![Release](https://img.shields.io/github/v/release/unknownpeace/netbypass-ksu?style=flat-square&label=release)](https://github.com/unknownpeace/netbypass-ksu/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/unknownpeace/netbypass-ksu/latest/netbypass_ksu.zip?style=flat-square&label=downloads&color=blue)](https://github.com/unknownpeace/netbypass-ksu/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/unknownpeace/netbypass-ksu/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/unknownpeace/netbypass-ksu/actions/workflows/ci.yml)
[![Last Commit](https://img.shields.io/github/last-commit/unknownpeace/netbypass-ksu?style=flat-square&label=updated)](https://github.com/unknownpeace/netbypass-ksu/commits/main)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20KernelSU-3ddc84?style=flat-square)](https://github.com/tiann/KernelSU)
[![License](https://img.shields.io/github/license/unknownpeace/netbypass-ksu?style=flat-square&label=license)](LICENSE)

[Features](#key-features) · [Requirements](#requirements) · [Installation](#installation) · [SOCKS5 Bridge](#local-socks5-bridge) · [Structure](#repository-structure) · [CI & Releases](#ci--releases)

A modular policy-based network routing, encrypted DNS, and packet-processing manager for rooted Android devices running **KernelSU** or **APatch**.

It wraps upstream open-source networking components — [`Mihomo`](https://github.com/MetaCubeX/mihomo) (TUN router), [`nfqws2`](https://github.com/bol-van/zapret2) (`NFQUEUE` packet processor), and [`Zashboard`](https://github.com/Zephyruso/zashboard) (web dashboard) — behind a single lightweight WebUI with hot-reload configuration and zero background app overhead.

> **Disclaimer:** This project is intended strictly for technical networking, research, diagnostics, and personal traffic management on devices you own. It ships with no credentials, subscriptions, or preconfigured regional target lists. You are solely responsible for complying with local laws and network policies.

---

## Key Features

### Routing & DNS
- **Hybrid Split-Tunneling (`Mihomo TUN` + `nfqws2`)** — Routes selected traffic by domain, IP/CIDR, geo-database (`.mrs`), or package name via `Mihomo` while optionally applying `nfqws2` (`NFQUEUE 200`) to `DIRECT` connections. Operates at the kernel level with no system VPN icon in the status bar.
- **Custom Proxy & Direct DoH/DNS** — Separate encrypted DNS (`DoH` / `DoT`) settings for proxied and direct traffic (`127.0.0.1:10553`), built-in 2026 presets, strict input validation, and automatic rollback if validation fails.
- **Minimal Default Rule Set** — Ships with only essential defaults (`geoip-private`, `geosite-private`, `hagezi-pro` ad-blocking provider, and `MATCH` fallback). No built-in regional bypass lists; all custom routing rules are user-defined.
- **Local SOCKS5 Upstream Bridge (`dialer-proxy`)** — Routes outbound traffic through an external local SOCKS5 listener (e.g., `127.0.0.1:1080`) with a live connectivity check, automatic `exclude-package` handling to prevent routing loops, and clear warnings for UDP-based transports (`hysteria2`, `tuic`, `wireguard`).
- **Tethering & Hotspot Support** — Automatically tracks active Wi-Fi hotspot (`ap0`) and USB tethering (`rndis0`) interfaces by IPv4 address, applies `ip rule` / `iptables` forwarding and DNS redirection, preserves real client `sourceIP`s for `Zashboard → Connections` (no `MASQUERADE -o MetaTun`), displays live connected clients with a quick **Zashboard** button (copies client IP and opens dashboard), and tears rules down cleanly when sharing stops.
- **IPv6 & DNS Leak Protection** — `MH_BLOCK6`, `MH_LOCAL_DNS`, `MH_DNS_GUARD`, and strict `0700`/`0600` config permissions.

### WebUI (Tactical Aurora OLED)
- **Overview** — Central status orb showing live `Mihomo`, `nfqws2`, `TUN`, and RSS memory metrics; toggles for `Watchdog`, `Auto-Net`, and boot autostart; quick refresh button.
- **Network**
  - **Nodes** — Subscription URL with selectable `User-Agent` (`Mihomo`, `v2rayNG`, `Happ`, `ClashMeta`, `FlClash`), custom node URIs, and Xray JSON import.
  - **Rules** — Unified rule editor with custom policy groups (`select` / `url-test` / `fallback` + regex node filter), in-place **edit group** modal, and a **single Save button** spanning three tabs:
    - **`.mrs` Tags** — Searchable MetaCubeX catalog with multi-select.
    - **Apps** — Multi-select per-app routing (`find-process-mode: off ↔ strict` toggled automatically).
    - **Domains / IP** — Batch editor for `DOMAIN-SUFFIX` and `IP-CIDR` entries.
  - **Packet Profiles** — Separate `Wi-Fi` and `Mobile` `nfqws2` profiles, voice UDP port ranges, optional QUIC rejection, custom strategy editor, dedicated **Favorites (`★`)** list with 1-tap **Apply** / **custom display aliases (`✎`)** / unstar, and an **isolated strategy benchmark (`BYPASS` mode)**.
  - **Bridge** — Local SOCKS5 endpoint, credentials, donor app selector, and **Test** button.
  - **Apps** — `MetaTun` inclusion/exclusion filter (`All` / `Exclude` / `Only`), including Work Profile (`User 10`).
- **System** — Process telemetry, live tethering clients card, full diagnostics dump, log viewer (with separate `mihomo_check.log`, update/test logs, and log clearing), component updater, and **Backup v2** export/import.

### Reliability & Performance
- **Hot-Reload Configuration** — Applies group, rule, app, DNS, subscription, and filter changes through the Mihomo REST API (`PUT /configs?force=true` with `--skip-render`) in ~1.5–2.5 s end-to-end without restarting `mihomo` or `nfqws2`.
- **Isolated Strategy Benchmark (`scripts/test_strategies.sh`)** — Runs a temporary `nfqws2` instance on `NFQUEUE 201` with test traffic marked under `uid 9998:3003` (`ip rule pref 8989`, skipping `ZAPRET2_POST` queue `200`) so benchmarking never disrupts the active tunnel or main `nfqws2`. Reports per-target status and latency (`OK/FAIL(code:ms)`), live segmented progress bar, persistent expanded domain cards, and explicit per-card **Apply** buttons (no silent auto-apply).
- **Raw-ISP Whitelist Probe (`MODE=ISP_RAW`)** — Diagnostics test the raw cellular/Wi-Fi line via isolated `uid 9996:3003` (`ip rule pref 8988`, bypassing both `MetaTun` and `nfqws2`) to distinguish full access, 16 KB DPI drops, and whitelist mode independently of the tunnel.
- **Event-Driven Network Switching (`scripts/watchdog.sh`)** — Uses `ip monitor` to automatically switch Wi-Fi / Mobile profiles and keep `ip rule` (`pref 5000`) synchronized across connectivity changes.
- **Low Memory Footprint** — Configured Go runtime limits (`GOGC`, `GOMEMLIMIT`), `xt_connbytes` scoping for `NFQUEUE`, `escape_cgroup` isolation, and `proxy` routing on HTTP `rule-providers`.
- **Complete Backup v2** — Exports and restores `/sdcard/Download/netbypass_backup.json` including subscription settings, custom nodes, groups, `.mrs` rules, app rules, domain/IP rules, **proxy & direct DoH/DNS**, **favorite profiles**, **profile aliases**, custom strategies, bridge config, and app filter.
- **Two-Tier Updates** — In-place component/preset updates from the WebUI (`update.sh`, downloading presets before stopping services) and OTA module releases via KernelSU Manager (`updateJson`).

---

## Requirements

- Rooted Android device running **KernelSU** (or **APatch** / compatible manager).
- Kernel support for `xt_NFQUEUE` (required for `nfqws2` packet profiles).
- Android system **Private DNS** set to **Off** so DNS traffic resolves through `127.0.0.1:10553`.

---

## Installation

1. Download `netbypass_ksu.zip` (and optionally `netbypass_ksu.zip.sha256` to verify integrity) from the [latest release](https://github.com/unknownpeace/netbypass-ksu/releases/latest).
2. Flash the archive in **KernelSU Manager** (or **APatch**) under **Modules → Install**.
3. Reboot your device.
4. Disable Android **Private DNS** (**Settings → Network & internet → Private DNS → Off**).
5. Open the **NetBypass KSU** WebUI from KernelSU Manager and configure your nodes, rules, or packet profiles.

> **Tip:** Weekly rolling builds with the newest upstream cores and presets are published every Monday under the [`weekly`](https://github.com/unknownpeace/netbypass-ksu/releases/tag/weekly) prerelease tag.

---

## Local SOCKS5 Bridge

1. Start an external local proxy app in SOCKS5 listener mode (without its own VPN interface, e.g., `127.0.0.1:1080`).
2. Open **Network → Bridge** in the WebUI, enter the address (and optional username/password), and select the donor package name.
3. Tap **Test** to verify the listener responds, then **Apply**.

---

## Repository Structure

- `action.sh` — Central CLI controller invoked by the WebUI, `service.sh`, and `watchdog.sh`.
- `scripts/` — Core modules (`mihomo.sh`, `firewall.sh`, `watchdog.sh`, `test_strategies.sh`, `common.sh`, etc.).
- `config/` — `config.template.yaml`, `zapret2.conf`, and `test_domains.conf`.
- `webroot/` — Self-contained WebUI (`index.html`, `app.js`, `styles.css`).
- `update.sh` — Component and preset updater.
- [AGENTS.md](AGENTS.md) — Architecture notes, invariants, and Android 16 details for contributors and coding agents.

---

## CI & Releases

- `.github/workflows/ci.yml` — Checks LF line endings (scripts, configs, `module.prop`), validates shell syntax (`sh -n`) and `module.prop`, runs non-blocking `shellcheck`, checks WebUI JS syntax (`node --check`), and validates `config/config.template.yaml` with `mihomo -t`.
- `.github/workflows/release.yml` — Builds on `v*` tags, Monday schedule (`03:00 UTC`, updating the `weekly` prerelease), or manual `workflow_dispatch`. Fetches the latest upstream `mihomo`, `zashboard`, `nfqws2`, `static-curl`, and presets with retries and binary checks; records bundled versions in `config/versions.env` and the job summary; and publishes `netbypass_ksu.zip`, `netbypass_ksu.zip.sha256`, plus `netbypass_scripts.tar.gz` and `update.json` for tagged releases.

---

## Credits & License

This project integrates the following open-source components:

- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) — MIT License
- [bol-van/zapret2](https://github.com/bol-van/zapret2) — MIT License (`docs/LICENSE.txt`)
- [Zephyruso/zashboard](https://github.com/Zephyruso/zashboard) — MIT License
- [stunnel/static-curl](https://github.com/stunnel/static-curl) — MIT License
- [zapret2-youtube-discord](https://git.zapret.moe/zapretdiscordyoutube/zapret2-youtube-discord) — community presets & lists

Released under the [MIT License](LICENSE).
