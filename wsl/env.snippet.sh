# Hiddify kill-switch helpers for WSL (mirrored + Hyper-V Strict).
# Usage:  source /mnt/c/Code_Win/go_kill_switch/wsl/env.snippet.sh
# Or append to ~/.bashrc

# Mixed HTTP proxy + SOCKS5 on the Windows host (Hiddify).
export http_proxy="http://127.0.0.1:12334"
export https_proxy="http://127.0.0.1:12334"
export HTTP_PROXY="$http_proxy"
export HTTPS_PROXY="$https_proxy"
export ALL_PROXY="socks5h://127.0.0.1:12334"
export all_proxy="$ALL_PROXY"

# Keep local o-app / Docker-on-localhost traffic direct.
export NO_PROXY="localhost,127.0.0.1,::1"
export no_proxy="$NO_PROXY"

# Quick checks:
#   curl -sS https://ifconfig.me                  # via proxy → VPN/exit IP
#   http_proxy= https_proxy= ALL_PROXY= curl -m5 -sS https://ifconfig.me  # must fail under Strict
