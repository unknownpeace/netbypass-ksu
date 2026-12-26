# NetBypass KSU

[English](README.md) | **Русский**

[![Release](https://img.shields.io/github/v/release/unknownpeace/netbypass-ksu?style=flat-square&label=release)](https://github.com/unknownpeace/netbypass-ksu/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/unknownpeace/netbypass-ksu/latest/netbypass_ksu.zip?style=flat-square&label=downloads&color=blue)](https://github.com/unknownpeace/netbypass-ksu/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/unknownpeace/netbypass-ksu/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/unknownpeace/netbypass-ksu/actions/workflows/ci.yml)
[![Last Commit](https://img.shields.io/github/last-commit/unknownpeace/netbypass-ksu?style=flat-square&label=updated)](https://github.com/unknownpeace/netbypass-ksu/commits/main)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20KernelSU-3ddc84?style=flat-square)](https://github.com/tiann/KernelSU)
[![License](https://img.shields.io/github/license/unknownpeace/netbypass-ksu?style=flat-square&label=license)](LICENSE)

[Возможности](#основные-возможности) · [Требования](#требования) · [Установка](#установка) · [SOCKS5-мост](#локальный-socks5-мост) · [Структура](#структура-репозитория) · [CI и релизы](#ci-и-релизы)

Модульный менеджер сетевой маршрутизации на базе политик, шифрованного DNS и диагностики пакетов для устройств Android с **KernelSU** или **APatch**.

Объединяет открытые сетевые компоненты — [`Mihomo`](https://github.com/MetaCubeX/mihomo) (TUN-маршрутизатор), [`nfqws2`](https://github.com/bol-van/zapret2) (обработчик пакетов `NFQUEUE`) и [`Zashboard`](https://github.com/Zephyruso/zashboard) (веб-панель) — в едином лёгком WebUI с мгновенным применением настроек без фоновых приложений.

> **Отказ от ответственности:** проект предназначен исключительно для технических сетевых задач, исследований, диагностики и управления собственным трафиком на принадлежащих вам устройствах. Модуль не содержит учётных данных, подписок или встроенных региональных списков. Пользователь самостоятельно отвечает за соблюдение применимого законодательства и правил сети.

---

## Основные возможности

### Маршрутизация и DNS
- **Гибридная маршрутизация (`Mihomo TUN` + `nfqws2`)** — раздельное направление трафика по доменам, IP/CIDR, гео-базам (`.mrs`) и пакетам приложений через `Mihomo` с опциональной обработкой `DIRECT`-соединений через `nfqws2` (`NFQUEUE 200`). Работает на уровне ядра без иконки системного VPN в шторке.
- **Кастомный DoH/DNS для прокси и напрямую** — раздельные настройки шифрованного DNS (`DoH` / `DoT`) для проксируемого и прямого трафика (`127.0.0.1:10553`), актуальные пресеты 2026 года, строгая валидация и автоматический откат при ошибке.
- **Минимальный набор правил по умолчанию** — из коробки только базовые правила (`geoip-private`, `geosite-private`, фильтр рекламы `hagezi-pro` и `MATCH`). Встроенных региональных списков нет — вся пользовательская маршрутизация настраивается вручную.
- **Локальный SOCKS5-мост (`dialer-proxy`)** — направление исходящего трафика через внешний локальный SOCKS5 (например, `127.0.0.1:1080`) с проверкой доступности, автоматическим исключением приложения-донора (`exclude-package`) и предупреждением для UDP-протоколов (`hysteria2`, `tuic`, `wireguard`).
- **Раздача интернета (Wi-Fi / USB)** — автоматическое определение активных интерфейсов (`ap0`, `rndis0`) по IPv4-адресу, настройка правил `ip rule` / `iptables` и перенаправления DNS, сохранение реальных `sourceIP` клиентов для `Zashboard → Connections` (без `MASQUERADE -o MetaTun`), отображение подключённых клиентов в реальном времени с кнопкой **Zashboard** (копирует IP и открывает панель) и корректная очистка при отключении.
- **Защита от утечек IPv6 и DNS** — цепочки `MH_BLOCK6`, `MH_LOCAL_DNS`, `MH_DNS_GUARD` и права `0700`/`0600` на каталоги и конфиги.

### WebUI (Tactical Aurora OLED)
- **Обзор** — центральный индикатор состояния с живыми метриками `Mihomo`, `nfqws2`, `TUN` и ОЗУ; переключатели `Watchdog`, `Auto-Net` и автозапуска; кнопка обновления статуса.
- **Сеть**
  - **Узлы** — URL подписки с выбором `User-Agent` (`Mihomo`, `v2rayNG`, `Happ`, `ClashMeta`, `FlClash`), пользовательские узлы и импорт Xray JSON.
  - **Правила** — единый конструктор с пользовательскими группами (`select` / `url-test` / `fallback` + regex-фильтр), кнопкой **редактирования группы** и **единой кнопкой сохранения** для трёх вкладок:
    - **Теги `.mrs`** — каталог MetaCubeX с поиском и мульти-выбором.
    - **Приложения** — мульти-выбор приложений (авто-переключение `find-process-mode: off ↔ strict`).
    - **Домены / IP** — пакетный ввод `DOMAIN-SUFFIX` и `IP-CIDR`.
  - **Профили пакетов** — раздельные профили `nfqws2` для `Wi-Fi` и мобильной сети, голосовые UDP-порты, опциональная блокировка QUIC, редактор своих стратегий, отдельный список **Избранное (`★`)** с применением в 1 тап, **своими названиями (`✎`)** и **изолированным бенчмарком (`BYPASS`)**.
  - **Мост** — адрес локального SOCKS5, логин/пароль, выбор приложения-донора и кнопка **Проверить**.
  - **Приложения** — фильтр `MetaTun` (`Все` / `В обход` / `Только эти`), включая рабочий профиль (`User 10`).
- **Система** — телеметрия процессов, карточка клиентов раздачи, полная диагностика, просмотр логов (отдельный `mihomo_check.log`, логи обновлений и тестов, кнопка очистки), обновление компонентов и **резервная копия v2**.

### Надёжность и производительность
- **Мгновенный `hot-reload`** — применение изменений групп, правил, приложений, DNS, подписки и фильтра через API Mihomo (`PUT /configs?force=true` с `--skip-render`) за ~1.5–2.5 с без перезапуска `mihomo` и `nfqws2`.
- **Изолированный бенчмарк (`scripts/test_strategies.sh`)** — запускает временный `nfqws2` на `NFQUEUE 201` и направляет тестовые запросы от `uid 9998:3003` (`ip rule pref 8989`, пропуск `ZAPRET2_POST` queue `200`) в обход `MetaTun`, не прерывая основной туннель. Показывает точную причину и задержку по каждой цели (`OK/FAIL(code:ms)`), живую сегментированную полосу прогресса, раскрывающиеся карточки без сброса при обновлении и явную кнопку **Применить** на каждой карточке.
- **Изолированный зонд белых списков (`MODE=ISP_RAW`)** — диагностика проверяет голую линию провайдера через отдельный `uid 9996:3003` (`ip rule pref 8988`, в обход `MetaTun` и `nfqws2`), отличая полный доступ, обрыв 16 КБ (ТСПУ) и режим белых списков независимо от туннеля.
- **Авто-переключение `Wi-Fi ↔ LTE` (`scripts/watchdog.sh`)** — событийный мониторинг через `ip monitor` со сменой профилей и синхронизацией `ip rule` (`pref 5000`).
- **Низкое потребление ресурсов** — лимиты Go-рантайма (`GOGC`, `GOMEMLIMIT`), ограничение `NFQUEUE` через `xt_connbytes`, изоляция `escape_cgroup` и параметр `proxy` у HTTP `rule-providers`.
- **Полная резервная копия v2** — экспорт и импорт `/sdcard/Download/netbypass_backup.json` (подписка, узлы, группы, `.mrs`-правила, правила приложений, домены/IP, **DoH/DNS для прокси и напрямую**, **избранные профили**, **псевдонимы профилей**, пользовательские стратегии, настройки моста и фильтр приложений).
- **Двухуровневые обновления** — обновление компонентов и пресетов из WebUI (`update.sh`, сначала загрузка пресетов, потом остановка сервиса) и OTA-обновление модуля через KernelSU Manager (`updateJson`).

---

## Требования

- Устройство Android с **KernelSU** (или **APatch** / совместимым менеджером).
- Поддержка `xt_NFQUEUE` в ядре (для профилей `nfqws2`).
- В системных настройках Android **Частный DNS** должен быть отключён (`Выкл`), чтобы DNS-запросы обрабатывались на `127.0.0.1:10553`.

---

## Установка

1. Скачайте `netbypass_ksu.zip` (и при желании `netbypass_ksu.zip.sha256` для проверки целостности) из [последнего релиза](https://github.com/unknownpeace/netbypass-ksu/releases/latest).
2. Установите архив через **KernelSU Manager** (или **APatch**): **Модули → Установить**.
3. Перезагрузите устройство.
4. Отключите системный **Частный DNS** (**Настройки → Сеть и интернет → Частный DNS → Выкл**).
5. Откройте WebUI **NetBypass KSU** из менеджера и настройте узлы, правила или профили пакетов.

> **Совет:** каждый понедельник автоматически обновляется пререлиз [`weekly`](https://github.com/unknownpeace/netbypass-ksu/releases/tag/weekly) со свежими версиями ядер и пресетов.

---

## Локальный SOCKS5-мост

1. Запустите внешнее прокси-приложение в режиме локального SOCKS5 (без собственного VPN-интерфейса, например на `127.0.0.1:1080`).
2. Откройте **Сеть → Мост** в WebUI, укажите адрес (и логин/пароль при необходимости) и выберите приложение-донор.
3. Нажмите **Проверить**, чтобы убедиться, что порт отвечает, затем **Применить**.

---

## Структура репозитория

- `action.sh` — основной CLI-контроллер для WebUI, `service.sh` и `watchdog.sh`.
- `scripts/` — модули (`mihomo.sh`, `firewall.sh`, `watchdog.sh`, `test_strategies.sh`, `common.sh` и др.).
- `config/` — `config.template.yaml`, `zapret2.conf` и `test_domains.conf`.
- `webroot/` — автономный WebUI (`index.html`, `app.js`, `styles.css`).
- `update.sh` — скрипт обновления компонентов и пресетов.
- [AGENTS.md](AGENTS.md) — архитектура, инварианты и особенности Android 16 для контрибьюторов и ИИ-агентов.

---

## CI и релизы

- `.github/workflows/ci.yml` — проверка LF-окончаний (скрипты, конфиги, `module.prop`), синтаксиса shell (`sh -n`) и `module.prop`, неблокирующий `shellcheck`, проверка JS в WebUI (`node --check`) и валидация `config/config.template.yaml` через `mihomo -t`.
- `.github/workflows/release.yml` — сборка по тегам `v*`, по расписанию каждый понедельник (`03:00 UTC`, обновление пререлиза `weekly`) или вручную (`workflow_dispatch`). Тянет актуальные релизы `mihomo`, `zashboard`, `nfqws2`, `static-curl` и пресетов с повторными попытками и проверкой бинарников; записывает версии в `config/versions.env` и в `Summary` сборки; публикует `netbypass_ksu.zip`, `netbypass_ksu.zip.sha256`, а для тегов `v*` — также `netbypass_scripts.tar.gz` и `update.json`.

---

## Благодарности и лицензия

В проекте используются следующие открытые компоненты:

- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) — MIT License
- [bol-van/zapret2](https://github.com/bol-van/zapret2) — MIT License (`docs/LICENSE.txt`)
- [Zephyruso/zashboard](https://github.com/Zephyruso/zashboard) — MIT License
- [stunnel/static-curl](https://github.com/stunnel/static-curl) — MIT License
- [zapret2-youtube-discord](https://git.zapret.moe/zapretdiscordyoutube/zapret2-youtube-discord) — пресеты и списки сообщества

Распространяется под лицензией [MIT License](LICENSE).
