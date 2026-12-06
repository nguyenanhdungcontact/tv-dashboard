#!/bin/bash
# Kéo bản mới nhất từ GitHub (rebase) rồi đẩy commit của mình lên.
# Mac và GitHub Actions cùng ghi dữ liệu video trong một ngày nên hay đụng nhau ở
# video/state.json, docs/video-data/catalog.json...: các file JSON đó được gộp tự động
# (scripts/merge_json.py, không mất dữ liệu của bên nào). Xung đột ở file khác thì huỷ rebase
# cho sạch, không để kho kẹt giữa chừng, và báo lỗi.
#
#   scripts/git_sync.sh              kéo về rồi đẩy lên
#   scripts/git_sync.sh --pull-only  chỉ kéo về
cd "$(dirname "$0")/.." || exit 1
PY="${PYTHON:-python3}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

in_rebase() { [ -d "$(git rev-parse --git-path rebase-merge)" ] || [ -d "$(git rev-parse --git-path rebase-apply)" ]; }

resolve() {
  local guard=0 files f
  while in_rebase; do
    guard=$((guard + 1)); [ $guard -gt 50 ] && return 1
    files="$(git diff --name-only --diff-filter=U)"
    for f in $files; do
      case "$f" in
        video/state.json|docs/video-data/*.json|docs/video-data/*/index.json) ;;
        *) echo "Xung đột ở $f, không tự gộp được."; return 1 ;;
      esac
      git show ":2:$f" > "$TMP/a.json" 2>/dev/null || return 1
      git show ":3:$f" > "$TMP/b.json" 2>/dev/null || return 1
      "$PY" scripts/merge_json.py "$TMP/a.json" "$TMP/b.json" > "$TMP/out.json" || return 1
      cp "$TMP/out.json" "$f" && git add "$f" || return 1
      echo "Đã tự gộp $f"
    done
    # commit trở nên rỗng sau khi gộp thì bỏ qua nó
    GIT_EDITOR=true git rebase --continue >/dev/null 2>&1 || GIT_EDITOR=true git rebase --skip >/dev/null 2>&1 || true
  done
  return 0
}

if in_rebase; then
  echo "Có lần rebase còn dở từ trước, huỷ để làm lại cho sạch."
  git rebase --abort || exit 1
fi

for i in 1 2 3 4; do
  if git pull --quiet --rebase --autostash 2>/dev/null || resolve; then
    [ "$1" = "--pull-only" ] && exit 0
    git push --quiet && exit 0
  else
    in_rebase && git rebase --abort
  fi
  sleep $((5 * i))
done
echo "Chưa đồng bộ được với GitHub, lần chạy sau sẽ thử lại."
exit 1
