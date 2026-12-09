# Test checklist

Date of spike: 2026-03-09 (machine: Windows 11 build 26200, WSL mirrored, Hiddify system proxy on `127.0.0.1:12334`).

## Stage 0 — Hyper-V Strict spike

| Check | Result |
|---|---|
| Baseline WSL direct `ifconfig.me` | Real IP `46.242.14.139` |
| `Set-NetFirewallHyperVVMSetting … DefaultOutboundAction Block` | OK (admin) |
| WSL direct after Block | **Blocked** (`curl` exit 28 / timeout) |
| WSL via `http://127.0.0.1:12334` after Block | OK (Hiddify exit IP / IPv6) |
| WSL `http://127.0.0.1:3000` after Block | OK (HTTP 404 from local app) |
| Restore `Allow` | OK; direct IP back |

**Verdict:** Hyper-V outbound Block works with `networkingMode=mirrored`. Gate for WSL Strict scripts: **PASS**.

Notes:

- HiddifyTunnel adapter was **not** present during spike (system proxy mode, not TUN).
- Host WFP / stop-internet full leak tests require TUN up — mark below when done.

## Host — stop-internet

| # | Test | Pass? | Notes |
|---|---|---|---|
| 1 | TUN UP → internet, ipleak = VPN IP | [ ] | Connect Hiddify VPN/TUN first |
| 2 | `taskkill` Hiddify* → no internet / no real IP | [ ] | |
| 3 | Reboot → blocked before Hiddify; OK after connect | [ ] | Skip if installed with **trial** (`--session-only`) |
| 4 | `stopinet panic` restores network | [ ] | |

Install used: stop-internet **v0.1.1** (**trial / session-only**), SHA256 `a2ed672aa169ca28a544f8b624b60a437036e56909e59cd823e7f75235257b18` (matches release `SHA256SUMS.txt`).  
Config deployed to `C:\ProgramData\stop-internet\config.toml` from `config/stopinet.hiddify.toml`.  
`stopinet status`: mode **proxy**, tunnel **down** (Hiddify system proxy); host `ifconfig.me` → `130.17.0.153`.  
For persistent filters (reboot test 3), reinstall **without** `/TASKS=trial`.

## WSL — Strict scripts

| # | Test | Pass? | Notes |
|---|---|---|---|
| 5 | Strict On + Hiddify UP: direct fail, proxy = VPN/exit IP; localhost OK | [x] | direct exit 28; proxy `130.17.0.153`; localhost HTTP 404; 6× `HiddifyKS-LAN-*` |
| 6 | Strict On + Hiddify DOWN: no leak | [ ] | Stop Hiddify / kill proxy port, confirm direct still blocked |
| 7 | git/ssh via ProxyCommand OK when UP, fail when DOWN | [ ] | needs `netcat-openbsd` |
| 8 | Strict Off restores Hyper-V backup | [x] | outbound Allow, merge True, rules removed |

## Commands cheat sheet

```powershell
# detect
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\detect-hiddify.ps1

# WSL Strict
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\wsl-killswitch.ps1 -On
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\wsl-killswitch.ps1 -Status
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\wsl-killswitch.ps1 -Off

# stop-internet (after install)
& 'C:\Program Files\stop-internet\stopinet.exe' status
& 'C:\Program Files\stop-internet\stopinet.exe' panic
```
