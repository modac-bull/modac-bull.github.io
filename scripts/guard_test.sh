#!/usr/bin/env bash
# scripts/guard.sh 자체 검사. 임시 저장소에 가짜 금지어를 넣고 걸리는지, 로그에 단어가 안 나오는지 본다.
set -u
guard="$(cd "$(dirname "$0")" && pwd)/guard.sh"
fail=0
check() { # $1: 설명, $2: 기대 종료 코드, 나머지: 실행할 명령
  local name=$1 want=$2 out rc
  shift 2
  out=$("$@" 2>&1)
  rc=$?
  if [ "$rc" -ne "$want" ] || grep -qi 'secretword' <<<"$out"; then
    echo "FAIL $name (rc=$rc, want=$want)"; echo "$out"; fail=1
  else
    echo "ok   $name"
  fi
}

repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
cd "$repo" && git init -q && git config user.email t@t && git config user.name t
printf 'hello\nthis has SecretWord inside\n' > post.md
git add post.md && git commit -qm init

rules=$'# 주석\nsecretword\nnothing-here'
check "본문 금지어는 실패" 1 env BLOG_BLOCKLIST="$rules" "$guard"
[ "$(env BLOG_BLOCKLIST="$rules" "$guard" 2>/dev/null)" = "post.md:2: 규칙 2번째 줄" ] || { echo "FAIL 위치 출력 형식"; fail=1; }
check "규칙이 비면 실패" 1 env BLOG_BLOCKLIST=$'# 주석만\n' "$guard"
check "secret이 없으면 실패" 1 env -u BLOG_BLOCKLIST "$guard"
check "정규식 오류는 실패" 1 env BLOG_BLOCKLIST='secretword(' "$guard"
check "안 걸리면 통과" 0 env BLOG_BLOCKLIST='nothing-here' "$guard"
check "PR 본문 금지어는 실패" 1 env BLOG_BLOCKLIST='other' PR_BODY='x other y' "$guard"
check "PR 제목 금지어는 실패" 1 env BLOG_BLOCKLIST='other' PR_TITLE='other' "$guard"
check "\\s·\\b 규칙" 1 env BLOG_BLOCKLIST='\bthis\s?has\b' "$guard"
git mv post.md flagged-post.md && git commit -qm rename
check "파일 경로 금지어는 실패" 1 env BLOG_BLOCKLIST='flagged-post' "$guard"

note="$repo/note.md"
printf '# 노트\n```blocklist\nstaged-word\n```\n' > "$note"
check "--local: 커밋된 내용은 안 걸리면 통과" 0 env BLOG_BLOCKLIST_FILE="$note" "$guard" --local
echo 'staged-word' >> flagged-post.md && git add flagged-post.md
check "--local: 스테이징된 금지어는 실패" 1 env BLOG_BLOCKLIST_FILE="$note" "$guard" --local
check "--local: 노트가 없으면 실패" 1 env BLOG_BLOCKLIST_FILE="$repo/none.md" "$guard" --local

exit $fail
