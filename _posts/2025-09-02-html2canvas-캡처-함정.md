---
title: "html2canvas로 화면을 캡처할 때 만난 함정들"
excerpt: "화면 일부를 html2canvas로 캡처해 PDF로 내보내면서 만난 문제를 모았다. color-mix() 에러, 투명도, object-fit 무시, 다른 출처 이미지의 CORS는 작은 페이지로 다시 재현해 원인과 우회 방법을 확인했다. 여러 페이지 잘림과 첫 진입 때만 캡처가 안 되던 문제는 원인을 모른 채 남았다."
last_modified_at: 2026-12-18T00:00:00
header:
  teaser: "assets/images/teaser-image1.png"
  overlay_image: /assets/images/teaser-full-width.png
  overlay_filter: 0.1 # same as adding an opacity of 0.5 to a black background
  caption: "instagram. @modacbull"
categories:
  - JS
tags:
  - html2canvas
  - canvas
  - CORS
  - CSS
  - PDF
toc: true
toc_sticky: true
share: false
related: false
comments: false
---

화면 일부를 html2canvas로 캡처해 PDF로 내보내는 기능을 만들고 고치면서 만난 문제를 모았다. 화면에서는 멀쩡한데 캡처에서만 깨지는 것들이다. 재현할 수 있는 것은 작은 페이지로 다시 확인했고, 원인을 찾지 못한 것은 찾지 못했다고 적는다.

# 들어가며

## 다루는 것

Next.js 앱에서 화면 일부를 html2canvas로 그려 PDF로 내보내는 기능이었다. 2025년 1월에 처음 만들었고, 8월에 같은 기능에서 캡처 버그를 여러 번 고쳤다. 9월 초에도 PDF에 들어가는 이미지의 캡처 문제를 고쳐 테스트했는데, 그때 무엇을 고쳤는지는 기록에 남아 있지 않다.

함정마다 증상, 원인(아는 만큼), 우회 방법 순서로 쓴다.

1. `color-mix()`를 쓴 요소가 있으면 캡처가 에러로 멈춘다
2. 캡처 영역에서는 투명도를 hex 알파로 넣는다
3. `object-fit`이 캡처에 적용되지 않는다
4. 다른 출처 이미지가 캡처에서 빠진다
5. 원인을 모르고 남은 것: 여러 페이지로 나눌 때 내용 잘림, 첫 진입 때만 캡처가 안 되는 문제

## 확인한 방법

예제는 이 글을 위해 새로 짰다. 저장소 밖 임시 폴더에 정적 서버 세 개(페이지 출처, CORS 헤더를 주는 다른 출처, CORS 헤더가 없는 다른 출처)를 띄우고, Playwright로 headless Chromium에서 html2canvas를 돌렸다. 결과 캔버스에서 특정 좌표의 픽셀 색을 `getImageData`로 읽어 무엇이 그려졌는지 판단했다. 화면 쪽 값이 필요할 때는 같은 좌표를 Playwright 스크린샷으로 찍어 비교했다.

| 항목 | 버전 |
|---|---|
| html2canvas | 1.4.1 |
| Playwright | 1.66.1 (Chromium 161) |
| Node | 26.12.0 |

업무 당시 쓴 html2canvas와 브라우저 버전은 기록에 없다. Firefox와 Safari에서는 확인하지 않았다.

이미지가 잘렸는지 늘어났는지 구분하려고, 가로 200px·세로 100px에 빨강·초록·파랑·노랑 띠가 50px씩 있는 PNG를 썼다.

# 1. color-mix()를 쓴 요소가 있으면 에러

## 증상

캡처할 영역 안에 `color-mix()`로 색을 정한 요소가 하나라도 있으면 html2canvas가 캔버스를 만들지 못하고 에러를 던진다. 처음 기능을 만들 때 기록에 "일부 CSS 속성을 캡처하지 못한다. `color-mix()`를 쓴 요소가 있으면 에러"라고 남겼다.

다시 재현해 보니 에러 메시지에 `color-mix`가 아니라 `color`가 나온다.

```html
<div id="card">
  <span style="color: color-mix(in srgb, #333 70%, transparent)">text</span>
</div>
<script>
  html2canvas(document.getElementById('card'));
  // Error: Attempting to parse an unsupported color function "color"
</script>
```

에러 메시지로 검색할 때 `color-mix`로만 찾으면 놓치기 쉽다.

## 원인

html2canvas는 CSS 원문이 아니라 `getComputedStyle`로 읽은 계산값을 해석한다. Chromium은 `color-mix()`의 계산값을 `color()` 함수로 돌려준다.

| CSS | `getComputedStyle(...).backgroundColor` |
|---|---|
| `color-mix(in srgb, red 50%, white)` | `color(srgb 1 0.5 0.5)` |
| `color-mix(in srgb, #4f46e5 20%, transparent)` | `color(srgb 0.309804 0.27451 0.898039 / 0.2)` |

html2canvas 1.4.1이 해석하는 색 함수는 `rgb`, `rgba`, `hsl`, `hsla` 네 가지뿐이다. 배포 파일(`dist/html2canvas.js`)의 `SUPPORTED_COLOR_FUNCTIONS`에 이 넷만 있고, 목록에 없는 함수를 만나면 위 메시지로 에러를 던진다.

재현에서 확인한 범위는 이렇다.

| 캡처 대상 | 결과 |
|---|---|
| 대상 안 자식 요소에 `color-mix()` | 에러 |
| 대상 밖 다른 요소에만 `color-mix()` | 정상 캡처 |

문서 어딘가에 `color-mix()`가 있다고 다 깨지는 것은 아니고, 캡처하는 영역 안에 있을 때만 깨졌다.

## 우회 방법

캡처 영역 안에서는 `color-mix()`를 쓰지 않고, 계산값이 `rgb()`/`rgba()`로 나오는 색을 쓴다. 섞은 결과가 고정된 색이면 미리 계산한 hex 값으로 바꾸면 된다. 투명도를 내려고 섞었다면 다음 절의 방법을 쓴다.

`color()` 말고 `oklch()`나 `lab()` 같은 다른 색 함수가 같은 에러를 내는지는 확인하지 않았다. 위 목록으로 보면 같은 결과일 것으로 짐작한다.

# 2. 캡처 영역에서는 투명도를 hex 알파로

## 증상과 기록

이 항목은 증상보다 규칙으로 남아 있다. 코드에는 색에 투명도를 입히는 공통 함수가 두 가지 있었고, 메모에는 "PDF 캡처하는 곳에 쓰이는 경우라면, 투명도는 색 뒤에 알파를 hex로 붙이는 함수로 적용하기"라고 적었다. 다른 함수가 투명도를 어떻게 만들었는지, 그 함수로 캡처했을 때 무엇이 깨졌는지는 기록에 없다.

## 원인 (짐작)

투명도를 `color-mix(in srgb, <색> <비율>, transparent)`로 만들었다면 1번과 같은 에러가 난다. 위 표의 두 번째 줄이 바로 그 경우다. 원래 함수가 이렇게 만들었는지는 확인하지 않았다.

반대로 다른 방식은 모두 그려졌다. 빨강 배경에 투명도 0.5를 주고 흰 바탕 위에서 캡처한 결과다.

| 방식 | 계산값 | 캡처한 픽셀 (RGBA) |
|---|---|---|
| `background: #ff000080` | `rgba(255, 0, 0, 0.5)` | `255,127,127,255` |
| `background: rgba(255,0,0,0.5)` | `rgba(255, 0, 0, 0.5)` | `255,127,127,255` |
| `background: red; opacity: 0.5` | | `255,127,127,255` |
| `background: color-mix(in srgb, red 50%, white)` | `color(srgb 1 0.5 0.5)` | 에러 |

8자리 hex는 Chromium이 계산값을 `rgba()`로 바꿔 주기 때문에 html2canvas가 읽을 수 있다.

## 우회 방법

색 뒤에 알파 두 자리를 붙이는 함수를 쓴다.

```js
// '#4f46e5', 0.2 → '#4f46e533'
const withAlpha = (hex, alpha) =>
  hex + Math.round(alpha * 255).toString(16).padStart(2, '0');
```

`#rrggbb` 여섯 자리 입력만 다룬다. `withAlpha('#4f46e5', 0.2)`, `withAlpha('#000000', 0)`, `withAlpha('#ffffff', 1)`이 각각 `#4f46e533`, `#00000000`, `#ffffffff`를 돌려주는 것을 assert로 확인했고, 첫 번째 값을 배경에 넣었을 때 계산값이 `rgba(79, 70, 229, 0.2)`로 나오는 것을 확인했다.

# 3. object-fit이 캡처에 적용되지 않는다

## 증상

`object-fit: cover`로 박스에 맞춰 잘라 보여 주던 이미지가, 캡처에서는 박스 크기로 늘어나 찌그러졌다.

처음 기능을 만들 때는 "`next/image`는 `object-fit`이 캡처에 적용되지 않아 `img` 태그를 써야 한다"고 적었다. 그런데 8월에 다시 같은 증상을 만났을 때는 `object-fit: cover` 자체를 쓸 수 없다는 결론이었고, `background-image`에 `background-size: cover`를 주는 방식으로 바꿨다. 당시 메모에는 "괜찮은 방법인지는 모르겠다"고 덧붙였다.

## 원인

html2canvas 1.4.1에는 `object-fit`을 다루는 코드가 없다. 배포 파일에서 `object-fit`과 `objectFit`을 검색하면 한 번도 나오지 않는다. `<img>`를 그리는 `renderReplacedElement`는 이미지 전체를 콘텐츠 박스 크기에 맞춰 그린다.

```js
// html2canvas 1.4.1 dist/html2canvas.js, renderReplacedElement
this.ctx.drawImage(image, 0, 0, container.intrinsicWidth, container.intrinsicHeight,
                   box.left, box.top, box.width, box.height);
```

원본 비율과 박스 비율이 다르면 늘어나거나 눌린다.

`next/image`도 결국 `<img>`를 그린다. 그래서 재현에서는 `next/image` 대신 평범한 `<img>`를 썼고, 평범한 `<img>`도 똑같이 늘어났다.

```html
<img src="/stripes.png"
     style="display:block; width:100px; height:100px; object-fit:cover">
```

| 렌더링 | (10, 10) 픽셀 | 뜻 |
|---|---|---|
| 브라우저 화면 스크린샷 | 초록 (`0,255,0`) | 가운데 100px(초록·파랑)만 보인다 |
| html2canvas 캡처 | 빨강 (`255,0,0`) | 띠 네 개가 100px 안에 눌려 들어갔다 |

1월 기록의 "`img` 태그를 써야 한다"는 내 재현과 맞지 않는다. 당시 화면이 `object-fit`이 필요 없는 크기였을 수도 있지만, 기록만으로는 알 수 없다.

## 우회 방법

이미지를 배경으로 옮기고 `background-size: cover`를 쓴다. html2canvas는 배경 이미지 크기 계산을 지원한다.

```html
<div role="img" aria-label="상품 사진"
     style="width:100px; height:100px;
            background:url(/stripes.png) center / cover no-repeat"></div>
```

같은 위치의 픽셀이 초록(`0,255,0`)으로 나와, 화면과 같게 가운데가 잘려 그려진 것을 확인했다.

`<img>`를 배경으로 바꾸면 대체 텍스트가 사라진다. 의미 있는 이미지라면 위처럼 `role="img"`와 `aria-label`을 붙인다.

참고한 글:

- [object-fit과 그 대체 방법 - 신현석(Hyeonseok Shin)](https://hyeonseok.com/blog/862)
- [Html2canvas Ignores object-fit for image - Stack Overflow](https://stackoverflow.com/questions/65895497/html2canvas-ignores-object-fit-for-image)
- [Next.js 에서 원하는 부분을 캡쳐하여 다운받기 (html2canvas, html-to-image)](https://velog.io/@rachel28/next-image-html2canvas-html-to-image)

# 4. 다른 출처 이미지가 캡처에서 빠진다

## 증상

8월에 CORS 에러와 함께 이미지가 캡처에서 빠지는 버그를 고쳤다. 기록에 남은 상황은 이렇다.

- `next/image`로 그린 이미지는 문제가 없었다.
- `<img>` 태그로 바꾸자 CORS 문제가 생겼다.
- 그중 S3 서명 URL(pre-signed URL) 이미지는 잘 캡처됐고, 그 밖의 다른 출처 이미지는 캡처되지 않았다.
- 실서버에서도 그런지 확인이 필요하다고 적어 두었다.

같은 시기에 "pre-signed URL 인증 정보 이슈"라는 한 줄도 남아 있는데, 무엇이 문제였는지는 적혀 있지 않다.

## 원인

html2canvas는 화면에 이미 떠 있는 이미지를 쓰지 않고, 이미지 주소를 `new Image()`로 다시 불러와 캔버스에 그린다. 다른 출처 이미지는 옵션에 따라 이렇게 처리한다(1.4.1 소스의 `CacheStorage` 부분).

- 기본값(`useCORS: false`, `allowTaint: false`): 다른 출처 이미지는 불러오지 않고 건너뛴다.
- `useCORS: true`: `crossOrigin = 'anonymous'`로 불러온다. 응답에 `Access-Control-Allow-Origin` 헤더가 없으면 브라우저가 막는다.
- `allowTaint: true`: 그냥 불러와 그린다. 대신 캔버스가 오염되어 픽셀을 읽거나 내보낼 수 없다.

재현 결과다. 페이지와 다른 포트(다른 출처)에서 이미지를 내려주고, `<img>` 영역 (10, 10)의 픽셀을 읽었다.

| 이미지 서버 | 옵션 | 결과 |
|---|---|---|
| CORS 헤더 있음 | 기본값 | 빈칸 (`255,255,255`) |
| CORS 헤더 있음 | `useCORS: true` | 그려짐 (`255,0,0`) |
| CORS 헤더 없음 | `useCORS: true` | 빈칸. 콘솔에 CORS 차단 에러 |
| CORS 헤더 없음 | 기본값 | 빈칸 |
| CORS 헤더 없음 | `allowTaint: true` | `toDataURL()`이 `SecurityError: Tainted canvases may not be exported.` |

PDF로 내보내려면 결국 캔버스를 이미지로 꺼내야 하므로 `allowTaint`는 답이 아니다. 이미지 서버가 CORS 헤더를 주고, `useCORS: true`로 부르는 경우만 제대로 캡처된다.

기록의 상황은 이 표로 설명된다고 짐작한다. 다만 아래 두 가지는 확인하지 않았다.

- S3 서명 URL만 캡처된 것: 그 버킷에 CORS 설정이 있어 응답에 `Access-Control-Allow-Origin`이 붙었을 것이다. 버킷 설정을 확인한 기록은 없다.
- `next/image`에서 문제가 없던 것: `next/image`의 기본 로더는 이미지를 `/_next/image?url=...` 같은 앱 자신의 주소로 내려준다. 그러면 html2canvas 입장에서는 같은 출처 이미지가 된다.

## 우회 방법

- 이미지 서버(버킷)에 CORS 설정을 넣고 html2canvas를 `useCORS: true`로 부른다.
- 이미지 서버를 고칠 수 없으면 같은 출처를 거쳐 내려준다. `next/image`의 기본 로더가 그런 경로다. html2canvas에도 `proxy` 옵션이 있지만 써 보지 않았다.

# 5. 원인을 모르고 남은 것

## 여러 페이지로 나눌 때 내용이 잘린다

처음 기능을 만들 때 "여러 페이지로 출력하면 콘텐츠가 잘린다"고 적었다. 기록에 남은 것은 이 증상 한 줄뿐이다. 어떻게 페이지를 나눴는지, 어디서 잘렸는지, 어떻게 고쳤는지는 남아 있지 않아 이 글에서는 더 쓰지 않는다.

## 첫 진입 때만 캡처가 안 된다

8월에 특정 이미지가 들어간 화면에서, 처음 들어왔을 때만 캡처가 안 되는 문제가 있었다. 그 이미지의 주소는 S3 서명 URL이었다. 당시 메모는 "정확한 원인을 모르겠다"로 끝나고, 해결 기록도 없다.

원인은 지금도 모른다. 다음에 같은 증상을 만나면, 4번에서 본 것처럼 html2canvas가 이미지를 새로 요청한다는 점부터 보려고 한다. 첫 요청과 두 번째 요청에서 응답(CORS 헤더, 캐시)이 달라지는지 네트워크 탭에서 비교하는 것이다. 해 보지 않았고, 이것이 원인이라는 근거도 없다.

# 정리

- html2canvas는 브라우저 렌더링을 복사하지 않고, 계산된 스타일을 읽어 캔버스에 다시 그린다. 지원하지 않는 CSS는 무시되거나 에러가 난다.
- 캡처 영역 안에서는 `color-mix()`를 쓰지 않는다. 에러 메시지에는 `color`로 나온다.
- 투명도는 8자리 hex나 `rgba()`, `opacity`로 넣는다.
- `object-fit`은 적용되지 않는다. 잘라 보여야 하는 이미지는 `background-size: cover`로 바꾼다.
- 다른 출처 이미지는 서버의 CORS 헤더와 `useCORS: true`가 둘 다 있어야 그려진다. `allowTaint`로는 내보낼 수 없다.
- 여러 페이지 잘림과 첫 진입 때만 실패하는 문제는 원인을 모른다.
