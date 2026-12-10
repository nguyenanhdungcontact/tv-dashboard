#!/bin/bash
# Cài TV Home làm màn hình chính cho TV Xiaomi (Google TV) từ máy Mac, qua ADB (Wi-Fi).
# Mọi bước đều đảo ngược được bằng:  ./scripts/tv_setup.sh restore
#
#   ./scripts/tv_setup.sh connect 192.168.1.50   kết nối TV (lần đầu TV hỏi "Cho phép gỡ lỗi?" → chọn Luôn cho phép)
#   ./scripts/tv_setup.sh install [file.apk]     cài / cập nhật app TV Home (không có file: tải bản mới nhất từ GitHub)
#   ./scripts/tv_setup.sh home                   đặt TV Home làm màn hình chính + bật bắt nút Home
#   ./scripts/tv_setup.sh photos [thư mục]       chép ảnh yêu thích lên TV (mặc định ~/Pictures/TV Home)
#   ./scripts/tv_setup.sh debloat                tắt dần từng app quảng cáo / theo dõi (hỏi từng app)
#   ./scripts/tv_setup.sh status                 xem TV đang dùng màn hình chính nào
#   ./scripts/tv_setup.sh restore                trả lại màn hình Google TV và bật lại các app đã tắt
#   ./scripts/tv_setup.sh all 192.168.1.50       connect + install + home + photos
#
# Cần: brew install android-platform-tools   (và gh nếu muốn tự tải APK: brew install gh)
set -e
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

PKG="dev.tvdash.app"
HOME_ACT="$PKG/.MainActivity"
SERVICE="$PKG/.HomeKeyService"
STATE_DIR="$HOME/.tv-home"
mkdir -p "$STATE_DIR"
IP_FILE="$STATE_DIR/tv_ip"
DISABLED_FILE="$STATE_DIR/disabled_packages.txt"
PHOTO_DIR_TV="/sdcard/Android/data/$PKG/files/photos"

say()  { printf "\n\033[1m%s\033[0m\n" "$*"; }
die()  { printf "\033[31m%s\033[0m\n" "$*"; exit 1; }
command -v adb >/dev/null || die "Chưa có adb. Cài bằng: brew install android-platform-tools"

target() {
  local ip="${1:-$(cat "$IP_FILE" 2>/dev/null)}"
  [ -z "$ip" ] && die "Chưa biết IP của TV. Chạy: ./scripts/tv_setup.sh connect <IP>  (xem IP ở Cài đặt → Mạng & Internet trên TV)"
  [[ "$ip" == *:* ]] || ip="$ip:5555"
  echo "$ip"
}
A() { adb -s "$(target)" "$@"; }
sh_() { A shell "$@" | tr -d '\r'; }

cmd_connect() {
  local t; t="$(target "$1")"
  echo "${t%%:*}" > "$IP_FILE"
  say "Kết nối $t …"
  adb connect "$t" | tee /dev/stderr | grep -qiE "connected|already" || die "Không kết nối được. Kiểm tra: TV và Mac cùng Wi-Fi, đã bật Tùy chọn nhà phát triển → Gỡ lỗi USB (xem docs/TV_HOME.md)."
  sleep 1
  if A get-state 2>/dev/null | grep -q device; then
    echo "Đã kết nối: $(sh_ getprop ro.product.model) · Android $(sh_ getprop ro.build.version.release)"
  else
    die "TV đang hỏi 'Cho phép gỡ lỗi USB?'. Chọn 'Luôn cho phép từ máy tính này' trên TV rồi chạy lại lệnh."
  fi
}

cmd_install() {
  local apk="$1"
  if [ -z "$apk" ]; then
    command -v gh >/dev/null || die "Không có gh. Tải APK ở tab Actions của repo (artifact tv-dashboard-apk), giải nén rồi chạy: ./scripts/tv_setup.sh install đường/dẫn/app-debug.apk"
    say "Tải APK mới nhất từ GitHub Actions…"
    rm -rf "$STATE_DIR/apk" && mkdir -p "$STATE_DIR/apk"
    local run
    run=$(gh run list --workflow build-apk.yml --status success --limit 1 --json databaseId -q '.[0].databaseId')
    [ -z "$run" ] && die "Chưa có bản build thành công nào."
    gh run download "$run" -n tv-dashboard-apk -D "$STATE_DIR/apk"
    apk="$STATE_DIR/apk/app-debug.apk"
  fi
  [ -f "$apk" ] || die "Không thấy file $apk"
  say "Cài $apk lên TV…"
  A install -r "$apk"
  # mở app một lần để Android tạo thư mục riêng của app (nơi chứa ảnh)
  A shell am start -n "$HOME_ACT" >/dev/null 2>&1 || true
}

enable_service() {
  local cur
  cur="$(sh_ settings get secure enabled_accessibility_services)"
  [ "$cur" = "null" ] && cur=""
  echo "$cur" > "$STATE_DIR/accessibility_before.txt.tmp"
  [ -f "$STATE_DIR/accessibility_before.txt" ] || mv "$STATE_DIR/accessibility_before.txt.tmp" "$STATE_DIR/accessibility_before.txt"
  rm -f "$STATE_DIR/accessibility_before.txt.tmp"
  if [[ ":$cur:" != *":$SERVICE:"* ]]; then
    local next="${cur:+$cur:}$SERVICE"
    A shell settings put secure enabled_accessibility_services "$next"
  fi
  A shell settings put secure accessibility_enabled 1
}

cmd_home() {
  A shell pm list packages "$PKG" | grep -q "$PKG" || die "TV chưa có app TV Home. Chạy: ./scripts/tv_setup.sh install"
  say "Đặt TV Home làm màn hình chính…"
  A shell cmd package set-home-activity --user 0 "$HOME_ACT" || echo "  (TV không cho đặt trực tiếp, sẽ dựa vào dịch vụ bắt nút Home)"
  say "Bật dịch vụ bắt nút Home (Trợ năng → TV Home)…"
  enable_service
  A shell cmd appops set "$PKG" AUTO_START allow >/dev/null 2>&1 || true
  A shell dumpsys deviceidle whitelist +"$PKG" >/dev/null 2>&1 || true
  say "Kiểm tra…"
  echo "Màn hình chính hiện tại: $(sh_ cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tail -1)"
  A shell input keyevent KEYCODE_HOME
  sleep 2
  echo "Đang hiện trên TV: $(sh_ dumpsys activity activities | grep -m1 -E 'mResumedActivity|topResumedActivity' | sed 's/.*{//; s/}.*//')"
  echo
  echo "Giờ thử bấm nút Home trên remote. Nếu vẫn ra màn hình Google TV, xem mục 'Nút Home chưa ăn' trong docs/TV_HOME.md."
}

cmd_photos() {
  local src="${1:-$HOME/Pictures/TV Home}"
  [ -d "$src" ] || { mkdir -p "$src"; die "Đã tạo thư mục '$src'. Bỏ ảnh yêu thích vào đó rồi chạy lại lệnh."; }
  local tmp="$STATE_DIR/photos_resized"
  rm -rf "$tmp" && mkdir -p "$tmp"
  say "Thu nhỏ ảnh về 2560px cho nhẹ…"
  local n=0
  # tên mới mỗi lần chép (theo giờ), để TV không hiện lại ảnh cũ đã lưu tạm
  local stamp; stamp="$(date +%Y%m%d%H%M%S)"
  while IFS= read -r -d '' f; do
    n=$((n + 1))
    local out; out="$tmp/$stamp-$(printf '%04d' $n).jpg"
    if command -v sips >/dev/null; then
      sips -s format jpeg -s formatOptions 92 -Z 2560 "$f" --out "$out" >/dev/null 2>&1 || cp "$f" "$out"
    else
      cp "$f" "$out"
    fi
  done < <(find "$src" -maxdepth 2 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.heic' -o -iname '*.webp' \) -print0 | sort -z)
  [ $n -eq 0 ] && die "Không có ảnh nào trong '$src'."
  say "Chép $n ảnh lên TV…"
  A shell rm -rf "$PHOTO_DIR_TV" >/dev/null 2>&1 || true
  A shell mkdir -p "$PHOTO_DIR_TV"
  A push "$tmp/." "$PHOTO_DIR_TV/" >/dev/null
  echo "Xong. Ảnh sẽ hiện trên màn hình chính sau vài giây (hoặc khi bấm Home)."
}

cmd_debloat() {
  say "Tìm các app quảng cáo / theo dõi / gợi ý trên TV…"
  # Không bao giờ đụng tới: dịch vụ Google Play, cài đặt, bàn phím, trình cài app, màn hình gốc.
  local keep='gms|gsf|vending|settings|packageinstaller|inputmethod|launcherx|tvlauncher|setupwraith|webview|permissioncontroller|bluetooth|systemui|katniss'
  local cands
  cands=$(sh_ pm list packages -e | sed 's/package://' | grep -iE 'ad(s|vert|solution|service)|analytic|statistic|feedback|track|recommend|promo|bugreport|\.dreamx|tvrecommendations|partnersetup|mitv\.(news|shop|game|mall)' | grep -viE "$keep" | sort -u)
  [ -z "$cands" ] && { echo "Không thấy app nào đáng tắt."; return; }
  echo "Các app dưới đây có thể tắt (tắt được bật lại bằng 'restore'). Gõ y để tắt, Enter để bỏ qua."
  for p in $cands; do
    read -r -p "  Tắt $p ? [y/N] " ans < /dev/tty
    if [ "$ans" = "y" ] || [ "$ans" = "Y" ]; then
      if A shell pm disable-user --user 0 "$p" >/dev/null 2>&1; then
        echo "$p" >> "$DISABLED_FILE"; echo "    đã tắt"
      else
        echo "    TV không cho tắt app này"
      fi
    fi
  done
  echo "Mẹo: trên Google TV, vào Cài đặt → Tài khoản → Google TV → bật 'Chế độ chỉ dùng ứng dụng' (Apps only mode) để màn hình gốc cũng hết đề xuất phim."
}

cmd_status() {
  echo "Màn hình chính: $(sh_ cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tail -1)"
  echo "Trợ năng đang bật: $(sh_ settings get secure enabled_accessibility_services)"
  echo "Số ảnh trên TV: $(sh_ ls "$PHOTO_DIR_TV" 2>/dev/null | wc -l | tr -d ' ')"
  [ -f "$DISABLED_FILE" ] && echo "App đã tắt: $(tr '\n' ' ' < "$DISABLED_FILE")"
}

cmd_restore() {
  say "Trả lại màn hình chính Google TV…"
  local stock
  stock=$(sh_ cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.HOME \
    | grep -oE '(com\.google\.android\.apps\.tv\.launcherx|com\.google\.android\.tvlauncher|com\.mitv\.tvhome[a-z.]*)/[A-Za-z0-9_.$]+' | head -1)
  if [ -n "$stock" ]; then
    echo "  về $stock"
    A shell cmd package set-home-activity --user 0 "$stock" || true
  else
    echo "  Không tìm thấy màn hình gốc; vào Cài đặt → Ứng dụng → Ứng dụng mặc định → Màn hình chính để chọn lại."
  fi
  local before=""
  [ -f "$STATE_DIR/accessibility_before.txt" ] && before="$(cat "$STATE_DIR/accessibility_before.txt")"
  if [ -n "$before" ]; then
    A shell settings put secure enabled_accessibility_services "$before"
  else
    A shell settings put secure enabled_accessibility_services "''"
    A shell settings put secure accessibility_enabled 0
  fi
  rm -f "$STATE_DIR/accessibility_before.txt"
  if [ -f "$DISABLED_FILE" ]; then
    say "Bật lại các app đã tắt…"
    while read -r p; do [ -n "$p" ] && A shell pm enable --user 0 "$p" >/dev/null 2>&1 && echo "  bật lại $p"; done < "$DISABLED_FILE"
    rm -f "$DISABLED_FILE"
  fi
  A shell input keyevent KEYCODE_HOME
  echo "Xong. App TV Home vẫn còn trong danh sách ứng dụng; gỡ hẳn bằng: adb uninstall $PKG"
}

case "$1" in
  connect) cmd_connect "$2" ;;
  install) cmd_install "$2" ;;
  home)    cmd_home ;;
  photos)  shift; cmd_photos "$*" ;;
  debloat) cmd_debloat ;;
  status)  cmd_status ;;
  restore) cmd_restore ;;
  all)     cmd_connect "$2"; cmd_install; cmd_home; cmd_photos ;;
  *) sed -n '2,15p' "$0" ;;
esac
