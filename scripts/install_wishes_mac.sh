#!/bin/bash
# Cài trên máy Mac: cứ 2 phút xem app Lenish có nhờ gì không (cụm từ cho video, chủ đề mới), và mỗi ngày
# tìm video mới một lần. Thay cho lịch cũ của install_daily_mac.sh.
#
# Chạy trong một bản sao riêng của kho (~/.tv-video/repo, luôn ở nhánh main), để việc đổi nhánh trong thư mục
# làm việc không làm video mới bị đẩy nhầm chỗ.
#
#   ./scripts/install_wishes_mac.sh ĐỊA_CHỈ_KHO_ĐỒNG_BỘ
#   ./scripts/install_wishes_mac.sh --remove        gỡ, không xoá dữ liệu
#   Nhật ký:  ~/Library/Logs/tv-video-wishes.log
set -e
REPO="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="com.tvdashboard.video-wishes"
OLD="com.tvdashboard.video-daily"
AGENTS="$HOME/Library/LaunchAgents"
HOUSE="$HOME/.tv-video"
LOG="$HOME/Library/Logs/tv-video-wishes.log"

if [ "$1" = "--remove" ]; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$AGENTS/$LABEL.plist"
  echo "Đã gỡ."
  exit 0
fi
[ -n "$1" ] || { echo "Thiếu địa chỉ kho đồng bộ."; exit 1; }
MAIN="${MAIN_REPO:-$REPO}"                       # nơi có .env.local và .venv
[ -f "$MAIN/.env.local" ] && [ -x "$MAIN/.venv/bin/python" ] || { echo "Thiếu $MAIN/.env.local hoặc .venv"; exit 1; }

mkdir -p "$HOUSE"; chmod 700 "$HOUSE"
ln -sf "$MAIN/.env.local" "$HOUSE/keys.env"
printf 'SYNC_URL=%q\nPYTHON=%q\n' "$1" "$MAIN/.venv/bin/python" > "$HOUSE/sync.env"; chmod 600 "$HOUSE/sync.env"
if [ ! -d "$HOUSE/repo" ]; then
  git clone -q --filter=blob:none --sparse --branch main "$(git -C "$MAIN" remote get-url origin)" "$HOUSE/repo"
  git -C "$HOUSE/repo" sparse-checkout set scripts video docs/video-data
fi

cat > "$AGENTS/$LABEL.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$HOUSE/repo/scripts/run_wishes.sh</string></array>
  <key>StartInterval</key><integer>120</integer>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
launchctl bootout "gui/$(id -u)/$OLD" 2>/dev/null || true
[ -f "$AGENTS/$OLD.plist" ] && mv "$AGENTS/$OLD.plist" "$HOUSE/$OLD.plist.old"   # giữ lại để quay về được
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENTS/$LABEL.plist"
echo "Đã cài. Nhật ký: $LOG"
