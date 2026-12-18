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

## 배포

`main` 브랜치가 그대로 https://modac-bull.github.io 에 배포됩니다.
