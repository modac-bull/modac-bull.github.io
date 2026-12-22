# modac-blog 기술 블로그

https://modac-bull.github.io

Jekyll과 [Minimal Mistakes](https://github.com/mmistakes/minimal-mistakes) 4.24 테마로 만든 개인 기술 블로그입니다. 테마는 gem이 아니라 저장소에 복사해 두었습니다(`_layouts`, `_includes`, `_sass`, `assets`).

## 구성

- Ruby 3.3, Bundler, Jekyll 4.4 (`Gemfile.lock`)
- 글: `_posts/YYYY-MM-DD-제목.md`
- 페이지: `_pages/` (About, 태그·카테고리·연도별 목록)
- 사이트 설정과 프로필 문구: `_config.yml`
- 상단 메뉴: `_data/navigation.yml`

## 로컬에서 확인하기

```sh
# Gemfile이 있는 경로에서
bundle install
bundle exec jekyll serve
# http://127.0.0.1:4000 에서 확인

# 서버 없이 빌드만 확인
bundle exec jekyll build
```

gem을 저장소 밖에 설치하려면 `BUNDLE_PATH`를 지정합니다. 예: `BUNDLE_PATH=/tmp/blog-bundle bundle install`. 이후 `bundle exec`에도 같은 값을 줍니다.

## 글별 OG 이미지

새 글을 쓰면 SNS 미리보기용 이미지(1200×630, 제목·카테고리)를 만들어 함께 커밋합니다. 로컬 Chrome과 Noto Sans KR 폰트로 렌더합니다.

```sh
node scripts/og-images.mjs          # 이미지가 없는 글만 생성
node scripts/og-images.mjs --force  # 제목을 바꿨을 때 전부 다시 생성
```

결과는 `assets/images/og/<파일명 slug>.png`이고, `_includes/seo.html`이 같은 규칙으로 찾아 `og:image`에 씁니다. 이미지가 없는 글은 `header.overlay_image`가 대신 쓰입니다. 특정 글만 다른 이미지를 쓰려면 front matter에 `header.og_image`를 지정합니다.

## 배포

`main` 브랜치가 그대로 https://modac-bull.github.io 에 배포됩니다.

글은 PR로 올립니다. PR마다 금지어 검사(`scripts/guard.sh`)와 `jekyll build`가 돌고, `main`에 머지되면 같은 금지어 검사를 다시 통과해야 배포됩니다(`.github/workflows/pages.yml`). 금지어 목록은 저장소에 두지 않고 Actions secret `BLOG_BLOCKLIST`에 있습니다.

### 커밋 전 금지어 검사 (선택)

로컬에 금지어 노트가 있으면, 스테이징된 내용을 커밋 전에 같은 규칙으로 검사할 수 있습니다. 노트의 ` ```blocklist ` 블록을 읽습니다.

```sh
hook="$(git rev-parse --git-path hooks)/pre-commit"
cat > "$hook" <<'HOOK'
#!/bin/sh
BLOG_BLOCKLIST_FILE="<금지어 노트 경로>" exec scripts/guard.sh --local
HOOK
chmod +x "$hook"
```
