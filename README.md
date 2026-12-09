# Kill switch для Hiddify (Windows + WSL)

Хост: [stop-internet](https://github.com/Morkoshka/stop-internet) (WFP, fail-closed).  
WSL2 (mirrored): Hyper-V Firewall Strict — скрипты в этом репо.

Без Hiddify наружу нет сети. LAN по умолчанию разрешён (`allow_lan = true`).

## Ежедневно

1. Hiddify → **Connect (TUN)**. Адаптер должен быть `tun0` (Up).
2. stop-internet в трее: **Automatic** / **Tunnel only** (зелёный = через VPN).
3. WSL (если нужен no-leak): Strict **On** (см. ниже) + прокси в shell.

| Нужно | Действие |
|---|---|
| Временно весь интернет | Трей → **Normal internet** (15 мин / 1 ч) |
| Аварийно снять KS на хосте | Пуск → **stop-internet — аварийное отключение** или `stopinet panic` |
| Снять Strict в WSL | `wsl-killswitch.ps1 -Off` (админ) |

Утром: Hiddify Connect → при необходимости Strict On → работать.

## Хост: stop-internet

### Установка (один раз)

Админ PowerShell. Сначала пробный режим (session-only), потом постоянный.

1. Скачать `stop-internet-*-setup.exe` с [релизов](https://github.com/Morkoshka/stop-internet/releases), сверить SHA-256.
2. Проверить пути/адаптер при поднятом VPN:

   ```powershell
   cd C:\Code_Win\go_kill_switch
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\detect-hiddify.ps1
   Get-NetAdapter -IncludeHidden | Where-Object Name -eq 'tun0'
   ```

3. Trial (можно откатить остановкой службы):

   ```powershell
   .\path\to\stop-internet-0.1.1-setup.exe /CONFIG="C:\Code_Win\go_kill_switch\config\stopinet.hiddify.toml"
   ```

   В мастере включи **Пробный режим**.

4. Когда всё ок — **постоянный** install (**без** trial):

   ```powershell
   & 'C:\Program Files\stop-internet\stopinet.exe' install --config "C:\Code_Win\go_kill_switch\config\stopinet.hiddify.toml"
   ```

   Или setup с `/TASKS="!trial"`.

5. Проверка:

   ```powershell
   & 'C:\Program Files\stop-internet\stopinet.exe' status
   ```

   Нужно: **нет** `session-only`, есть `persistent` / `boot-time`, при VPN — `tun0 up`.  
   В `ImagePath` службы не должно быть `--session-only`.

Конфиг: [`config/stopinet.hiddify.toml`](config/stopinet.hiddify.toml) — в `tunnel_apps` должны быть и `Hiddify.exe`, и `HiddifyCli.exe` (иначе Tunnel only режет wire-линк VPN).

### Команды

```powershell
& 'C:\Program Files\stop-internet\stopinet.exe' status
& 'C:\Program Files\stop-internet\stopinet.exe' mode tunnel
& 'C:\Program Files\stop-internet\stopinet.exe' mode proxy
& 'C:\Program Files\stop-internet\stopinet.exe' panic
```

## WSL: Strict

Нужны: Windows 11, `.wslconfig` с `networkingMode=mirrored`, `firewall=true` (не `false`).  
Скрипты — **только из PowerShell от администратора** (не из обычного терминала Cursor).

```powershell
cd C:\Code_Win\go_kill_switch
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\wsl-killswitch.ps1 -Status
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\wsl-killswitch.ps1 -On
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\wsl-killswitch.ps1 -Off
```

Под Strict наружу только через Hiddify на хосте: `127.0.0.1:12334`.  
`localhost` (o-app и т.п.) остаётся.

### Прокси в WSL (один раз)

В `~/.bashrc`:

```bash
source /mnt/c/Code_Win/go_kill_switch/wsl/env.snippet.sh
```

Проверка:

```bash
curl -m 25 -sS -x http://127.0.0.1:12334 https://ifconfig.me   # IP VPN
http_proxy= https_proxy= ALL_PROXY= curl -m 8 -sS https://ifconfig.me  # должен упасть при Strict On
```

- SSH/git: `netcat-openbsd` + [`wsl/ssh_config.snippet`](wsl/ssh_config.snippet) → `~/.ssh/config`
- apt: [`wsl/apt-proxy.snippet`](wsl/apt-proxy.snippet)
- Docker Desktop: HTTP/HTTPS proxy `http://127.0.0.1:12334`

## Если нет сети

| Слой | Снять |
|---|---|
| Хост | `stopinet panic` или пункт в Пуске |
| WSL | админ: `wsl-killswitch.ps1 -Off` |
| Оба | оба действия |

Долгий offline после удаления: [recovery](https://github.com/Morkoshka/stop-internet/blob/main/docs/recovery.md).

## Важно

- stop-internet **не подписан** (SmartScreen — норма).
- WFP на хосте **не закрывает** WSL → для no-leak WSL нужен Strict.
- Адаптер Hiddify здесь — **`tun0`**, не `HiddifyTunnel`.
- Геолокация по Wi‑Fi kill switch не режет.
- Чеклист: [`docs/test-checklist.md`](docs/test-checklist.md).

## Файлы

```
config/stopinet.hiddify.toml   # конфиг stop-internet под Hiddify
scripts/detect-hiddify.ps1     # пути exe / адаптер
scripts/wsl-killswitch.ps1     # Strict On/Off/Status (админ)
wsl/env.snippet.sh             # proxy в shell
wsl/ssh_config.snippet         # git/ssh через SOCKS
wsl/apt-proxy.snippet          # apt через прокси
```
