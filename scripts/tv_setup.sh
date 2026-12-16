#!/bin/bash
# Cài TV Home làm màn hình chính cho TV Xiaomi (Google TV) từ máy Mac, qua ADB (Wi-Fi).
# Mọi bước đều đảo ngược được bằng:  ./scripts/tv_setup.sh restore
#
#   ./scripts/tv_setup.sh pair 192.168.1.50:37123 123456   ghép đôi lần đầu (Android 11+, "Gỡ lỗi không dây")
#   ./scripts/tv_setup.sh connect 192.168.1.50:41169       kết nối TV (IP:cổng hiện trong "Gỡ lỗi không dây")
#   ./scripts/tv_setup.sh install [file.apk]     cài / cập nhật app TV Home (không có file: tải bản mới nhất từ GitHub)
#   ./scripts/tv_setup.sh home                   đặt TV Home làm màn hình chính + bật bắt nút Home
#   ./scripts/tv_setup.sh photos [thư mục]       chép ảnh yêu thích lên TV (mặc định ~/Pictures/TV Home)
#   ./scripts/tv_setup.sh debloat                tắt dần từng app quảng cáo / theo dõi (hỏi từng app)
#   ./scripts/tv_setup.sh status                 xem TV đang dùng màn hình chính nào
#   ./scripts/tv_setup.sh restore                trả lại màn hình Google TV và bật lại các app đã tắt
#   ./scripts/tv_setup.sh all 192.168.1.50:41169 connect + install + home + photos
#
# Không cần Homebrew: chưa có adb thì script tự tải Android platform-tools chính chủ của Google
# vào ~/.tv-home/platform-tools. Muốn chỉ định thiết bị: export ANDROID_SERIAL=IP:cổng
set -e
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

PKG="dev.tvdash.app"
HOME_ACT="$PKG/.MainActivity"
SERVICE="$PKG/.HomeKeyService"
STATE_DIR="$HOME/.tv-home"
mkdir -p "$STATE_DIR"
TARGET_FILE="$STATE_DIR/tv_target"          # IP:cổng lần kết nối gần nhất
DISABLED_FILE="$STATE_DIR/disabled_packages.txt"
PHOTO_DIR_TV="/sdcard/Android/data/$PKG/files/photos"

say()  { printf "\n\033[1m%s\033[0m\n" "$*"; }
die()  { printf "\033[31m%s\033[0m\n" "$*" >&2; exit 1; }

# ---------- adb: dùng bản có sẵn, nếu không có thì tự tải ----------
ADB=""
ensure_adb() {
  [ -n "$ADB" ] && return
  if type -P adb >/dev/null; then ADB="$(type -P adb)"; return; fi
  if [ -x "$STATE_DIR/platform-tools/adb" ]; then ADB="$STATE_DIR/platform-tools/adb"; return; fi
  local os=darwin
  [ "$(uname)" = "Linux" ] && os=linux
  say "Chưa có adb, tải Android platform-tools từ Google (khoảng 15 MB)…"
  curl -fL --progress-bar -o "$STATE_DIR/platform-tools.zip" \
    "https://dl.google.com/android/repository/platform-tools-latest-$os.zip" || die "Không tải được platform-tools. Kiểm tra mạng rồi chạy lại."
  rm -rf "$STATE_DIR/platform-tools"
  unzip -q -o "$STATE_DIR/platform-tools.zip" -d "$STATE_DIR" && rm -f "$STATE_DIR/platform-tools.zip"
  xattr -dr com.apple.quarantine "$STATE_DIR/platform-tools" 2>/dev/null || true
  ADB="$STATE_DIR/platform-tools/adb"
  [ -x "$ADB" ] || die "Giải nén platform-tools không thành công."
  echo "Đã cài adb vào $ADB"
}
adb() { ensure_adb; "$ADB" "$@"; }

# ---------- chọn đúng TV khi adb thấy nhiều thiết bị ----------
# Sau khi ghép đôi (pair), adb thường thấy cùng một TV hai lần: "IP:cổng" và
# "adb-…._adb-tls-connect._tcp". Mọi lệnh đều gọi adb -s <một thiết bị> để không bị lỗi
# "more than one device".
devices_ok() { adb devices | tr -d '\r' | awk 'NR>1 && $2=="device" {print $1}'; }
state_of() { adb devices | tr -d '\r' | awk -v s="$1" '$1==s {print $2}'; }

SERIAL=""
serial() {
  [ -n "$SERIAL" ] && { echo "$SERIAL"; return; }
  if [ -n "$ANDROID_SERIAL" ]; then SERIAL="$ANDROID_SERIAL"; echo "$SERIAL"; return; fi
  local saved; saved="$(cat "$TARGET_FILE" 2>/dev/null)"
  if [ -n "$saved" ]; then
    [ "$(state_of "$saved")" = "device" ] || adb connect "$saved" >/dev/null 2>&1 || true
    if [ "$(state_of "$saved")" = "device" ]; then SERIAL="$saved"; echo "$SERIAL"; return; fi
  fi
  local list n
  list="$(devices_ok)"; n=$(printf "%s" "$list" | grep -c . || true)
  if [ "$n" -ge 1 ]; then
    # cùng một TV có thể hiện 2 lần; ưu tiên dòng IP:cổng
    SERIAL="$(printf "%s\n" "$list" | grep -m1 -E '^[0-9.]+:[0-9]+$' || printf "%s\n" "$list" | head -1)"
    [ "$n" -gt 2 ] && echo "Có $n thiết bị, dùng $SERIAL (đổi bằng: export ANDROID_SERIAL=…)" >&2
    echo "$SERIAL"; return
  fi
  die "Chưa kết nối được TV. Trên TV mở Tùy chọn nhà phát triển → Gỡ lỗi không dây, rồi chạy:
  ./scripts/tv_setup.sh connect <IP:cổng hiện trên TV>
(Cổng đổi mỗi lần TV khởi động lại hoặc tắt/bật Gỡ lỗi không dây.)"
}
A() { local s; s="$(serial)" || exit 1; adb -s "$s" "$@"; }
sh_() { A shell "$@" | tr -d '\r'; }

cmd_pair() {
  [ -z "$1" ] || [ -z "$2" ] && die "Cách dùng: ./scripts/tv_setup.sh pair <IP:cổng ghép đôi> <mã 6 số>
Trên TV: Tùy chọn nhà phát triển → Gỡ lỗi không dây → Ghép nối thiết bị bằng mã ghép nối.
(Cổng ghép đôi khác cổng kết nối hiện ở màn hình Gỡ lỗi không dây.)"
  say "Ghép đôi với $1 …"
  adb pair "$1" "$2" || die "Ghép đôi không được. Mã và cổng ghép đôi chỉ dùng được khi bảng mã còn mở trên TV."
  echo "Xong. Giờ chạy: ./scripts/tv_setup.sh connect <IP:cổng hiện ở màn hình Gỡ lỗi không dây>"
}

cmd_connect() {
  local t="${1:-$(cat "$TARGET_FILE" 2>/dev/null)}"
  [ -z "$t" ] && die "Cách dùng: ./scripts/tv_setup.sh connect <IP:cổng>  (xem trong Gỡ lỗi không dây trên TV; TV cũ dùng IP, cổng 5555)"
  [[ "$t" == *:* ]] || t="$t:5555"
  say "Kết nối $t …"
  local out; out="$(adb connect "$t" 2>&1 | tr -d '\r')"; echo "$out"
  echo "$out" | grep -qiE "connected|already" || die "Không kết nối được. Kiểm tra: TV và Mac cùng Wi-Fi, IP:cổng đúng như trên TV (cổng đổi sau khi TV khởi động lại). Lần đầu với Android 11+ cần chạy 'pair' trước."
  for _ in 1 2 3 4 5; do
    [ "$(state_of "$t")" = "device" ] && break
    sleep 1
  done
  case "$(state_of "$t")" in
    device)
      echo "$t" > "$TARGET_FILE"; SERIAL="$t"
      echo "Đã kết nối: $(sh_ getprop ro.product.model) · Android $(sh_ getprop ro.build.version.release)" ;;
    unauthorized)
      die "TV đang hỏi 'Cho phép gỡ lỗi?'. Chọn 'Luôn cho phép từ máy tính này' trên TV rồi chạy lại lệnh." ;;
    *)
      adb devices
      die "adb báo trạng thái '$(state_of "$t")' cho $t. Tắt/bật lại Gỡ lỗi không dây trên TV rồi thử lại." ;;
  esac
}

cmd_install() {
  local apk="$1"
  if [ -z "$apk" ]; then
    rm -rf "$STATE_DIR/apk" && mkdir -p "$STATE_DIR/apk"
    apk="$STATE_DIR/apk/tv-home.apk"
    local slug
    slug="$(git config --get remote.origin.url 2>/dev/null | sed -E 's#(\.git)?$##; s#.*github\.com[:/]##')"
    [ -z "$slug" ] && slug="nguyenanhdungcontact/tv-dashboard"
    say "Tải APK mới nhất từ GitHub ($slug)…"
    if ! curl -fL --progress-bar -o "$apk" "https://github.com/$slug/releases/download/tv-home-apk/tv-home.apk"; then
      command -v gh >/dev/null || die "Chưa tải được APK. Mở https://github.com/$slug/releases, tải tv-home.apk rồi chạy: ./scripts/tv_setup.sh install đường/dẫn/tv-home.apk"
      echo "Chưa có bản phát hành, thử tải từ GitHub Actions bằng gh…"
      local run
      run=$(gh run list --workflow build-apk.yml --status success --limit 1 --json databaseId -q '.[0].databaseId')
      [ -z "$run" ] && die "Chưa có bản build thành công nào."
      gh run download "$run" -n tv-dashboard-apk -D "$STATE_DIR/apk"
      apk="$STATE_DIR/apk/app-debug.apk"
    fi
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
  say "Thu nhỏ ảnh về 3840px (4K)…"
  local n=0
  # tên mới mỗi lần chép (theo giờ), để TV không hiện lại ảnh cũ đã lưu tạm
  local stamp; stamp="$(date +%Y%m%d%H%M%S)"
  while IFS= read -r -d '' f; do
    n=$((n + 1))
    local out; out="$tmp/$stamp-$(printf '%04d' $n).jpg"
    if command -v sips >/dev/null; then
      sips -s format jpeg -s formatOptions 92 -Z 3840 "$f" --out "$out" >/dev/null 2>&1 || cp "$f" "$out"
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
  true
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
  pair)    cmd_pair "$2" "$3" ;;
  connect) cmd_connect "$2" ;;
  install) cmd_install "$2" ;;
  home)    cmd_home ;;
  photos)  shift; cmd_photos "$*" ;;
  debloat) cmd_debloat ;;
  status)  cmd_status ;;
  restore) cmd_restore ;;
  all)     cmd_connect "$2"; cmd_install; cmd_home; cmd_photos ;;
  *) sed -n '2,18p' "$0" ;;
esac
