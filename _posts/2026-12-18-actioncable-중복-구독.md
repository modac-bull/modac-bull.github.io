---
title: "ActionCable에서 같은 채널을 두 번 구독하면 조용히 버려진다"
excerpt: "actioncable 서버는 한 연결에서 같은 채널을 다시 구독하면 확인 응답 없이 버리고, 클라이언트는 그 구독을 500ms마다 다시 보낸다. 같은 채널 구독을 하나로 합쳐 여러 컴포넌트에 나눠 주는 React 훅을 만든 과정과 재현 결과."
last_modified_at: 2026-12-18T00:00:00
header:
  teaser: "assets/images/teaser-image1.png"
  overlay_image: /assets/images/teaser-full-width.png
  overlay_filter: 0.1 # same as adding an opacity of 0.5 to a black background
  caption: "instagram. @modacbull"
categories:
  - JS
tags:
  - ActionCable
  - WebSocket
  - React
  - hooks
toc: true
toc_sticky: true
share: false
related: false
comments: false
---

ActionCable에서 한 화면의 두 컴포넌트가 같은 채널을 따로 구독하면, 나중에 붙은 쪽은 `connected` 콜백을 영영 받지 못한다. 서버가 같은 구독 요청을 확인 응답 없이 버리기 때문이다. 원인을 서버와 클라이언트 소스에서 확인하고, 같은 채널 구독을 하나로 합쳐 나눠 주는 React 훅을 만들어 로컬 서버로 확인한 과정을 정리한다.

# 증상

채팅 탭에 새 메시지가 오면 빨간 점을 띄우는 기능을 만들고 있었다. 탭이 닫혀 있을 때도 메시지를 들어야 하므로, 점을 띄우는 컴포넌트가 채팅 채널을 따로 구독해야 했다. 그런데 같은 화면의 다른 패널이 이미 같은 채널을 같은 파라미터로 구독하고 있었다.

각 컴포넌트가 자기 구독을 따로 만드는 코드는 대략 이렇다.

```js
// 컴포넌트마다 따로 구독한다
useEffect(() => {
  const subscription = consumer.subscriptions.create(
    { channel: 'RoomChannel', room: roomId },
    {
      connected: () => refetchMessages(), // 구독 전에 온 메시지를 다시 불러온다
      received: (data) => addMessage(data),
    },
  );
  return () => subscription.unsubscribe();
}, [roomId]);
```

`connected`에서 목록을 다시 불러오는 것은 흔한 패턴이다. 구독이 확인되기 전에 온 메시지는 소켓으로 받지 못하므로, 구독이 확인된 시점에 목록을 한 번 새로 받아서 그 사이를 메운다.

같은 채널을 1초 간격으로 두 번 구독하고 5초 뒤에 메시지를 하나 보내 보면 이렇게 된다(재현 방법은 아래 측정 절에 있다).

```
   22ms A connected
 6011ms A received { text: 'hello 1' }
 6012ms B received { text: 'hello 1' }
 6512ms subscribe 프레임 12개
```

나중에 붙은 B는 메시지는 받는다. 하지만 `connected`는 끝까지 오지 않았다. 6.5초 동안 클라이언트가 보낸 `subscribe` 프레임은 12개였다. A와 B의 첫 요청 두 개를 빼면, B의 구독 요청이 0.5초마다 다시 나가고 있었다. 서버 로그에는 확인 응답을 보냈다는 줄(`transmitting the subscription confirmation`)이 한 번만 찍혔고 에러는 없었다.

B가 위의 목록 컴포넌트였다면 `connected`에서 하는 다시 불러오기가 실행되지 않는다. 그래서 구독 전에 온 메시지가 목록에서 빠진다.

# 원인

## 서버: 같은 identifier 구독은 확인 응답 없이 버린다

클라이언트는 구독할 때 `{"command":"subscribe","identifier":"..."}` 프레임을 보낸다. `identifier`는 구독 파라미터를 `JSON.stringify` 한 문자열이다. 서버는 연결마다 이 문자열을 키로 구독을 들고 있다.

actioncable 7.2.4의 [`ActionCable::Connection::Subscriptions#add`](https://github.com/rails/rails/blob/v7.2.4/actioncable/lib/action_cable/connection/subscriptions.rb)는 이미 있는 키로 구독 요청이 오면 그냥 돌아간다.

```ruby
def add(data)
  id_key = data["identifier"]
  id_options = ActiveSupport::JSON.decode(id_key).with_indifferent_access

  return if subscriptions.key?(id_key)
  # ...
  subscription.subscribe_to_channel # 여기서 확인 응답을 보낸다
```

확인 응답(`confirm_subscription`)도, 거절 응답도, 로그도 없다. 같은 줄이 v8.0.5와 v8.1.0에도 그대로 있다(소스만 읽었고 8.x 서버로 돌려 보지는 않았다).

## 클라이언트: 확인 못 받은 구독은 500ms마다 다시 보낸다

@rails/actioncable(8.0)은 구독 요청을 보낸 뒤 확인 응답이 올 때까지 [`SubscriptionGuarantor`](https://github.com/rails/rails/blob/v8.0.5/actioncable/app/javascript/action_cable/subscription_guarantor.js)가 다시 보낸다.

```js
retrySubscribing() {
  this.retryTimeout = setTimeout(() => {
    // ...
    this.pendingSubscriptions.map((subscription) => {
      this.subscriptions.subscribe(subscription)
    })
  }, 500)
}
```

`subscribe`는 다시 `guarantee`를 불러 타이머를 새로 건다. 그래서 확인 응답이 오기 전까지 0.5초마다 끝없이 반복한다. 서버는 이 요청을 매번 버리므로, 나중에 붙은 구독은 화면을 떠날 때까지 0.5초마다 프레임을 보낸다.

## 메시지는 오는데 connected만 오지 않는 이유

클라이언트는 서버에서 온 메시지를 구독 객체가 아니라 identifier로 나눠 준다. [`connection.js`](https://github.com/rails/rails/blob/v8.0.5/actioncable/app/javascript/action_cable/connection.js)는 받은 메시지마다 `subscriptions.notify(identifier, ...)`를 부르고, `notify`는 같은 identifier를 가진 구독 객체 전부에 콜백을 부른다.

- 일반 메시지(`received`): 서버에서 오는 스트림은 하나지만, 클라이언트가 같은 identifier의 구독 객체 전부에 나눠 준다. 그래서 B도 메시지를 받는다.
- 확인 응답(`connected`): 서버가 A를 확인할 때 한 번만 온다. 그 시점에 B가 아직 없었으면 B는 받을 기회가 없다.

그래서 두 구독을 같은 틱에 만들면 문제가 드러나지 않는다. 연결이 열릴 때 두 요청이 같이 나가고, 첫 요청에 대한 확인 응답이 둘 다에게 전달된다. 재현해 보니 같은 틱에 만든 두 구독은 둘 다 18ms에 `connected`를 받았고 `subscribe` 프레임도 2개뿐이었다. 문제는 한 컴포넌트가 나중에 마운트될 때, 예를 들어 탭을 전환했을 때만 생긴다.

또 identifier는 파라미터를 문자열로 만든 것이라 키 순서가 다르면 다른 구독이 된다. `{ channel, room }`과 `{ room, channel }`으로 1초 간격으로 구독해 보니 서버가 둘 다 확인했고 둘 다 `connected`를 받았다. 같은 스트림을 서버에서 두 번 듣는 셈이다.

# 해결: 같은 identifier 구독을 하나로 합치고 나눠 준다

처음에는 점을 띄우는 구독을 탭 밖의 부모 컴포넌트로 올리면 된다고 생각했다. 하지만 같은 화면의 다른 패널이 이미 같은 채널을 구독하고 있으니, 부모로 올려도 둘 중 늦게 붙는 쪽은 똑같이 `connected`를 받지 못한다. 화면마다 구독을 하나로 모으는 허브를 두는 방법도 있었다. 그러면 공용 코드는 건드리지 않지만, 같은 함정이 같은 채널을 쓰는 다른 화면에 그대로 남는다. 그래서 구독을 만드는 공용 코드에서 같은 identifier 구독을 하나로 합치기로 했다.

```js
// cable-share.mjs
import { useEffect, useRef } from 'react';

const channelsByConsumer = new WeakMap(); // consumer -> Map<identifier, entry>

// 같은 consumer에서 같은 identifier 구독은 하나만 만들고, 들어온 이벤트를 listener들에게 나눠 준다.
export function shareSubscription(consumer, params, listener) {
  const identifier = JSON.stringify(params); // @rails/actioncable이 identifier를 만드는 방식과 같다
  let channels = channelsByConsumer.get(consumer);
  if (!channels) channelsByConsumer.set(consumer, (channels = new Map()));

  let entry = channels.get(identifier);
  if (!entry) {
    const created = { listeners: new Set(), connected: false };
    const fanOut = (event, ...args) => created.listeners.forEach((l) => l(event, ...args));
    created.subscription = consumer.subscriptions.create(params, {
      connected(...args) { created.connected = true; fanOut('connected', ...args); },
      disconnected(...args) { created.connected = false; fanOut('disconnected', ...args); },
      received(data) { fanOut('received', data); },
      rejected() {
        if (channels.get(identifier) === created) channels.delete(identifier);
        fanOut('rejected');
      },
    });
    channels.set(identifier, (entry = created));
  } else if (entry.connected) {
    // 서버는 이미 확인한 구독에 다시 확인 응답을 보내지 않으니, 늦게 온 listener에게는 직접 알린다.
    queueMicrotask(() => {
      if (entry.listeners.has(listener)) listener('connected', { reconnected: false });
    });
  }
  entry.listeners.add(listener);

  return function detach() {
    if (!entry.listeners.delete(listener) || entry.listeners.size > 0) return;
    entry.subscription.unsubscribe();
    if (channels.get(identifier) === entry) channels.delete(identifier);
  };
}

export function useCableChannel(consumer, params, handlers) {
  const handlersRef = useRef(handlers);
  useEffect(() => {
    handlersRef.current = handlers;
  });

  const identifier = JSON.stringify(params);
  useEffect(
    () => shareSubscription(consumer, JSON.parse(identifier), (event, ...args) => handlersRef.current[event]?.(...args)),
    [consumer, identifier],
  );
}
```

컴포넌트에서는 이렇게 쓴다.

```js
function ChatPanel({ roomId }) {
  useCableChannel(consumer, { channel: 'RoomChannel', room: roomId }, {
    connected: () => refetchMessages(),
    received: (data) => addMessage(data),
  });
  // ...
}
```

하는 일은 다섯 가지다.

1. **consumer와 identifier마다 실제 구독을 하나만 만든다.** 색인은 `WeakMap<consumer, Map<identifier, entry>>`다. 키를 만드는 방식을 라이브러리와 같게(`JSON.stringify(params)`) 두어서, 서버가 같은 구독으로 보는 것과 이 훅이 합치는 것이 정확히 일치한다.
2. **들어온 이벤트를 listener 전부에게 나눠 준다.** `connected`, `disconnected`, `received`, `rejected`를 모두 나눠 준다. 소켓이 다시 연결되면 라이브러리가 실제 구독 하나를 다시 보내고, 그 확인 응답(`{ reconnected: true }`)이 listener 전부에게 간다.
3. **이미 확인된 채널에 늦게 붙으면 `connected`를 직접 불러 준다.** 서버가 다시 보내 주지 않는 바로 그 응답이다. 바로 부르지 않고 microtask로 미룬다. `shareSubscription`을 부르는 쪽이 반환값을 받기 전에 콜백이 먼저 불리는 일을 막으려는 것이다. 그 사이에 listener가 떠났으면 부르지 않는다. React StrictMode는 effect를 붙였다 떼었다 다시 붙이는데, 이때 처음 붙은 listener에게 `connected`가 가지 않게 하는 조건이다.
4. **마지막 listener가 떠날 때만 구독을 끊고 색인에서 지운다.** 다음에 같은 채널에 들어오면 새 구독을 만든다. 끊긴 구독 객체를 색인에 남겨 두면 다시 들어온 컴포넌트가 죽은 구독에 붙는다. `detach`는 두 번 불러도 한 번만 처리한다.
5. **핸들러는 ref로 읽는다.** effect 의존성은 consumer와 identifier뿐이라 렌더마다 다시 구독하지 않는다. 핸들러는 매 렌더 뒤에 ref에 넣어 두고 이벤트가 올 때 ref에서 꺼내 부른다. 그래서 핸들러가 오래된 props나 state를 붙잡고 있는 문제(stale closure)도 없다.

이 훅이 하는 일 중 라이브러리가 이미 하는 것도 있다. @rails/actioncable의 `Subscriptions#remove`는 같은 identifier를 가진 구독 객체가 남아 있으면 서버에 `unsubscribe`를 보내지 않는다. 그래서 한쪽이 떠나도 다른 쪽 메시지가 끊기지는 않는다. 이 훅이 새로 더하는 것은 두 가지다. 늦게 붙은 쪽도 `connected`를 받게 하는 것과, 0.5초마다 나가던 재전송 프레임을 없애는 것이다.

# 측정

## 재현 방법

Rails 앱 없이 actioncable gem만으로 서버를 띄웠다. 어댑터는 `async`다.

```ruby
# Gemfile
source "https://rubygems.org"
gem "actioncable", "~> 7.2.0"
gem "puma"
```

```ruby
# config.ru
require "concurrent" # 없을 때 연결 중 Concurrent::TimerTask NameError가 난 적이 있다
require "action_cable"
require "logger"

module ApplicationCable
  class Connection < ActionCable::Connection::Base; end
end

class RoomChannel < ActionCable::Channel::Base
  def subscribed
    stream_from "room_#{params[:room]}"
  end
end

ActionCable.server.config.cable = { "adapter" => "async" }
ActionCable.server.config.connection_class = -> { ApplicationCable::Connection }
ActionCable.server.config.disable_request_forgery_protection = true
ActionCable.server.config.logger = Logger.new($stdout)

map("/cable") { run ActionCable.server }
map("/broadcast") do
  run ->(env) {
    room = Rack::Request.new(env).params["room"]
    ActionCable.server.broadcast("room_#{room}", { text: "hello #{room}" })
    [200, {}, ["ok"]]
  }
end
```

```sh
bundle install
bundle exec puma -p 4317 config.ru
```

클라이언트는 Node 26에서 돌렸다. Node 26에는 `WebSocket`이 내장돼 있다. @rails/actioncable이 쓰는 브라우저 전역 `addEventListener`만 빈 함수로 채우고, 보내는 프레임을 세려고 `WebSocket.send`를 감쌌다.

```js
// setup.mjs
globalThis.addEventListener ??= () => {};
globalThis.removeEventListener ??= () => {};
export const sent = [];
const NativeWebSocket = globalThis.WebSocket;
globalThis.WebSocket = class extends NativeWebSocket {
  send(data) {
    sent.push({ at: Date.now(), ...JSON.parse(data) });
    super.send(data);
  }
};
export const t0 = Date.now();
export const log = (...a) => console.log(`${String(Date.now() - t0).padStart(5)}ms`, ...a);
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
export const broadcast = (room) => fetch(`http://localhost:4317/broadcast?room=${room}`);
```

증상 재현은 라이브러리를 그대로 쓴다.

```js
// symptom.mjs
import { sent, log, sleep, broadcast } from './setup.mjs';
import { createConsumer } from '@rails/actioncable';

const consumer = createConsumer('ws://localhost:4317/cable');
const params = { channel: 'RoomChannel', room: 1 };
const callbacks = (name) => ({
  connected: () => log(`${name} connected`),
  received: (data) => log(`${name} received`, data),
});

consumer.subscriptions.create(params, callbacks('A'));
await sleep(1000); // A가 확인 응답을 받은 뒤
consumer.subscriptions.create(params, callbacks('B'));
await sleep(5000);
await broadcast(1);
await sleep(500);

log(`subscribe 프레임 ${sent.filter((f) => f.command === 'subscribe').length}개`);
process.exit(0);
```

훅은 react-test-renderer로 컴포넌트를 마운트해서 확인했다. 목록 패널을 먼저 띄우고 1초 뒤 같은 채널을 쓰는 배지 패널을 띄운다. 그 뒤 메시지를 보내고, 패널을 하나씩 닫는다.

```js
// verify.mjs
import { sent, log, sleep, broadcast } from './setup.mjs';
import { createConsumer } from '@rails/actioncable';
import { createElement as h, StrictMode } from 'react';
import { act, create } from 'react-test-renderer';
import { useCableChannel } from './cable-share.mjs';

globalThis.IS_REACT_ACT_ENVIRONMENT = true;
const strict = process.argv[2] === 'strict';
const consumer = createConsumer('ws://localhost:4317/cable');
const room = { channel: 'RoomChannel', room: 3 };

function Panel({ name }) {
  useCableChannel(consumer, room, {
    connected: () => log(`${name} connected`),
    received: (data) => log(`${name} received`, data),
  });
  return null;
}
function App({ panels }) {
  const tree = panels.map((name) => h(Panel, { key: name, name }));
  return strict ? h(StrictMode, null, tree) : tree;
}
const count = (command) => sent.filter((f) => f.command === command).length;

let root;
await act(async () => { root = create(h(App, { panels: ['목록'] })); });
await sleep(1000);
await act(async () => root.update(h(App, { panels: ['목록', '배지'] })));
await sleep(3000);
log(`subscribe ${count('subscribe')}개, unsubscribe ${count('unsubscribe')}개`);

await broadcast(3); await sleep(300);
await act(async () => root.update(h(App, { panels: ['배지'] })));
log(`목록 패널을 닫음. unsubscribe ${count('unsubscribe')}개`);
await broadcast(3); await sleep(300);
await act(async () => root.update(h(App, { panels: [] })));
await sleep(300);
log(`배지 패널도 닫음. unsubscribe ${count('unsubscribe')}개`);
await broadcast(3); await sleep(300);
log(`끝. subscribe ${count('subscribe')}개`);
process.exit(0);
```

```
  102ms 목록 connected
 1017ms 배지 connected
 4019ms subscribe 1개, unsubscribe 0개
 4023ms 목록 received { text: 'hello 3' }
 4023ms 배지 received { text: 'hello 3' }
 4323ms 목록 패널을 닫음. unsubscribe 0개
 4324ms 배지 received { text: 'hello 3' }
 4927ms 배지 패널도 닫음. unsubscribe 1개
 5230ms 끝. subscribe 1개
```

`node verify.mjs strict`로 StrictMode 안에서 돌려도 `connected`는 패널마다 한 번씩 왔고 `subscribe`는 1개였다.

다시 연결되는 경우는 두 패널을 띄워 둔 채 서버 프로세스를 껐다가 다시 띄워서 봤다. 두 패널 모두 `disconnected { willAttemptReconnect: true }`를 받았고, 약 8초 뒤 둘 다 `connected { reconnected: true }`를 받았다. 그동안 나간 `subscribe`는 처음 하나와 다시 연결한 뒤 하나, 합쳐서 2개였다.

## 결과

두 번째 구독을 첫 구독 1초 뒤에 붙이고 3초 더 기다린 결과다. 버전은 actioncable 7.2.4(서버), @rails/actioncable 8.0.502(클라이언트), React 19.3.1, react-test-renderer 19.3.1이다.

| 상황 | 따로 구독 | `useCableChannel`로 합침 |
|---|---|---|
| 늦게 붙은 쪽의 `connected` | 오지 않음 | 붙은 직후 옴 |
| 4초 동안 보낸 `subscribe` 프레임 | 7개(0.5초마다 재전송) | 1개 |
| 메시지 받기 | 둘 다 받음 | 둘 다 받음 |
| 한쪽을 닫은 뒤 남은 쪽 메시지 | 받음(라이브러리가 `unsubscribe`를 보내지 않음) | 받음 |
| 같은 틱에 둘 다 구독 | 둘 다 `connected` 받음, `subscribe` 2개 | 둘 다 `connected` 받음, `subscribe` 1개 |
| 서버 재시작 뒤 다시 연결 | 확인하지 않음 | 둘 다 `connected { reconnected: true }` |

따로 구독한 쪽은 `symptom.mjs`에서 기다리는 시간만 3초로 줄여 쟀다. 이때 `subscribe` 프레임은 17ms, 1007ms, 1508ms, 2009ms, 2511ms, 3012ms, 3513ms에 나갔다. 1007ms가 B의 첫 요청이고 그 뒤로 0.5초 간격이다.

## 확인하지 않은 것

- 브라우저에서 돌리지 않았다. 클라이언트는 Node 26의 내장 `WebSocket`으로 돌렸고, 브라우저 전역 `addEventListener`는 빈 함수로 채웠다. 그래서 탭이 다시 보일 때 연결을 점검하는 `visibilitychange` 처리는 이 재현에서 동작하지 않는다.
- 서버는 `async` 어댑터 하나로만 돌렸다. Redis 어댑터나 여러 서버 프로세스에서는 재 보지 않았다. 다만 중복 구독을 버리는 코드는 연결 단위라 어댑터와 상관없을 것으로 본다(추론).
- 처음 문제를 겪은 환경은 actioncable 7.2.3.2, @rails/actioncable 8.0.200이었다. 재현은 패치 번호가 다른 7.2.4와 8.0.502로 했다. 클라이언트 소스는 v8.0.5 태그와 같은 것을 확인했고, 서버의 같은 줄은 v8.0.5, v8.1.0 태그 소스에서 읽기만 했다.
- 구독을 거절당하는 경우(`rejected`)는 코드만 넣고 재현하지 않았다.

# 남은 한계

## 모든 구독이 이 훅을 거쳐야 한다

합치는 범위는 이 훅을 거친 구독뿐이다. 어딘가에서 `consumer.subscriptions.create`를 직접 부르면 그 구독과는 합쳐지지 않고, 늦게 붙는 쪽이 같은 문제를 겪는다. 공용 코드를 바꾼 만큼 영향 범위도 앱의 실시간 기능 전부로 넓어진다. 실제로 적용할 때는 쓰는 채널을 전부 화면에서 다시 확인해야 한다.

## 키 순서가 다르면 합쳐지지 않는다

identifier를 라이브러리와 같은 방식으로 만들기 때문에 `{ channel, room }`과 `{ room, channel }`은 다른 구독이 된다. 서버도 둘을 다른 구독으로 보고 둘 다 확인하므로 `connected`가 빠지는 문제는 생기지 않는다. 같은 스트림을 두 번 듣는 낭비만 남는다. 키를 정렬해서 합치는 방법도 있지만, 그러면 훅이 합친 것과 서버가 같다고 보는 것이 어긋난다. 해 보지 않았다.

## 메시지 보내기는 넣지 않았다

훅은 듣기만 한다. 채널 액션을 부르려면 `detach`와 함께 `perform`을 돌려주게 바꾸면 되겠지만, 이번에는 필요하지 않아서 만들지도 재 보지도 않았다.

## 끊겨 있던 동안의 메시지

소켓이 끊긴 동안 온 메시지는 받지 못한다. 다시 연결되면 `connected { reconnected: true }`가 오므로, 목록처럼 빠지면 안 되는 곳은 `connected`에서 다시 불러오면 된다. 빨간 점처럼 힌트에 가까운 것은 놓쳐도 탭을 열 때 목록을 새로 받으니 받아들였다.

# 정리

- actioncable 서버는 한 연결에서 같은 identifier 구독을 다시 받으면 확인 응답 없이 버린다. 에러도 로그도 없다.
- @rails/actioncable은 확인 못 받은 구독을 0.5초마다 다시 보낸다. 늦게 붙은 구독은 메시지는 받지만 `connected`는 받지 못하고, 화면을 떠날 때까지 재전송을 계속한다.
- 같은 틱에 두 번 구독하면 문제가 드러나지 않는다. 한쪽이 나중에 마운트될 때만 생긴다.
- 같은 identifier 구독은 공용 코드에서 하나로 합치고, 이벤트를 나눠 주고, 이미 확인된 채널에 늦게 붙은 쪽에는 `connected`를 직접 불러 준다. 마지막 구독자가 떠날 때 끊고 색인에서 지운다.
- identifier는 파라미터를 `JSON.stringify` 한 문자열이다. 서버도 클라이언트도 이 문자열로 같은 구독인지 판단한다.
