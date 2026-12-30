# NetBypass KSU: Архитектура миграции с Mihomo на `sing-box-extended`

> **Ветка:** `feat/sing-box-extended` (база: `feat/native-dashboard` @ `c09e0e7`)  
> **Целевое ядро:** [`shtorm-7/sing-box-extended`](https://github.com/shtorm-7/sing-box-extended) — актуальный релиз **`v1.14.10-extended-2.7.6`** (18 декабря 2026 г.)  
> **Сборка Android ARM64:** `sing-box-1.14.10-extended-2.7.6-android-arm64-compressed.tar.gz` (21.2 МБ, UPX) / обычная `34.2 МБ`.

---

## 1. Почему именно `sing-box-extended` (и не ванильный `sing-box`)

Для РФ и противодействия ТСПУ/DPI в конце 2026 года форк **`shtorm-7/sing-box-extended`** закрывает почти все пробелы ванильного `sing-box` и при этом даёт уникальные протоколы и нативные подписки:

| Возможность | Mihomo | Ванильный `sing-box` | `sing-box-extended` |
|---|---|---|---|
| **Providers (подписки HTTP / File)** | ✅ YAML / Base64 / URI | ❌ Нет | ✅ **Нативно** (JSON, Clash YAML, SIP008, base64, raw links, `headers` / `x-hwid`, `include`/`exclude`, `override_dialer_options`) |
| **Clash API `/providers/proxies` + `subscriptionInfo`** | ✅ Да | ❌ Нет | ✅ **Реализовано** (`experimental/clashapi/provider.go`) |
| **Clash API `/group` & `/group/{name}/delay`** | ✅ Да | ❌ Нет | ✅ **Реализовано** (`experimental/clashapi/api_meta_group.go`) |
| **XHTTP (Xray modern transport + xmux + download split)** | ⚠️ Ограниченно | ❌ Нет | ✅ **Нативно** (`examples/xhttp`) |
| **VLESS Encryption (Xray)** | ❌ Нет | ❌ Нет | ✅ **Нативно** (`examples/vless_encryption`) |
| **AmneziaWG 3.1 (junk, i1-i5, header protection)** | ⚠️ Частично | ❌ Нет | ✅ **Нативно** (`examples/amnezia`) |
| **Call-туннели (VK, Dion, Telemost, WBStream, Blink)** | ❌ Нет | ❌ Нет | ✅ **Нативно** (критично для «белых списков» РФ) |
| **TrustTunnel / Mieru / Sudoku / MASQUE / WARP / MTProxy** | ❌/частично | ❌ Нет | ✅ **Нативно** |
| **Fallback / Failover / Bond (агрегация каналов)** | ⚠️ Базовый | ❌ Нет | ✅ **Нативно** |
| **Unified Delay** | ✅ Да | ❌ Нет | ✅ **Нативно** |
| **SDNS (DNSCrypt) / DNS Fallback** | ❌ Нет | ❌ Нет | ✅ **Нативно** |
| **Правила (binary rule-sets)** | `.mrs` | `.srs` | `.srs` |

---

## 2. Матрица совместимости Clash API (`127.0.0.1:9090`)

По исходникам `shtorm-7/sing-box-extended/experimental/clashapi`:

| Эндпоинт | Используют WebUI / MCP | Статус в `sing-box-extended` | Что нужно изменить |
|---|---|---|---|
| `GET /version` | `app.js`, `mihomo-api.js`, `mcp` | ✅ Есть | Ничего |
| `GET /proxies`, `GET /proxies/{g}`, `PUT /proxies/{g}` | `groups.js`, `mcp` | ✅ Есть | Ничего |
| `GET /proxies/{name}/delay` | `groups.js`, `mcp` | ✅ Есть | Ничего |
| `GET /providers/proxies` | `groups.js`, `nodes-fx.js`, `mcp` | ✅ Есть | Ничего |
| `GET /providers/proxies/{name}` (`subscriptionInfo`) | `app.js`, `mcp` | ✅ Есть | Проверить регистр полей `Upload/Download/Total/Expire` |
| `PUT /providers/proxies/{name}` | `mh_reload_sub` | ✅ Есть | Ничего |
| `GET /providers/proxies/{provider}/{name}/healthcheck` | `groups.js:261`, `mcp/tools_write.go:431` | ⚠️ **Нет per-node** (есть только `/{name}/healthcheck`) | Переключить на `GET /proxies/{name}/delay` |
| `GET / WS /connections`, `DELETE /connections[/{id}]` | `analyzer.js`, `clients.js`, `mcp` | ✅ Есть | Проверить `metadata.type` (`inner` → `tun/tun-in`) |
| `GET /rules` | `rules-fx.js`, `mcp` | ✅ Есть | Учесть сжатие rule-set в `nb_drift_check` |
| `GET /providers/rules` | — | ⚠️ Заглушка (`[]`) | В проекте сейчас не вызывается |
| `WS / GET /logs?level=info` | `analyzer.js`, `mcp/tools_v03.go` | ✅ Есть | **Обновить regex** в `parseBlockedLog()` и `toolAnalyzerSample()` под формат логов `sing-box` |
| `PUT /configs?force=true` (hot-reload) | `scripts/mihomo.sh` | ⚠️ Ограниченный | Проверить поддержку полного reload; fallback — быстрый перезапуск |

---

## 3. Сетевая совместимость с `firewall.sh` и `Zapret2`

Текущая схема `iptables` / `ip6tables` / `ip rule` сохраняется почти 1-в-1 благодаря параметрам `sing-box-extended`:

| Параметр Mihomo | Эквивалент в `sing-box-extended` | Значение |
|---|---|---|
| `tun.device: MetaTun` | `inbounds[tun].interface_name` | `"MetaTun"` |
| `tun.auto-route: true` + `pref 9010` | `inbounds[tun].iproute2_rule_index` | `9010` |
| Таблица TUN (fallback `2022`) | `inbounds[tun].iproute2_table_index` | `2022` |
| `tun.stack: system`, `mtu: 1400` | `stack: "system"`, `mtu: 1400` | Без изменений |
| `routing-mark: 536870912` (`0x20000000`) | `route.default_mark` | `536870912` |
| `"⚡ Zapret2"` `routing-mark: 268435456` (`0x10000000`) | `outbounds[direct].routing_mark` | `268435456` |
| `dns.listen: 0.0.0.0:10553` (для `MH_LOCAL_DNS`/`MH_TETHER_DNS`) | `inbounds[direct]` (`listen_port: 10553`) + `route.rules[{inbound: "dns-in", action: "hijack-dns"}]` | Без изменений в `iptables` |
| `tun.exclude-package` / `include-package` / `exclude-uid` / `include-uid` | Те же поля в `inbounds[tun]` | Прямое соответствие |
| `tun.auto_redirect_nfqueue` | По умолчанию `100` | Не конфликтует с Zapret2 `QNUM=200` (на Android изначально ставим `auto_redirect: false` до тестов) |
| `profile.store-selected` / `store-fake-ip` (`cache.db`) | `experimental.cache_file` (`store_fakeip: true`, `store_subscriptions: true`) | Несовместимый формат — старый `cache.db` игнорируется |

---

## 4. Rule-sets: миграция `.mrs` → `.srs` и AdBlock

1. **Geosite / GeoIP:**
   - Вместо `MetaCubeX/meta-rules-dat` (ветка `meta`, `.mrs`) использовать ветку **`sing`** (`https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/geosite/<tag>.srs` и `geoip/<tag>.srs`) или `SagerNet/sing-geosite` / `SagerNet/sing-geoip`.
2. **AdBlock (`hagezi-pro` и др.):**
   - Для текстовых списков (`oisd-big`, `adguard-dns`, `1hosts-lite`) вместо `mihomo convert-ruleset domain text` использовать:
     ```sh
     sing-box rule-set compile --output adblock_<id>.srs adblock_<id>.json
     ```
     где `adblock_<id>.json` — `{"version": 2, "rules": [{"domain_suffix": [...]}]}`.
   - Для готовых списков — использовать предкомпилированные `.srs` (например, из `hagezi` / `meta-rules-dat` / `sing-box` зеркал).
3. **Кэш:** сохранять в `config/rules/*.srs`.

---

## 5. Рендеринг конфига (`JSON` вместо `YAML + awk`)

Старый `render_mh_cfg()` в `scripts/mihomo.sh` использовал `sed`/`awk` для построчной инъекции в YAML. Для JSON это **хрупко и неприемлемо**.

**Рекомендуемый подход на этой ветке:**
1. Базовый шаблон: [`config/config.template.json`](config/config.template.json) (уже создан в этой ветке и проверяется через `sing-box check -c` в CI).
2. Генератор конфига (`scripts/singbox.sh` + небольшой JSON-рендерер на Go или `jq`, если доступен):
   - Подставляет `sub.url` / `SUB_UA` в `providers[]` (`main-sub`)
   - Подключает `nodes.txt` как `type: local` provider (`custom-nodes`)
   - Включает `🔗 Local-Proxy` + `🔗 Мост` + `override_dialer_options: {"detour": "🔗 Мост"}` при `LOCAL_PROXY_ENABLED=1`
   - Внедряет `exclude_package`/`include_package`/`exclude_uid`/`include_uid`
   - Внедряет `domain_rules.conf`, `app_rules.conf` (`package_name` + `route.find_process: true`), `custom_rules.conf`, `custom_groups.conf`
   - Добавляет `⚡ Zapret2` (если `Z2_ENABLED=1`)
   - Валидирует через `sing-box check -c "$RUNTIME_CFG"` перед запуском/перезапуском!

---

## 6. План поэтапного внедрения на ветке `feat/sing-box-extended`

- **Фаза 1 (сделано в этом коммите):**
  - Полный аудит `netbypass-ksu` и `shtorm-7/sing-box-extended v1.14.10-extended-2.7.6`.
  - Архитектурный документ `SINGBOX_EXTENDED_ARCHITECTURE.md`.
  - Базовый шаблон `config/config.template.json`.
  - Валидация шаблона через реальный бинарник `sing-box-1.14.10-extended-2.7.6` в `.github/workflows/ci.yml`.
- **Фаза 2 (следующий шаг):**
  - Написать `scripts/singbox.sh` (lifecycle: `check`, `version`, `start`, `stop`, `reload`, `GOGC`/`GOMEMLIMIT`, `escape_cgroup`).
  - Написать чистый JSON-рендерер (устойчивый к спецсимволам в URL/названиях нод/правилах).
  - Добавить скачивание `sing-box-extended` в `update.sh` и `.github/workflows/release.yml` (включая `android-arm64-compressed`).
- **Фаза 3:**
  - Адаптировать `action.sh`, `watchdog.sh`, `service.sh`, `diag.sh`, `uninstall.sh` (имя бинарника, PID, `ip rule` check, `rule-set compile`).
  - Адаптировать `.srs` каталоги (`geo-sync`, `adblock-set`).
- **Фаза 4:**
  - Минимальные правки WebUI (`groups.js` healthcheck → `/proxies/{name}/delay`, `analyzer.js` regex логов `sing-box`).
  - Правки MCP (`safety.go` чтение `secret` из JSON и reload, `tools_v03.go` парсер логов, `tools_v05.go` drift check).
- **Фаза 5:**
  - Сборка тестового ZIP-модуля в GitHub Actions и проверка на устройстве (с возможностью отката на `feat/native-dashboard`).
