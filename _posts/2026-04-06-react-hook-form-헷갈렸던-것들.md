---
title: "react-hook-form에서 헷갈렸던 것 네 가지"
excerpt: "defaultValues와 values 중 무엇을 쓸지, 아무것도 안 고쳤는데 isDirty가 true인 이유, watch() 값을 useMemo에 넣으면 생기는 일, nullable 필드의 dirty 오탐. 업무 메모에 남긴 것을 작은 테스트로 다시 확인해 정리했다."
last_modified_at: 2026-12-18T00:00:00
header:
  teaser: "assets/images/teaser-image1.png"
  overlay_image: /assets/images/teaser-full-width.png
  overlay_filter: 0.1 # same as adding an opacity of 0.5 to a black background
  caption: "instagram. @modacbull"
categories:
  - JS
tags:
  - react-hook-form
  - React
  - isDirty
  - useWatch
  - forms
toc: true
toc_sticky: true
share: false
related: false
comments: false
---

react-hook-form을 쓰면서 여러 번 헷갈렸던 것 네 가지를 정리한다. 업무 메모에는 증상과 짐작이 섞여 있어서, 글에 옮기기 전에 같은 상황을 작은 테스트로 다시 만들어 동작을 확인했다.

# 들어가며

## 다루는 것

1. `defaultValues`와 `values`를 언제 쓰는가
2. 아무것도 고치지 않았는데 `isDirty`가 계속 `true`였던 이유
3. `watch()` 값을 `useMemo` 의존성 배열에 넣으면 처음 계산한 값만 남는 문제
4. 서버에서 `null`로 오는 필드가 만드는 dirty 오탐

메모에는 Quill 같은 비제어 에디터에서 `resetField`를 쓸 때의 문제도 적혀 있었다. 다만 "문제가 있었다"는 한 줄뿐이라 이 글에서는 다루지 않는다.

## 확인한 방법

예제 코드는 모두 이 글을 위해 새로 짰다. 저장소 밖 임시 폴더에서 vitest와 Testing Library로 돌려 보고, 결과를 본문에 적었다.

| 항목 | 버전 |
|---|---|
| react-hook-form | 7.93.0 |
| react, react-dom | 19.3.1 |
| vitest | 5.1.2 (환경: jsdom 31.3.0) |
| @testing-library/react | 16.3.3 |
| Node | 26.12.0 |

동작은 모두 react-hook-form v7 기준이다. 다른 메이저 버전에서는 확인하지 않았다. 테스트는 아래처럼 컴포넌트 안에서 `formState`를 바깥 객체에 적어 두고, 입력 이벤트를 보낸 뒤 그 값을 찍는 방식으로 했다.

```jsx
function Form({ out }) {
  const { register, formState } = useForm({ defaultValues: { title: '' } });
  out.isDirty = formState.isDirty;
  return <input aria-label="title" {...register('title')} />;
}

test('입력했다가 되돌리면 isDirty는 false', () => {
  const out = {};
  render(<Form out={out} />);
  const input = screen.getByLabelText('title');
  fireEvent.input(input, { target: { value: 'a' } });
  fireEvent.input(input, { target: { value: '' } });
  console.log(out.isDirty); // false
});
```

# 1. defaultValues와 values

## 정리한 기준

- 기본값이 정적이면 `defaultValues`로 충분하다.
- 기본값을 서버에서 비동기로 받아 와야 하면 `values`를 쓴다.

[공식 문서](https://react-hook-form.com/docs/useform)에 따르면 `defaultValues`는 첫 렌더에서 캐시된다. 나중에 props가 바뀌어도 폼의 기본값은 그대로이고, 바꾸려면 `reset`을 불러야 한다. `values`는 값이 바뀔 때마다 폼에 반영된다. 메모에는 "`values`는 `reset` API의 values다"라고 적어 두었다.

폼이 어떻게 쓰이는지도 함께 본다. 모달이나 드로어처럼 저장한 뒤 닫혔다가 다시 마운트되는 폼은 `defaultValues`로 충분했다. 새로 만드는 폼도 마찬가지다. 반대로 서버 값을 기본값으로 쓰면서 저장한 뒤에도 같은 페이지에 머무는 폼은, 저장한 값을 새 기본값으로 삼아야 한다. 이때 `values`를 쓰거나 `reset`으로 직접 갱신한다.

## 부분 초기화는 defaultValues만 된다

두 옵션은 일부 필드만 넘길 때 다르게 동작한다.

```jsx
// 기본값을 정해 둔 폼에, 서버 값이 nickname만 담겨 도착한다
const form = useForm({
  defaultValues: { nickname: '', bio: 'hello' },
  values: serverData, // 처음엔 undefined, 나중에 { nickname: 'kim' }
});
```

| 시점 | `getValues()` | `formState.defaultValues` |
|---|---|---|
| `values`가 오기 전 | `{"nickname":"","bio":"hello"}` | |
| `{ nickname: 'kim' }`이 온 뒤 | `{"nickname":"kim"}` | `{"nickname":"kim"}` |

`values`가 도착하자 `bio`가 사라졌다. `values`는 폼 전체를 그 값으로 다시 초기화하기 때문이다. 그래서 `values`에는 필드를 빠짐없이 넣는다. 타입에서도 `values`는 폼 값 전체(`TFieldValues`)이고, `defaultValues`는 일부만 담아도 되는 타입(`DeepPartial`)이다. 서버에 `null`로 저장해야 하는 필드라면 빼지 말고 `null`이라고 적는다.

`defaultValues`는 일부만 넘겨도 된다. `useForm({ defaultValues: { nickname: 'kim' } })`은 `{"nickname":"kim"}`으로 시작하고, 나머지 필드는 등록될 때 값이 정해진다.

## isDirty를 쓸 거면 기본값을 정확히 넣는다

`isDirty`는 현재 값을 기본값과 비교한다. 기본값이 없는 필드는 비교할 대상이 없다.

| 폼 | 입력 후 | 다시 지운 뒤 |
|---|---|---|
| `useForm()` (기본값 없음) | `true` | `true` |
| `useForm({ defaultValues: { title: '' } })` | `true` | `false` |

기본값이 없으면 입력했다가 지워도 `isDirty`가 `true`로 남는다. "저장하지 않은 변경 사항이 있습니다" 같은 이탈 경고를 `isDirty`로 띄운다면, 기본값을 서버 값과 정확히 맞춰 두어야 한다.

반대로 새로 만드는 폼은 대개 `isDirty`가 필요 없었다. 전송 버튼은 `isValid`로 켜고 끄면 됐다. 이 경우에는 기본값을 정확히 맞출 이유가 적고, `values`를 쓸 이유도 없다.

# 2. 아무것도 안 고쳤는데 isDirty가 true

## 증상

설정 화면처럼 여러 필드가 한 폼에 있는 페이지였다. 그중 하나가 변수 문법을 쓰는 텍스트 에디터였다. 저장된 값에는 {% raw %}`{{nickname}}`{% endraw %} 같은 변수가 문자열로 들어 있고, 에디터는 이 변수를 `<span>`으로 바꿔 칩처럼 보여 준다. 저장할 때는 다시 변수 문법으로 되돌린다.

이 페이지에서 사용자가 아무것도 고치지 않았는데 이탈 경고가 떴다. 다른 필드를 바꿨다가 원래대로 돌려 놓아도 `isDirty`가 `true`에서 내려오지 않았다.

## 처음 의심한 것: setValue

에디터 컴포넌트는 처음 마운트될 때 `setValue`로 값을 다시 넣고 있었다. 그래서 처음에는 `setValue`와 `values`를 함께 쓰면서 상태가 어긋나는 것이라고 짐작했다.

`setValue` 대신 `resetField`로 기본값을 넣는 방법도 시도했다. 그런데 이 시도는 다른 문제를 만들었다. 에디터는 지금이 첫 마운트인지 아닌지를 "받은 값과 현재 값이 같은가"로만 판단할 수 있었고, 서버 값을 받아 오는 페이지에서는 그 판단이 맞지 않았다. 결국 다시 렌더될 때마다 `resetField`가 돌면서 기본값을 현재 값으로 덮어썼다.

## resetField를 렌더마다 돌리면

예제로 두 경우를 만들어 확인했다.

```jsx
function Editor({ name, control, resetField }) {
  const { field } = useController({ name, control });
  // (가) 의존성 배열 없이: 렌더할 때마다
  useEffect(() => { resetField(name, { defaultValue: field.value }); });
  // (나) 값이 바뀔 때마다
  useEffect(() => { resetField(name, { defaultValue: field.value }); }, [field.value]);
  return <textarea value={field.value} onChange={field.onChange} />;
}
```

- (가)는 렌더가 끝나지 않았다. `resetField`가 폼 상태를 바꿔 다시 렌더하고, 그 렌더가 다시 `resetField`를 부른다. 테스트에서는 50번째 렌더에서 강제로 멈췄다.
- (나)는 사용자가 값을 바꿔도 `isDirty`가 `false`였다. 바뀐 값이 곧바로 새 기본값이 되기 때문이다. 이탈 경고가 아예 뜨지 않는다.

어느 쪽이든 `resetField`로 마운트 시점의 초기화를 대신할 수는 없었다.

## 진짜 원인: 값을 바꾸는 변환 헬퍼

원인은 `setValue` 자체가 아니라, 변수 문법과 `<span>`을 서로 바꾸는 헬퍼였다. 헬퍼를 거치면서 초기값이 다른 문자열이 됐다. 폼의 기본값은 변수 문법 그대로인데, 마운트 직후 현재 값은 `<span>`으로 바뀐 문자열이다. 두 값이 다르니 `isDirty`가 `true`가 된다.

예제로 다시 만들었다. 에디터가 마운트될 때 변환한 값을 `setValue`로 넣는다.

{% raw %}
```jsx
const toEditorHtml = (s) => s.replace(/\{\{(\w+)\}\}/g, '<span data-var="$1">$1</span>');

function TemplateEditor({ name, control, setValue }) {
  const { field } = useController({ name, control });
  useEffect(() => { setValue(name, toEditorHtml(field.value)); }, []);
  return <textarea value={field.value} onChange={field.onChange} />;
}

function NotificationSettings() {
  const { control, setValue, register, formState } = useForm({
    defaultValues: { greeting: 'Hi {{nickname}}', notify: false },
  });
  return (
    <>
      <TemplateEditor name="greeting" control={control} setValue={setValue} />
      <input type="checkbox" {...register('notify')} />
    </>
  );
}
```
{% endraw %}

| 시점 | `isDirty` | `dirtyFields` |
|---|---|---|
| 마운트 직후 | `false` | `{}` |
| `notify`를 켠 뒤 | `true` | `{"notify":true}` |
| `notify`를 다시 끈 뒤 | `true` | `{"greeting":true}` |

마운트 직후에는 `false`다. `setValue`는 옵션을 주지 않으면 dirty 상태를 바로 갱신하지 않는다. 그런데 사용자가 다른 필드를 건드리면 `isDirty`가 `true`가 되고, 그 필드를 원래대로 돌려도 `true`로 남는다. 이때 `dirtyFields`에는 사용자가 손대지 않은 `greeting`이 올라온다. 메모에 "값을 바꿨다가 기본값으로 되돌려도 isDirty가 true"라고 적었던 증상과 같다.

## isDirty와 dirtyFields

두 값은 보는 범위가 다르다. 공식 문서 기준으로 `isDirty`는 폼 값 전체를 기본값과 깊은 비교한다. `dirtyFields`는 필드별로 사용자가 값을 바꿨는지를 담는다.

위 표가 그 차이를 보여 준다. 두 번째 줄에서 폼 전체로는 `greeting`도 기본값과 다르지만, `dirtyFields`에는 사용자가 직접 바꾼 `notify`만 있다. 세 번째 줄에서는 반대로 `notify`가 빠지고 `greeting`이 올라왔다. 이렇게 `dirtyFields`는 `isDirty`와 다른 시점에 다른 필드를 담는다. `dirtyFields`만 보고 "사용자는 `notify`만 바꿨다"고 판단하면, 코드가 바꿔 놓은 필드를 놓칠 수 있다. 이탈 경고처럼 폼 전체가 기본값과 같은지 알고 싶을 때는 `isDirty`를 보되, 기본값이 정말 초기 상태와 같은지부터 확인한다.

## 해결

업무 기록에는 원인까지만 남아 있다. 아래는 예제에서 확인한 방법이다.

변환을 폼 바깥, 기본값을 만드는 단계로 옮긴다. 서버 데이터를 폼 값으로 바꾸는 함수에서 에디터가 쓸 형태로 미리 바꿔 두면, 기본값과 마운트 직후 값이 같아진다.

{% raw %}
```jsx
useForm({
  defaultValues: { greeting: toEditorHtml('Hi {{nickname}}'), notify: false },
});
```
{% endraw %}

같은 `TemplateEditor`를 그대로 두고 기본값만 이렇게 바꿨다. `notify`를 켰다가 끄면 `isDirty`가 `false`로 돌아왔다. 에디터의 `setValue`가 같은 문자열을 다시 넣기 때문에 비교 결과가 달라지지 않는다. 저장할 때는 반대 방향 헬퍼로 변수 문법으로 되돌린다.

# 3. watch() 값을 useMemo에 넣으면 처음 값만 남는다

## 증상

목록 필드에서 조건에 맞는 항목이 하나라도 있는지 `useMemo`로 계산했다. 항목 값을 바꿔도 결과가 바뀌지 않았다.

```jsx
const tags = watch('tags');
const labels = useMemo(() => tags.map((t) => t.label).join(','), [tags]);
```

## 원인

배열 안의 필드(`tags.0.label`)를 바꿔도 `watch('tags')`는 이전과 같은 배열 참조를 돌려준다. `useMemo`는 의존성을 참조로 비교하므로, 참조가 같으면 다시 계산하지 않는다.

`tags.0.label`을 `a`에서 `b`로 바꾼 뒤의 결과다.

| 방식 | `useMemo` 결과 | `useMemo` 없이 계산한 값 | 이전 렌더와 같은 참조인가 |
|---|---|---|---|
| `watch('tags')` | `a` | `b` | 같음 |
| `useWatch({ control, name: 'tags' })` | `b` | `b` | 다름 |

## 해결

둘 중 하나를 고른다.

1. `useWatch`로 값을 받는다. 값이 바뀌면 새 참조를 돌려주므로 `useMemo`가 다시 계산한다.
2. `useMemo`를 빼고 렌더할 때마다 계산한다. `watch`는 값이 바뀔 때 폼을 다시 렌더하므로, 매번 계산하면 최신 값이 나온다. 계산이 가볍다면 이쪽이 단순하다.

배열 전체를 `setValue('tags', 새 배열)`로 바꾸는 경우의 참조는 확인하지 않았다. 위 결과는 배열 안의 필드를 입력으로 바꾼 경우다.

# 4. nullable 필드의 dirty 오탐

## 증상

서버 데이터로 폼을 채우는 상세 페이지에서, 아무것도 고치지 않았는데 "저장하지 않은 변경 사항" 경고가 떴다. 폼은 `values`로 서버 값을 받고 있었다. 오래전에 만든 데이터에는 숫자 필드 `weight`가 `null`로 저장되어 있었다.

## 원인을 세 번 고쳐 잡았다

수정 자체는 처음부터 맞았다. 서버 데이터를 폼 값으로 바꾸는 함수에서 `weight ?? 0`으로 `null`을 0으로 바꾸자 경고가 사라졌다. 그런데 왜 그걸로 고쳐지는지를 두 번 잘못 설명했다. 이 디버깅은 AI와 함께 했고, 처음 두 가설은 코드로 확인하지 않은 그럴듯한 설명이었다.

1. **`useMemo`가 없어서 `reset`이 반복된다.** 변환 함수가 렌더마다 새 객체를 만들어 `values`가 매번 바뀐다고 봤다. 그런데 `useMemo`를 빼고 `?? 0`만 남겨도 해결됐다. `useMemo`는 원인이 아니었다.
2. **Yup이 `null`을 `undefined`로 바꾼다.** `number().nullable()`의 cast에서 값이 바뀌어 비교가 어긋난다고 봤다. 스키마 코드를 다시 보니 근거가 없었다.
3. **마운트 때 `useEffect`가 `setValue`로 값을 덮어쓴다.** 실제 원인이었다. "점수를 직접 입력하는 방식이면 가중치를 0으로 둔다"는 방어 로직이 `useEffect` 안에 있었다. 이 effect가 마운트 때도 돌면서 `weight`를 `null`에서 0으로 바꿨다. 기본값은 `null`, 현재 값은 0이므로 `isDirty`가 `true`가 된다.

`?? 0`으로 고쳐지는 이유도 3번으로 설명된다. 기본값이 처음부터 0이면, effect가 0을 다시 넣어도 기본값과 같다.

## 예제로 확인

```jsx
function ScoreSettingsForm({ data }) {
  const { register, setValue, formState } = useForm({ values: data });
  useEffect(() => { setValue('weight', 0); }, []); // 방어 로직: 마운트 때도 돈다
  return <input {...register('nickname')} />;
}
```

`nickname`을 바꿨다가 원래대로 되돌린 뒤의 결과다.

| 서버 값의 `weight` | `setValue` 옵션 | 마운트 직후 `isDirty` | 되돌린 뒤 `isDirty` | `dirtyFields` |
|---|---|---|---|---|
| `null` | 없음 | `false` | `true` | `{"weight":true}` |
| `null` | `{ shouldDirty: true }` | `true` | `true` | `{"weight":true}` |
| `0`으로 정규화 | 없음 | `false` | `false` | `{}` |
| `0`으로 정규화 | `{ shouldDirty: true }` | `false` | `false` | `{}` |

옵션 없이 `setValue`를 부르면 마운트 직후에는 `false`다. 사용자가 다른 필드를 한 번 건드리면 그때 `true`가 되고, 그 필드를 되돌려도 내려오지 않는다. 2번 절의 변환 헬퍼와 같은 모양이다.

회고에서는 대안으로 `setValue`에 `{ shouldDirty: false }`를 주는 방법도 적어 두었다. 하지만 위 표의 첫 줄이 이미 옵션을 주지 않은, 즉 `shouldDirty`가 꺼진 경우다. 그래도 다른 필드를 건드리면 오탐이 났다. 예제에서는 이 방법으로 막을 수 없었다.

## 해결과 교훈

- 서버 데이터를 폼 값으로 바꾸는 함수에서 nullable 필드를 정규화한다(`?? 0`, `?? ''`, `?? []`). 특히 `number | null`인 필드를 먼저 본다.
- dirty 오탐을 만나면 마운트 때 `setValue`를 부르는 `useEffect`를 먼저 의심한다. 같은 프로젝트에서 이 패턴을 찾아보니 `null`을 기본 숫자로, `undefined`를 빈 배열로, 빈 문자열을 템플릿 문구로 채우는 effect가 여러 곳 있었다. 이탈 경고를 `isDirty`로 띄우는 폼에서만 문제가 된다.
- 같은 수정이라도 원인을 다르게 기억하면 교훈이 달라진다. "Yup cast 문제"로 기억했다면 다음에도 스키마를 고치려 했을 것이다. "마운트 때 effect가 값을 덮어쓴다"로 기억해야 같은 패턴을 경계할 수 있다.
- 수정을 여러 개 함께 넣었다면 하나씩 빼 보며 어느 것이 효과가 있었는지 나눠 확인한다. `useMemo`가 원인이 아니라는 것도 그렇게 알았다.

# 확인하지 않은 것

- 예제는 jsdom에서만 돌렸다. 실제 브라우저에서는 돌려 보지 않았다.
- react-hook-form 7.93.0 하나로만 확인했다. 같은 v7이라도 다른 버전에서 `values`나 dirty 계산이 다를 수 있는지는 보지 않았다.
- 2번 절의 에디터는 원래 컴포넌트를 옮기지 않고 `textarea`로 줄여 새로 짰다. 실제 에디터와 렌더 시점이 다를 수 있다.
- Quill 같은 비제어 에디터에서 `resetField`를 쓸 때 기본값을 직접 갱신해야 하는 문제는 기록이 부족해 다루지 않았다.

# 정리

- 정적 기본값은 `defaultValues`, 서버에서 받는 기본값은 `values`. `values`는 폼 전체를 다시 초기화하므로 필드를 빠짐없이 넣는다.
- `isDirty`는 기본값과의 비교다. 이탈 경고에 쓰려면 기본값을 정확히 넣는다. 새로 만드는 폼은 `isValid`로 충분한 경우가 많다.
- 코드가 마운트 때 값을 바꾸면(변환 헬퍼, 방어용 `setValue`) 기본값과 현재 값이 어긋난다. 변환과 정규화는 기본값을 만드는 단계에서 한다.
- `dirtyFields`와 `isDirty`는 같은 것을 보지 않는다. 코드가 바꾼 필드는 `dirtyFields`에서 빠져 있다가 나중에 올라오기도 한다.
- `resetField`를 렌더마다 돌리면 렌더가 끝나지 않거나, 기본값이 현재 값을 따라가 dirty를 못 잡는다.
- `watch()` 값은 `useMemo` 의존성에 넣지 않는다. `useWatch`를 쓰거나 `useMemo`를 뺀다.
