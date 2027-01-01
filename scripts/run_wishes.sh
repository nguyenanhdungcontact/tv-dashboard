#!/bin/bash
# Một lượt của scripts/video_wishes.py, do launchd gọi 2 phút một lần (xem install_wishes_mac.sh).
cd "$(dirname "$0")/.." || exit 1
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:$PATH"
set -a; source ../keys.env; source ../sync.env; set +a
exec "$PYTHON" -W ignore -u scripts/video_wishes.py
