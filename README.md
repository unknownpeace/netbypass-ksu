# NetBypass KSU (`Mihomo` + `Zapret2`)

Лёгкий и прозрачный KernelSU-модуль «2-в-1» для обхода сетевых блокировок на Android:
- **Режим `Mihomo` (`TUN system` + `metacubexd`)** — полноценная маршрутизация по доменам, IP и приложениям (`PROCESS-NAME`, включая Рабочий профиль).
- **Режим `Zapret2` (`nfqws2` + Lua)** — лёгкий прямой DPI-обход без VPN с минимальным расходом батареи.

---

## Главные фишки
- **Без конфликтов**: переключение `Mihomo ↔ Zapret2 ↔ Stop` из единого **WebUI** в KernelSU Manager или кнопкой **Action**.
- **Вынесенная подписка**: ссылка Clash YAML хранится отдельно в `/data/adb/netbypass_ksu/sub.url` и не затирается при обновлении модуля.
- **Защита от заморозки Android (`escape_cgroup`)**: демоны `mihomo` и `nfqws2` автоматически переносятся в `/sys/fs/cgroup/cgroup.procs` (`0::/`), чтобы Android App Freezer не замораживал их при сворачивании KernelSU Manager.
- **Профили Wi-Fi ↔ Мобильная сеть (`netwatch.sh`)**: автоматическое переключение пресетов `Zapret2` при смене `wlan0` на LTE/5G и обратно.
- **Фоновый Blockcheck (`test_strategies.sh`)**:
  - **Быстрый тест** (топ-13 пресетов) и **Полный Blockcheck** (все `.txt` пресеты в `zapret2/presets/`).
  - Поддержка **своего домена** и ранжирование по скорости ответа без зависания WebUI.
- **Готовая маршрутизация для РФ (`config.template.yaml`)**:
  - `LibreTorrent` / торрент-клиенты → `🧲 Торрент` (`DIRECT` по умолчанию, до фильтра рекламы).
  - Блокировка рекламы/трекеров (`hagezi-ultimate`).
  - Банки и РФ-сервисы (`СберБанк`, `Госуслуги`, `RuStore`, `VK`, `RuTube`, `MAX`) → `DIRECT` (включая Рабочий профиль).
  - `Roblox` (включая UDP) → `🎮 Игры` (`🎮 Auto-Game`), `YouTube`/`Twitch` → `📺 Видео` (с отсечением QUIC), `AI` (включая Gemini) → `🤖 ИИ`, `Telegram`/`WhatsApp` → `🌍 Мир`.
  - Все группы автотестирования (`⚡ Auto-Best`, `🤖 Auto-AI`, `🎮 Auto-Game`, `🧲 Auto-Torrent`) открыты в `metacubexd` (`http://127.0.0.1:9090/ui`), в любом селекторе можно выбрать любую ноду вручную.
- **Автообновление (`update.sh`)**: обновление `MetaCubeX/mihomo`, `bol-van/zapret2` и пресетов с `git.zapret.moe` прямо из WebUI.

---

## Требования
- Android с **KernelSU** (и `meta-overlayfs`).
- Для режима `Zapret2`: поддержка `xt_NFQUEUE` в ядре.
- В настройках Android **Частный DNS должен быть отключён** (`Выкл`).

## Сборка и релизы
Готовый `netbypass_ksu.zip` автоматически собирается через **GitHub Actions** (`.github/workflows/release.yml`), скачивая официальные бинарники напрямую из `MetaCubeX/mihomo`, `bol-van/zapret2`, `MetaCubeX/metacubexd` и пресеты из `zapret2-youtube-discord`.
