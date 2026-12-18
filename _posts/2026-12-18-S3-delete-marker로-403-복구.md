---
title: "S3 버전 관리 덕분에 살린 배포: delete marker로 403 복구하기"
excerpt: "배포 뒤 페이지의 JS 파일이 403으로 막혔다. 권한 문제가 아니라 'aws s3 sync --delete'가 아직 쓰이던 정적 파일을 지운 것이었다. 버전 이력에서 delete marker를 찾아 지워 복구한 과정과, 직접 확인한 것과 추론한 것을 나눠 원인을 판정한 방법."
last_modified_at: 2026-12-18T00:00:00
header:
  teaser: "assets/images/teaser-image1.png"
  overlay_image: /assets/images/teaser-full-width.png
  overlay_filter: 0.1 # same as adding an opacity of 0.5 to a black background
  caption: "instagram. @modacbull"
categories:
  - JS
tags:
  - AWS S3
  - Kubernetes
  - Next.js
  - deploy
  - incident
toc: true
toc_sticky: true
share: false
related: false
comments: false
---

배포한 다음 날, 운영 페이지의 JS 파일 요청이 403으로 막혀 화면이 제대로 뜨지 않는다는 제보를 받았다. 권한을 바꾼 적은 없었다. 원인은 정적 파일을 `aws s3 sync --delete`로 올리는 배포가, 아직 서빙 중인 HTML이 가리키던 파일을 지운 것이었다. 버킷에 버전 관리가 켜져 있어서 delete marker를 지우는 것으로 바로 복구했다. 그 과정과, 원인을 판정할 때 직접 확인한 것과 추론한 것을 나눈 방법을 정리한다.

# 증상

구성은 흔한 모양이다. Next.js 앱을 컨테이너 이미지로 만들어 Kubernetes pod로 띄우고, 빌드 결과 중 정적 파일(`_next/static/` 아래 JS, CSS)은 S3에 올려 CDN으로 내보낸다. 배포 파이프라인은 대략 이 순서로 돈다.

```text
이미지 빌드 → 이미지 저장소에 push (태그 = 커밋 해시 앞부분)
  → aws s3 sync <정적 파일> s3://<버킷> --delete
  → helm upgrade (새 이미지 태그로 Deployment 갱신)
```

제보된 화면에서는 HTML은 잘 왔지만, HTML이 불러오는 `_next/static/<빌드 ID>/...` 아래 파일들이 403 `AccessDenied`로 실패했다.

# 원인 판정

## 403은 "객체 없음"일 수 있다

S3에서 403을 보면 먼저 권한을 의심하게 된다. 하지만 버킷이 비공개이고 요청하는 쪽에 `s3:ListBucket` 권한이 없으면, S3는 없는 객체에 404 대신 403을 돌려준다. [GetObject API 문서](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html)에 적힌 동작이다. 객체가 있는지 없는지를 권한 없는 쪽에 알려 주지 않으려는 것이다. CDN이 버킷을 읽는 권한을 객체 읽기로만 받았다면, 지워진 파일은 403으로 보인다.

그래서 "권한이 바뀌었나"보다 "파일이 아직 있나"를 먼저 봤다. 버킷에 버전 관리가 켜져 있었으므로 버전 이력을 보면 된다.

```sh
aws s3api list-object-versions --bucket <버킷> --prefix _next/static/<옛 빌드 ID>/
```

예상대로 파일의 최신 버전이 delete marker였다. 버전 관리가 켜진 버킷에서 객체를 지우면 실제 데이터는 남고, 그 위에 "지워졌다"는 표시(delete marker)가 최신 버전으로 얹힌다. 최신 버전이 delete marker인 객체는 없는 객체처럼 보인다.

## 누가 지웠나: marker 시각과 빌드 로그를 맞춘다

delete marker에는 생긴 시각이 있다. 그 시각을 배포 빌드 로그와 맞춰 보니, 전날 배포 때 `aws s3 sync --delete`가 찍은 `delete:` 줄들과 시각이 같았고 개수도 같았다. `--delete`는 로컬에 없는 파일을 버킷에서 지우는 옵션이다. 새 빌드 결과에는 옛 빌드 ID 폴더가 없으니, 옛 폴더가 통째로 지워졌다.

여기까지는 이상하지 않다. 배포가 끝나면 pod도 새 빌드로 바뀌어 새 빌드 ID의 파일을 가리켜야 한다. 그런데 pod는 옛 빌드의 HTML을 그대로 내보내고 있었다.

## pod는 왜 옛 빌드에 머물렀나

빌드 로그를 끝까지 읽어 보니, 전날 배포는 새 커밋이 아니라 이미 배포된 커밋을 다시 빌드한 것이었다. 두 번의 배포에서 이미지 태그가 같았고, `kubectl rollout status`는 바로 끝났다.

Kubernetes Deployment는 pod 템플릿(`.spec.template`)이 바뀔 때만 새로 롤아웃한다([Deployment 문서](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/#updating-a-deployment)). 이미지 태그가 같으면 템플릿이 그대로이므로, `helm upgrade`가 성공해도 pod는 교체되지 않는다. 옛 pod는 옛 빌드 ID를 가리키는 HTML을 계속 내보낸다.

그런데 정적 파일 쪽은 달랐다. 같은 커밋을 다시 빌드했는데도 빌드 ID가 바뀌었다. 빌드 ID를 git 커밋으로 만들도록 설정해 두었는데, 이미지 빌드 안에서 git 정보 없이 빈 저장소를 만들고 커밋을 새로 찍고 있어서 빌드할 때마다 값이 달라졌다. 결과적으로 두 저장소가 서로 다른 열쇠로 갈라졌다.

```text
                       정적 파일(S3)           pod(이미지)
버전을 가르는 열쇠        빌드 ID                 이미지 태그
같은 커밋을 다시 빌드      새 ID로 바뀜, 옛 것 지움     태그 같음, 교체 안 됨
```

S3는 새 빌드로, pod는 옛 빌드로 남았고, 옛 HTML이 가리키는 파일은 `--delete`로 사라졌다.

## 판정의 근거 수준

원인을 이렇게 하나씩 확정하기 전에, 틀린 말도 몇 번 했다. 나중에 보니 근거의 종류를 섞어 말한 것이 문제였다. 판정마다 근거가 무엇이었는지 나눠 적으면 이렇다.

| 판정 | 근거 수준 |
|---|---|
| 403은 객체가 없어서다 | 직접 확인. 응답 본문이 `AccessDenied`, 버전 이력의 최신이 delete marker |
| `sync --delete`가 지웠다 | 직접 확인. marker 시각과 개수가 빌드 로그의 `delete:` 줄과 같음 |
| pod가 옛 빌드에 머물렀다 | 직접 확인. 두 배포의 이미지 태그가 같고, 롤아웃이 바로 끝남 |
| 빌드 ID가 매번 바뀐다 | 코드로 확인. 이미지 빌드 설정에서 커밋을 새로 찍음 |
| 처음 한 말: "전날 배포가 실패했거나 롤백됐다" | **틀린 추론.** 로그를 열기 전에 원인 후보를 단정했다. 배포는 성공했고, 롤아웃이 없었을 뿐이다 |
| 처음 한 말: "빌드 프로젝트 목록에 해당 앱이 없다" | **도구 오류를 부재로 읽음.** 아래에 따로 적었다 |

두 번째 틀린 말은 명령 하나 때문이었다. 빌드 프로젝트 목록을 `grep`으로 거르면서 에러 출력까지 파이프로 넘겼는데, 리전 설정이 빠져 있어 명령이 실패했다. 에러 문구에는 찾던 단어가 없으니 `grep`이 그것까지 걸러 버렸고, 화면에는 아무것도 나오지 않았다. 리전을 요구하는 아무 명령으로나, 리전을 비운 채 같은 모양을 만들어 보면 이렇다(AWS CLI 2.28).

```sh
$ aws ec2 describe-instances 2>&1 | grep -i web-app; echo "exit: ${PIPESTATUS[*]}"
exit: 253 1
```

`aws`는 253으로 실패했는데 화면에는 빈 줄만 남는다. 빈 출력이나 0건은 "없다"가 아니라 "명령이 실패했다"일 수 있다. 에러를 `2>&1 | grep`으로 걸러 버리지 않는 것이 맞다.

# 해결: delete marker를 지운다

복구 수단은 세 가지를 놓고 비교했다.

1. delete marker 삭제
2. pod 다시 띄우기(`kubectl rollout restart`)
3. 새 커밋을 만들어 다시 배포

delete marker를 지우는 쪽을 골랐다. 이유는 세 가지다. 지우는 즉시 옛 파일이 다시 최신 버전이 되어 바로 복구된다. 잘못 지웠더라도 데이터를 새로 쓰는 것이 아니라 이력을 되돌리는 것이라 다시 되돌릴 수 있다. 가진 권한 안에서 할 수 있다.

"같은 커밋을 그냥 다시 빌드하면 되지 않나"라는 질문도 받았다. 위에서 본 대로 태그가 같으면 pod는 바뀌지 않고, 정적 파일은 또 새 빌드 ID로 바뀌면서 옛 것이 지워진다. 같은 일이 반복될 뿐이다.

지울 marker를 고를 때는 범위를 좁혔다. 같은 경로에는 그전 배포들이 남긴 marker도 많았는데, 그것들은 정상적인 정리였을 수 있다. 문제의 sync가 돈 시각에 생긴 marker만 골랐고, 지우기 전에 그 목록을 빌드 로그의 `delete:` 줄과 하나씩 맞췄다.

```sh
# 지금 최신인 delete marker 중, 문제의 sync 시각에 생긴 것만 고른다.
aws s3api list-object-versions --bucket "$BUCKET" --prefix "$PREFIX" \
  --query "DeleteMarkers[?IsLatest && starts_with(LastModified, '$SINCE')].[Key, VersionId]" \
  --output text > markers.tsv

# markers.tsv를 sync 로그의 delete: 줄과 대조한 뒤에 지운다.
while IFS=$'\t' read -r key vid; do
  aws s3api delete-object --bucket "$BUCKET" --key "$key" --version-id "$vid"
done < markers.tsv
```

하는 일은 세 가지다.

1. **최신인 delete marker만 고른다.** `IsLatest`가 거짓인 marker는 이미 그 위에 새 버전이 있어서 지워도 의미가 없다.
2. **시각으로 범위를 좁힌다.** `LastModified`가 문제의 sync 시각으로 시작하는 것만 남긴다. 다른 배포가 남긴 marker는 건드리지 않는다.
3. **버전 ID를 지정해 지운다.** `--version-id` 없이 `delete-object`를 부르면 marker가 하나 더 얹힐 뿐이다. marker 자신의 버전 ID를 주어야 marker가 사라지고 그 아래 버전이 최신이 된다.

# 측정

## 재현 방법

실제 버킷 대신, 로컬에서 S3 API를 흉내 내는 [moto](https://github.com/getmoto/moto) 서버를 띄워 같은 일을 다시 해 봤다. AWS CLI 2.28이 로컬 서버로만 가도록 엔드포인트와 가짜 자격 증명을 환경 변수로 주었다.

```sh
uvx --from 'moto[server]' moto_server -p 5055 &

export AWS_ENDPOINT_URL=http://127.0.0.1:5055 AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test \
       AWS_DEFAULT_REGION=us-east-1 AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null
B=static-demo

aws s3api create-bucket --bucket $B
aws s3api put-bucket-versioning --bucket $B --versioning-configuration Status=Enabled

# 첫 빌드: 빌드 ID aaa
mkdir -p out/_next/static/aaa/chunks
echo 'console.log("build aaa")' > out/_next/static/aaa/chunks/main.js
echo '{}' > out/_next/static/aaa/_buildManifest.js
aws s3 sync out s3://$B --delete

# 같은 커밋을 다시 빌드: 빌드 ID만 bbb로 바뀜
rm -rf out && mkdir -p out/_next/static/bbb/chunks
echo 'console.log("build bbb")' > out/_next/static/bbb/chunks/main.js
echo '{}' > out/_next/static/bbb/_buildManifest.js
aws s3 sync out s3://$B --delete

aws s3api head-object --bucket $B --key _next/static/aaa/chunks/main.js
aws s3api list-object-versions --bucket $B --prefix _next/static/aaa/ \
  --query '{Versions: Versions[].[Key, IsLatest], DeleteMarkers: DeleteMarkers[].[Key, IsLatest, LastModified]}'
```

## 결과

두 번째 sync는 새 파일을 올리기 전에 `delete:` 두 줄을 찍었다.

```text
delete: s3://static-demo/_next/static/aaa/_buildManifest.js
delete: s3://static-demo/_next/static/aaa/chunks/main.js
upload: out/_next/static/bbb/_buildManifest.js to s3://static-demo/_next/static/bbb/_buildManifest.js
upload: out/_next/static/bbb/chunks/main.js to s3://static-demo/_next/static/bbb/chunks/main.js
```

옛 HTML이 가리키는 파일은 없는 객체가 됐고, 버전 이력에는 데이터 버전과 그 위의 delete marker가 함께 남았다.

| 단계 | 결과 |
|---|---|
| 두 번째 sync 뒤 `aaa/chunks/main.js` 조회 | 404 Not Found |
| 버전 이력의 데이터 버전 | 2개, 둘 다 `IsLatest: false` |
| 버전 이력의 delete marker | 2개, 둘 다 `IsLatest: true`, 시각은 두 번째 sync 시각 |
| 위 복구 스크립트로 marker 2개 삭제 뒤 조회 | 25바이트, 내용 `console.log("build aaa")` |

로컬 서버는 403이 아니라 404를 돌려줬다. 가짜 자격 증명에 모든 권한이 있어서다. 비공개 버킷에서 `s3:ListBucket` 없이 읽으면 403이 된다는 부분은 위의 AWS 문서를 근거로 한 것이고, 이 재현으로 확인한 것은 아니다.

## 확인하지 않은 것

- 재현은 moto로만 했다. 실제 S3에서 다시 해 보지 않았다. 실제 복구 때 쓴 명령은 같은 모양이었다.
- `--delete` 없이 배포했을 때 이 문제가 정말 사라지는지는 확인하지 않았다. 아래 "남은 한계"에 적은 대로 이 부분은 인프라 쪽에 넘겼다.

# 남은 한계

## 근본 원인은 두 저장소를 따로 관리하는 것이다

정적 파일은 빌드 ID로, pod는 이미지 태그로 버전이 갈리는데, 둘이 1:1로 묶여 있지 않다. 그 상태에서 한쪽만 지우는 방식으로 바꾸면 이번처럼 갈라진다. 인프라 쪽에는 두 가지를 요청했다.

- 정적 파일 배포에서 `--delete`를 뺀다. 옛 파일 정리는 배포와 떼어서 한다.
- 빌드마다 고유한 이미지 태그를 쓴다. 같은 커밋을 다시 빌드해도 태그가 달라지면 pod가 교체된다.

옛 파일 정리를 S3 수명 주기 규칙(일정 기간이 지난 객체 삭제)에 맡기는 방법도 생각했지만, 해 보지 않았다.

## 앱 쪽 방어선은 검증하지 못했다

앱 쪽에서도 막을 수 있다. 이미지 빌드 안에서 커밋을 새로 찍는 대신, 실제 커밋 해시를 빌드 인자로 받아 빌드 ID로 쓰면 같은 커밋을 다시 빌드해도 빌드 ID가 같다. 그러면 `--delete`가 서빙 중인 폴더를 지우지 않는다.

다만 빌드 ID만 같아지고 파일 내용의 해시까지 같아지는지는 확인하지 못했다. 이번에 이름이 바뀐 파일 중에 진입점 청크가 섞여 있었는데, 빌드마다 달라지는 값(에러 수집 도구의 release 값으로 추정한다)이 번들에 들어갔을 가능성이 있다. 이 가설은 확인도 기각도 하지 못했다. 같은 커밋을 두 번 빌드해 정적 파일의 해시를 비교하면 판정할 수 있다.

## 롤링 배포 중에도 짧은 403 창이 있었을 수 있다

`--delete`는 같은 커밋 재빌드가 없어도 문제다. 새 커밋을 정상 배포하더라도, sync가 먼저 옛 파일을 지우고 그 뒤 롤링 업데이트가 끝날 때까지 옛 pod가 몇십 초 남는다. 그동안 옛 pod의 HTML은 지워진 파일을 가리킨다. 그래서 배포 때마다 짧게 403이 났을 가능성이 높다고 본다. 확인하지는 않았다.

## 실패가 조용했다

빌드는 성공으로 끝났고 `rollout status`도 성공이었다. 파이프라인 어디에도 "지금 서빙 중인 빌드 ID의 파일이 S3에 있는가"를 확인하는 단계가 없었다. 배포 뒤에 서빙 중인 HTML을 받아 거기 적힌 정적 파일 하나를 실제로 요청해 보는 검사를 넣으면 같은 일을 배포 직후에 알 수 있다. 이것도 아직 해 보지 않았다.

# 정리

- 비공개 S3 버킷의 403은 권한 문제가 아니라 "객체 없음"일 수 있다. 버전 이력부터 본다.
- 버전 관리가 켜진 버킷에서 지운 파일은 delete marker를 지우면 돌아온다. marker 자신의 버전 ID로 지운다.
- 지울 marker는 시각으로 좁히고, 지우기 전에 배포 로그와 하나씩 맞춘다.
- `sync --delete`는 아직 쓰이는 파일을 지울 수 있다. 정적 파일과 pod의 버전이 1:1로 묶여 있지 않으면 특히 위험하다.
- 이미지 태그가 같으면 Deployment는 롤아웃하지 않는다. 배포 성공과 pod 교체는 다르다.
- 원인을 말할 때 직접 확인한 것, 코드로 확인한 것, 추론한 것을 나눈다. 로그를 열 수 있으면 열어 보고 말한다.
- 빈 출력은 "없음"이 아니라 "명령 실패"일 수 있다. 에러를 `grep`으로 걸러 버리지 않는다.
