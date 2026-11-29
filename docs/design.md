# Design — ConsolePort_BugFix

## 목적

ConsolePort 계열 애드온을 쓰는 환경에서, 채팅 명령 없이도 SavedVariables 파일만
열어 최신 상태를 확인할 수 있게 한다. 기록은 별도 애드온으로 분리해 필요 없을 때
애드온 목록에서 끄면 완전히 멈추게 한다.

## 저장 구조

`SavedVariables: CPBugFixDB` (계정 공통, 캐릭터별 아님):

```
CPBugFixDB = {
  diag = {
    at = <number>,
    loadedAddons = { [addonName] = { loaded = <bool>, version = <string|nil> } },
    bindings = { PAD1..PAD8, ALT-PAD4, ALT-PAD2, PAD4, PAD2 = <string|false> },
    units = { target, targetHostile, softenemy, softfriend, softinteract, mouseover = <bool> },
    hover = { frame, foci, parentChain, tooltip = <string|false> },
  },
  errors = { { at = <number>, msg = <string> }, ... up to 5 },
}
```

- `diag` 는 최신 값만 유지한다. 히스토리 배열을 만들지 않는다.
- `errors` 는 이 애드온 자체의 pcall 실패만 담는다(다른 애드온 오류를 가로채지 않음).
- `false` 는 "값을 읽을 수 없음/없음"을 뜻하며, Lua 가 `nil` 을 저장하지 않기 때문에
  키를 항상 파일에 남기려고 쓴다.

## 시점

| 시점 | 동작 |
| --- | --- |
| 파일 로드 직후 | 스냅샷 1회 + hover 강제 기록 (SV 파일이 항상 존재) |
| 자신의 `ADDON_LOADED` | 강제 스냅샷 + hover 강제 |
| `PLAYER_LOGIN` | 강제 스냅샷 + hover 강제 |
| 세션 첫 `PLAYER_ENTERING_WORLD` | 강제 스냅샷 + hover 강제 |
| 이후 `PLAYER_ENTERING_WORLD` | 기록하지 않음 |
| 0.25초 OnUpdate | hover 4키 중 변경된 키만 기록 |

## 안전성

- 모든 클라이언트 읽기는 `pcall`. 실패 시 `errors` 에 남기고 필드는 `false`.
- `issecretvalue`/`canaccessvalue` 로 시크릿 값 차단. 프레임 이름·툴팁 텍스트 포함.
- 프레임 생성은 `CPBugFixEvents` 1개뿐이며, 다른 프레임을 만들거나 이동·표시·숨김·
  훅하지 않는다.
- `SetBinding`, `SetCVar`, `SetAttribute`, 매크로 실행 등 쓰기 API 없음.
- 슬래시 명령은 채팅 출력과 `clear`(사용자 명시 요청) 외에 부작용이 없다.

## 폐기한 대안

- ConsolePort_SmartExtraButton 안에 유지: 기록이 필요 없는 사용자도 항상 기록하게
  되므로 분리했다.
- `RequiredDeps: ConsolePort`: 기록기는 ConsolePort 없이도 로드되어야 하므로 두지
  않았다(단독 로드).
- 히스토리 배열: SV 파일 크기와 병합 비용 때문에 최신 값만 남긴다.
