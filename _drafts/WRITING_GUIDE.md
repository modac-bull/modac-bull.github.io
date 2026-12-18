# 글 작성 기준

업무에서 겪은 문제를 기술 글로 옮길 때 따르는 기준이다. 기준 글은 `_posts/2026-12-18-업로드-타임아웃은-멈춘-시간으로.md`다. 형식이 헷갈리면 그 글을 본다.

이 파일은 `_drafts/` 안에 있어서 사이트 페이지로는 만들어지지 않는다. Jekyll은 `--drafts`를 주지 않으면 `_drafts/`를 읽지 않는다. 다만 저장소 자체는 GitHub에 공개되므로, 이 파일에도 비공개 정보를 적지 않는다.

## 파일 이름

- `_posts/YYYY-MM-DD-<짧은-한글-제목>.md`. 단어 사이는 `-`로 잇는다. 기존 2023년 글은 공백을 썼다. 주소는 어느 쪽이든 Jekyll이 공백을 `-`로 바꿔 같게 나오지만, 셸에서 다루기 쉽도록 새 글은 `-`를 쓴다.
- 주소는 `/:categories/:title/`이라 파일 이름의 제목 부분이 그대로 주소가 된다. 짧게 쓴다.
- 날짜는 초안 작업일로 둔다. 공개 날짜는 오너가 정해서 파일 이름과 `last_modified_at`을 함께 바꾼다.

## 글머리 템플릿

```yaml
---
title: "<제목>"
excerpt: "<한두 문장 요약. 무엇이 문제였고 무엇을 했는지>"
last_modified_at: 2026-12-18T00:00:00
header:
  teaser: "assets/images/teaser-image1.png"
  overlay_image: /assets/images/teaser-full-width.png
  overlay_filter: 0.1 # same as adding an opacity of 0.5 to a black background
  caption: "instagram. @modacbull"
categories:
  - JS
tags:
  - <소문자 또는 공식 표기 그대로, 3~6개>
toc: true
toc_sticky: true
share: false
related: false
comments: false
---
```

- `excerpt`로 쓴다. 기존 글의 `exerpt`는 오타라 테마가 읽지 않는다.
- 카테고리는 기존 것을 먼저 쓴다(`JS`, `settings`). 새로 만들 때는 오너에게 보고한다.
- 본문 첫 문단은 요약 한두 문장이다. 목록 화면에 미리보기로 나갈 수 있다.

## 구성 틀

1. **증상**: 무엇이 어떻게 실패했는지. 문제가 된 코드를 짧게.
2. **원인**: 왜 그렇게 되는지. 라이브러리 소스나 명세처럼 확인한 근거를 붙인다.
3. **해결**: 새로 짠 예제 코드와, 코드가 하는 일을 번호 목록으로.
4. **측정**: 재현 방법(독자가 따라 할 수 있게)과 결과 표. 확인하지 않은 것은 따로 적는다.
5. **남은 한계**: 이번에 풀지 않은 문제와 이유, 생각한 대안. 해 보지 않은 대안은 해 보지 않았다고 쓴다.
6. **정리**: 글머리표 몇 줄. 다음에 같은 문제를 만났을 때 기억할 것.

제목 단계는 기존 글처럼 `#`을 큰 절로, `##`를 그 아래로 쓴다.

## 비공개 정보 거르기

쓰지 않는다:

- 회사, 서비스, 고객사 이름. 서비스 이름이 들어간 코드 식별자와 패키지 이름도 포함한다.
- 티켓·이슈 번호, 에러 수집 도구의 이슈 ID와 프로젝트 이름.
- 사내 저장소 이름과 경로, 파일 경로, PR 번호, 커밋 해시, 내부 도메인.
- 동료 이름.
- 회사 코드. 같은 원리를 보여 주는 예제를 새로 짠다. 함수 이름도 새로 짓는다.

써도 된다:

- 측정 수치(시간, 크기, 개수), 브라우저와 라이브러리 이름과 동작, 공개 문서 링크.
- 배경은 "채용 관리 서비스" 수준까지만. 없어도 이해되면 뺀다.

다 쓴 뒤 저장소 루트에서 아래를 돌려 걸린 줄을 하나씩 읽는다. `<이름들>` 자리에는 작업 지시와 원천 자료에 나온 회사·서비스 이름(한글과 영문 모두), 패키지 접두사, 사내 경로의 디렉터리 이름, 함수 이름, 티켓 접두사, 동료 이름을 `|`로 이어 넣는다.

```sh
grep -niE '<이름들>|linear\.app|sentry\.io|#[0-9]{2,}|\b[0-9a-f]{7,40}\b' _posts/<새 글>.md
```

일반 단어와 겹치는 이름은 다른 단어 속에서도 걸린다(예: `background`). 걸린 줄을 직접 읽고 판단한다. 커밋 해시 패턴은 색상 코드 같은 것도 걸리니 같은 방식으로 본다.

이 문서도 공개 저장소에 올라간다. 위 `<이름들>`의 실제 값은 이 문서나 글에 적지 않는다.

## 말투

- 한국어 평서문(`~다`)으로 쓴다. 높임말, 과장, 이모지, 감탄은 넣지 않는다.
- 한 문장에 한 가지를 말한다. 맥락 없이 나중에 읽어도 이해되게, "이 문제", "그 서비스"처럼 앞을 가리키는 말 대신 대상을 다시 적는다.
- 확인한 것과 추론한 것을 구분한다. 확인하지 않은 것(실제 운영 환경, 다른 브라우저 등)은 확인하지 않았다고 쓴다. 모르는 수치는 지어내지 않고 "재지 않음"으로 둔다.
- 코드 예제는 실제로 돌려 본 것만 싣는다. 돌려 본 방법과 결과를 본문에 적는다.

## 빌드 확인

```sh
bundle exec jekyll build
```

로컬에 gem이 없으면 시스템 설정을 바꾸지 말고 임시 경로에 설치한다. `Gemfile.lock`의 Jekyll 4.3.2는 Ruby 3.3에서 `undefined method '[]' for nil (NoMethodError)` (logger.rb)로 빌드가 멈춘다. 저장소 파일은 건드리지 말고 임시 Gemfile로 Jekyll 4.3.4 이상을 쓴다.

```sh
mkdir -p /tmp/blog-gemfile
printf 'source "https://rubygems.org"\ngemspec path: "%s"\ngem "jekyll", "~> 4.3.4"\ngem "jekyll-admin", group: :jekyll_plugins\n' "$PWD" > /tmp/blog-gemfile/Gemfile
export BUNDLE_GEMFILE=/tmp/blog-gemfile/Gemfile BUNDLE_PATH=/tmp/blog-bundle
bundle install
bundle exec jekyll build -d /tmp/blog-site
git status --short   # Gemfile.lock이 바뀌었으면 git checkout Gemfile.lock
```

빌드 뒤 `/tmp/blog-site/<카테고리 소문자>/<제목>/index.html`이 생겼는지, 그 안에 `WRITING_GUIDE`가 없는지 본다.

## 브랜치

- 글마다 새 브랜치에 커밋만 한다. push, PR, main 머지는 하지 않는다. main이 곧 공개 배포다.
