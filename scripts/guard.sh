#!/usr/bin/env bash
# 공개되면 안 되는 말(금지어)이 저장소 파일, 파일 경로, PR 제목·본문에 있는지 검사한다.
# 금지어 자체는 출력하지 않는다. 위치(파일:줄)와 목록의 몇 번째 줄 규칙인지만 찍는다.
#
#   scripts/guard.sh          CI용. 규칙은 BLOG_BLOCKLIST, PR이면 PR_TITLE·PR_BODY도 본다. 추적 중인 파일 전체를 본다.
#   scripts/guard.sh --local  pre-commit 훅용. 규칙은 BLOG_BLOCKLIST_FILE 노트의 ```blocklist 블록, 스테이징된 내용을 본다.
#
# 규칙: 한 줄에 하나, 대소문자 무시 정규식(git grep -P). 빈 줄과 # 줄은 건너뛴다.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 1

scope=()
if [ "${1:-}" = --local ]; then
  file=${BLOG_BLOCKLIST_FILE:-}
  [ -r "$file" ] || { echo "guard: BLOG_BLOCKLIST_FILE을 읽을 수 없습니다" >&2; exit 1; }
  rules=$(awk '/^```blocklist/{f=1; next} /^```/{f=0} f' "$file")
  scope=(--cached)
else
  rules=${BLOG_BLOCKLIST:-}
fi

if ! grep -qv -e '^[[:space:]]*$' -e '^#' <<<"$rules"; then
  # 포크에서 온 PR에는 secret이 전달되지 않는다. 규칙 없이 통과시키지 않는다.
  echo "guard: 금지어 규칙이 비어 있습니다 (BLOG_BLOCKLIST secret 확인)" >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git -c core.quotePath=false ls-files ${scope[@]+"${scope[@]}"} > "$tmp/파일-경로-목록"
[ -n "${PR_TITLE:-}" ] && printf '%s\n' "$PR_TITLE" > "$tmp/PR-제목"
[ -n "${PR_BODY:-}" ] && printf '%s\n' "$PR_BODY" > "$tmp/PR-본문"

status=0
n=0
# $1: 규칙, 나머지: git grep 인자. 걸린 위치만 찍는다(내용은 버린다). 걸리거나 오류면 1.
scan() {
  local rule=$1 out rc
  shift
  out=$(git -c core.quotePath=false grep "$@" -n -I -i -P -e "$rule" 2>/dev/null)
  rc=$?
  case $rc in
    0) cut -d: -f1,2 <<<"$out" | sed "s/\$/: 규칙 ${n}번째 줄/"; return 1 ;;
    1) return 0 ;;
    *) echo "guard: 규칙 ${n}번째 줄로 검사하지 못했습니다 (정규식 오류일 수 있음)"; return 1 ;;
  esac
}

while IFS= read -r rule; do
  n=$((n + 1))
  rule=${rule%$'\r'}
  case $rule in '' | '#'*) continue ;; esac
  scan "$rule" ${scope[@]+"${scope[@]}"} || status=1
  (cd "$tmp" && scan "$rule" --no-index) || status=1
done <<<"$rules"

if [ "$status" -ne 0 ]; then
  echo "guard: 금지어가 걸렸습니다. '파일-경로-목록:N'은 git ls-files의 N번째 경로입니다." >&2
  exit 1
fi
echo "guard: 통과 (규칙 ${n}줄)"
