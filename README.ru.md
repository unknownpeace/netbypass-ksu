<div align="center">

# NetBypass KSU

**Модульная маршрутизация, шифрованный DNS, `nfqws2` и встроенная OLED-панель для KernelSU / APatch**

[English](README.md) · **Русский**

<br>

[![Release](https://img.shields.io/github/v/release/unknownpeace/netbypass-ksu?style=for-the-badge&color=7c3aed&label=Релиз)](https://github.com/unknownpeace/netbypass-ksu/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/unknownpeace/netbypass-ksu/latest/netbypass_ksu.zip?style=for-the-badge&color=0ea5e9&label=Скачиваний)](https://github.com/unknownpeace/netbypass-ksu/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/unknownpeace/netbypass-ksu/ci.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/unknownpeace/netbypass-ksu/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/Android-KernelSU%20%7C%20APatch-3ddc84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/tiann/KernelSU)
[![License](https://img.shields.io/github/license/unknownpeace/netbypass-ksu?style=for-the-badge&color=64748b&label=Лицензия)](LICENSE)

<br>

[Архитектура](#архитектура) · [Возможности](#возможности) · [vs Zashboard](#своя-панель-против-zashboard) · [Установка](#установка) · [Мост](#локальный-socks5-мост) · [Планы](#планы)

</div>

---

**NetBypass KSU** объединяет [`Mihomo`](https://github.com/MetaCubeX/mihomo) (`TUN`-маршрутизатор), [`nfqws2`](https://github.com/bol-van/zapret2) (обработчик пакетов `NFQUEUE`) и **собственную встроенную панель (`443 КБ`)** в одном автономном модуле KernelSU / APatch — с мгновенным `hot-reload`, живым трекером AdBlock, 4-слойным детектором белых списков и **0% нагрузки в фоне**.

> [!IMPORTANT]
> Проект предназначен исключительно для сетевых исследований, диагностики и управления собственным трафиком на принадлежащих вам устройствах. Модуль не содержит учётных данных, подписок и встроенных региональных списков. Пользователь самостоятельно отвечает за соблюдение применимого законодательства и правил сети.

---

## Архитектура

```mermaid
flowchart LR
    A["Приложения Android\n(198.18.0.1)"] --> TUN["Mihomo TUN\n(MetaTun)"]
    B["Hotspot / USB\n(ap0 · rndis0)"] --> TUN
    TUN --> F{"Конвейер правил"}
    F -->|"Private / Direct"| D["DIRECT"]
    F -->|"hagezi-pro"| R["AdBlock\n(REJECT / PASS)"]
    F -->|"Домены · Приложения · .mrs"| P["Группы прокси\n(url-test / select)"]
    D --> Z["nfqws2\n(NFQUEUE 200)"]
    P --> S["Апстрим / локальный\nSOCKS5-мост"]
    PROBE["Зонд ISP_RAW\n(uid 9996 · pref 8988)"] -.->|"мимо TUN и nfqws2"| NET(("Чистый канал"))
    BENCH["Бенчмарк стратегий\n(uid 9998 · NFQUEUE 201)"] -.->|"изолированный тест"| NET
    Z --> NET
    S --> NET
```

---

## Своя панель против Zashboard

Встроенная панель **Tactical Aurora OLED** находится в `webroot/dashboard/` — чистый HTML/CSS/JS без сборщиков и внешних CDN, с компактными SVG-иконками.

| Показатель | Раньше (с Zashboard) | Своя Панель (`feat/native-dashboard`) | Разница |
| :--- | :---: | :---: | :---: |
| **Размер WebUI** | `9.14 МБ` (`dist.zip`) | **`443 КБ`** | **−95%** |
| **Релизный ZIP** | `38.10 МБ` (`v2.59`) | **`28.77 МБ`** | **−9.33 МБ (−24.5%)** |
| **Сборка релиза в CI** | `~29 с` | **`~15 с`** | **−48%** |
| **Фоновая нагрузка / WS** | Постоянный опрос вкладки | **`0%`** (пауза при скрытии) | Авто-пауза |
| **AdBlock / DPI / Мост** | Разнесены по разным UI | **Единая 3-вкладочная Панель** | Из коробки |

---

## Возможности

### Маршрутизация, DNS и раздача
- **Гибридная маршрутизация (`Mihomo TUN` + `nfqws2`)** — раздельное направление по доменам, IP/CIDR, гео-базам `.mrs` и пакетам приложений через `Mihomo` с обработкой `DIRECT`-трафика через `nfqws2` (`NFQUEUE 200`). Без системной иконки VPN в шторке.
- **Раздельный DoH/DoT для прокси и напрямую** — собственные шифрованные резолверы (`127.0.0.1:10553`), строгая валидация и авто-откат при ошибке.
- **Чистые настройки по умолчанию** — только `geoip-private`, `geosite-private`, фильтр рекламы `hagezi-pro` и `MATCH`.
- **Локальный SOCKS5-мост (`dialer-proxy`)** — вывод трафика через локальный SOCKS5-порт (например `127.0.0.1:1080`) с проверкой доступности, авто-исключением приложения-донора (`exclude-package`) и предупреждением для UDP-протоколов (`hysteria2`, `tuic`, `wireguard`).
- **4-слойный детектор белых списков (`MODE=ISP_RAW`)** — изолированный зонд (`uid 9996:3003`, `ip rule pref 8988`) проверяет чистую линию провайдера даже при поднятом туннеле: доступность РФ, сырой IP (L3), тест 40 КБ и анализ RST/TLS → `OK`, `TSPU_16KB`, `TSPU_RST`, `WHITELIST`, `OFFLINE` или `PARTIAL`.
- **Раздача интернета (Wi-Fi / USB)** — отслеживает `ap0` / `rndis0` по активному IPv4, сохраняет реальные `sourceIP` клиентов (без `MASQUERADE -o MetaTun`), показывает живой счётчик сессий и сам убирает правила при отключении.
- **Защита от утечек IPv6 и DNS** — `MH_BLOCK6`, `MH_LOCAL_DNS`, `MH_DNS_GUARD` и строгие права `0700`/`0600`.

### Встроенная Панель (`Обзор · Панель · Система`)
- **Обзор** — живой индикатор `Mihomo`, `nfqws2`, `TUN` и ОЗУ; оптимистичные тумблеры `Watchdog`, `Auto-Net` и автозапуска; быстрые переходы.
- **Панель** — 8 модульных подвкладок:
  - **Группы** — карточки `select` / `url-test` / `fallback`, поиск, предупреждение о недоступных нодах, переключение в 1 тап, проверка задержек провайдера.
  - **Анализатор** — включаемый `WS /connections` + живой трекер AdBlock (`WS /logs`, вид `Блок`), 3-цветная полоса `РФ / Зарубеж / Блок`, режимы «Список» и «Схема», показ `process` и правила, SVG-иконки ИИ, зарубежных/РФ-сервисов и банков, кнопки `+ В правило` и `Закрыть`.
  - **Клиенты** — смартфон (`198.18.0.1`) и клиенты раздачи с офлайн SVG-детектором платформ (смартфон, ПК, консоль, ТВ, одноплатник), чипы активных сервисов, раскрывающийся список хостов и сброс сессий.
  - **Правила** — визуальный пайплайн приоритетов, SVG-чипы быстрого поиска, живой просмотр `GET /rules`, конструктор групп, каталог `.mrs`, правила по приложениям (`find-process-mode: off ↔ strict`) и пакетный редактор доменов/IP.
  - **Узлы** — KPI-шапка провайдеров, бейджи протоколов, подписка с выбором `User-Agent`, свои URI и импорт Xray JSON.
  - **DPI** — обновлённая вкладка `nfqws2` (glassmorphism): раздельные профили `Wi-Fi` и `LTE`, SVG-схема прохождения пакета, SVG-статусы (`Прошёл` / `ТСПУ` / `Разрыв` / `DNS`), избранное (`★`), свои названия (`✎`) и **изолированный бенчмарк `BYPASS` (`NFQUEUE 201`)**.
  - **Мост** — настройки локального SOCKS5 и карточка 4-слойного **детектора белых списков**.
  - **Приложения** — фильтр `MetaTun` (`Все` / `В обход` / `Только эти`), рабочий профиль, SVG-схема режимов и кнопка **«Банки РФ в обход»**.
- **Система** — 3 подвкладки (`Статус` / `Настройки` / `Логи`): телеметрия, диагностика, логи, безопасное восстановление бэкапа с подтверждением (`Экспорт` / `Импорт` / `Из SD`) и автономное обновление.

### Надёжность и автономные обновления
- **Мгновенный `hot-reload`** (`PUT /configs?force=true`) — применяет правила, группы, приложения, DNS и фильтры за ~1.5–2.5 с без перезапуска `mihomo` и `nfqws2`.
- **Живое описание в KernelSU** — обновляет карточку модуля через `ksud module config set override.description`.
- **Событийный `watchdog.sh`** — на базе `ip monitor` автоматически переключает `Wi-Fi ↔ LTE`, поднимает ядро и бережно держит раздачу во время бенчмарка (`test.bypass`).
- **Усиленный автономный `update.sh`** — проверяет `scriptsSha256`, скачивает пресеты *до* остановки сервисов и делает атомарную подмену `webroot/` (`webroot.new` → `webroot.bak` → `webroot`). Без зависимости от внешнего `updateJson=` в KernelSU.

### Опциональный AI / MCP-сервер (`netbypass-mcp`)
- **Автономный статический Go-бинарник (`bin/netbypass-mcp`)** — работает без Python и Node.js: по `stdio` (0% фонового оверхеда, 0 открытых портов) или в **выключенном по умолчанию** режиме loopback HTTP (`127.0.0.1:8791`, Bearer-токен `0600`) через `action.sh mcp-enabled {0|1}` / `mcp-status` / `mcp-token-rotate` / `mcp-port`.
- **`67` инструментов (`43` read-only) · `3` ресурса · `3` промпта** по всем вкладкам: `nb_evidence_bundle` (Health Score 0–100), `nb_drift_check`, `nb_dualstack_divergence`, `nb_rule_shadow_linter`, `nb_mtu_path_probe`, `nb_speed_test`, `ISP_RAW`, живой Анализатор и профилировщик игр, правила/группы/приложения/мост/клиенты/узлы, не-секретные бэкапы, живая дока `bol-van/zapret2` (`nb_dpi_docs`) и изолированный `BYPASS`-подбор DPI.
- **Безопасность из коробки** — стандартные `ToolAnnotations`, режим `--read-only`, защита `Origin`/`Host` от DNS-rebinding, строгая фильтрация секретов, `dryRun: true` по умолчанию, снимки с `manifest.sha256` (кольцо на 10), журнал транзакций `mcp_tx.json` с восстановлением в `service.sh`, `mcp_audit.log` (`0600`) и **Dead-Man's Switch**. Подробнее: [`mcp/README.md`](mcp/README.md) и [`mcp/SKILL.md`](mcp/SKILL.md).

---

## Требования

- Android с **KernelSU** (или **APatch** / совместимым менеджером).
- Поддержка `xt_NFQUEUE` в ядре (для профилей `nfqws2`).
- Отключённый системный **Частный DNS** в Android (`Выкл`), чтобы DNS шёл через `127.0.0.1:10553`.

## Установка

1. Скачайте `netbypass_ksu.zip` (и при желании `netbypass_ksu.zip.sha256`) из [Releases](https://github.com/unknownpeace/netbypass-ksu/releases/latest).
2. Установите через **KernelSU Manager** (или **APatch**) → **Модули → Установить**.
3. Перезагрузите устройство.
4. Выключите системный **Частный DNS** (**Настройки → Сеть и интернет → Частный DNS → Выкл**).
5. Откройте WebUI **NetBypass KSU** и настройте узлы, правила или DPI-профили.

> [!TIP]
> Еженедельные сборки со свежими версиями ядер и пресетов публикуются каждый понедельник в пререлизе [`weekly`](https://github.com/unknownpeace/netbypass-ksu/releases/tag/weekly).

<details>
<summary><b>Настройка локального SOCKS5-моста</b></summary>

<br>

1. Запустите внешнее прокси-приложение в режиме локального SOCKS5 (без собственного VPN-интерфейса, например `127.0.0.1:1080`).
2. Откройте **Панель → Мост**, введите адрес (и логин/пароль при необходимости) и выберите приложение-донор.
3. Нажмите **Проверить**, затем **Применить**.

</details>

<details>
<summary><b>Структура репозитория</b></summary>

<br>

```text
netbypass-ksu/
├── action.sh                  # Главный CLI/WebUI диспетчер
├── service.sh                 # Автозапуск при загрузке
├── update.sh                  # Автономное обновление (scriptsSha256 + атомарный swap)
├── scripts/
│   ├── common.sh              # Общие хелперы и ksud override.description
│   ├── diag.sh                # 4-слойный зонд ISP_RAW, diag, логи, tether-info
│   ├── mihomo.sh              # Рендер конфига, hot-reload, CRUD групп и правил
│   ├── firewall.sh            # ZAPRET2_POST, DNS guard, блок IPv6, раздача
│   ├── watchdog.sh            # Событийное переключение Wi-Fi/LTE и восстановление
│   ├── test_strategies.sh     # Изолированный бенчмарк BYPASS (NFQUEUE 201)
│   └── zapret2.sh             # Жизненный цикл и профили nfqws2
├── config/                    # config.template.yaml, zapret2.conf, test_domains.conf
├── webroot/                   # WebUI Tactical Aurora OLED без сборщиков
│   ├── index.html, styles.css, app.js, mihomo-api.js, xray.js, dpi.js, apps.js, rules.js, tether.js
│   └── dashboard/             # Встроенная панель (icons, device-detect, groups, clients, analyzer, *-fx.js)
├── mcp/                       # Опциональный Go MCP-сервер (v0.5.0, 0 зависимостей) + SKILL.md
│   ├── main.go, safety.go, tools_read.go, tools_write.go, tools_v03.go, tools_v04.go, tools_v05.go
│   └── zapret2_docs.md, README.md, SKILL.md
├── .github/workflows/         # ci.yml и release.yml
└── AGENTS.md                  # Архитектура и нюансы для контрибьюторов и ИИ-агентов
```

</details>

<details>
<summary><b>CI и сборка релизов</b></summary>

<br>

- **`.github/workflows/ci.yml`** — проверяет LF-окончания, `sh -n`, `module.prop`, неблокирующий `shellcheck`, рекурсивный `node --check` по `webroot/` и `mihomo -t` для `config/config.template.yaml`.
- **`.github/workflows/release.yml`** — запускается по тегам `v*`, по понедельникам (`03:00 UTC`) или вручную (`workflow_dispatch`). Собирает актуальные `mihomo`, `nfqws2`, `static-curl`, статический `netbypass-mcp` (`GOOS=android GOARCH=arm64`) и пресеты; записывает версии в `config/versions.env`; публикует `netbypass_ksu.zip`, `.sha256`, `netbypass_scripts.tar.gz` и `update.json` (с `scriptsSha256`).

</details>

---

## Планы

Зафиксировано в GitHub Issues:
- [#15](https://github.com/unknownpeace/netbypass-ksu/issues/15) — порт концепции на **OpenWrt 25.12+** (`apk` + `nftables/fw4`).
- [#16](https://github.com/unknownpeace/netbypass-ksu/issues/16) — встроенный офлайн `action.sh selftest` и расширение автотестов в CI.

---

## Благодарности и лицензия

В проекте используются открытые компоненты:
- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) — MIT License
- [bol-van/zapret2](https://github.com/bol-van/zapret2) — MIT License
- [stunnel/static-curl](https://github.com/stunnel/static-curl) — MIT License
- [zapret2-youtube-discord](https://git.zapret.moe/zapretdiscordyoutube/zapret2-youtube-discord) — пресеты и списки сообщества

Лицензия: [MIT License](LICENSE).
