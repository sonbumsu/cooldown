# 쿨다운 (Cooldown)

PlayCover로 맥에서 돌리는 iOS 게임이 **CPU를 얼마나 쓰는지, 맥이 얼마나 뜨거운지** 메뉴바에 보여 주고,
그래픽 설정을 바꾸기 **전과 후를 숫자로 비교**해 주는 메뉴바 앱이에요.

메뉴 모습 (숫자는 예시):

```
🌡 223%          ← 메뉴바: 발열 단계 아이콘 + 게임 CPU 사용률
─────────────────────────────────────────────
LimbusCompany 실행 중
CPU 223% · 메모리 2.1GB
설정: 1440p (2560×1440) · 배율 1
전 설정(자동 · 배율 2)보다 CPU 35% 줄었어요
발열: 정상 · 저전력 모드: 켜짐
─────────────────────────────────────────────
LimbusCompany ▸  프리셋 · 설정별 평균 CPU
```

## 하는 일

- **재기:** 실행 중인 PlayCover 게임을 찾아서 2초마다 CPU 사용률(활성 상태 보기와 같은 기준, 코어 하나 = 100%)과 메모리를 재요.
- **비교:** 설정(해상도, 렌더 배율, iOS 기기)별로 평균·최고 CPU를 기록해서, 바로 전 설정보다 얼마나 줄었는지 보여 줘요. 두 설정 모두 1분 이상 잰 기록이 있어야 비교해요.
- **프리셋:** 게임마다 한 번에 바꿔요. 처음 바꿀 때 원래 설정을 백업하고, 언제든 **처음 설정으로 되돌리기**를 할 수 있어요.

  | 프리셋 | 해상도 | 렌더 배율 |
  |---|---|---|
  | 시원하게 | 1080p | 1 |
  | 균형 | 1440p | 1 |
  | 선명하게 | 1440p | 1.5 |

  iOS 기기 모델은 게임마다 맞는 값이 달라서 프리셋이 건드리지 않아요. 설정은 게임과 PlayCover를 모두 끈 뒤에 바꿀 수 있고, 게임을 다시 켜면 적용돼요.
- **직접 설정:** 게임 메뉴에서 PlayCover 설정을 하나씩 바꿔요. 해상도(직접 입력 포함), 화면 비율, 렌더 배율, iOS 기기, 마우스 감도, 키매핑, 스크롤 휠, 화면 잠자기 막기, 제목 막대 숨기기, 창을 항상 위에 두기를 다뤄요. PlayCover 버전에 없는 항목은 보이지 않아요.
- **알림:** 게임 중에 맥이 "뜨거움" 단계 이상이 되면 알려 줘요 (10분에 한 번까지).

## 요구 사항

- macOS 14 (Sonoma) 이상, Apple Silicon·Intel 맥
- [PlayCover](https://github.com/PlayCover/PlayCover) 3.x로 설치한 게임

## 빌드

Xcode 없이 Command Line Tools만으로 빌드해요.

```sh
./build.sh run     # 빌드 후 ~/Applications/Cooldown.app 설치·실행
./build.sh test    # 자체 테스트 (Sources/Core)
./build.sh --zip   # 배포용 zip
```

처음 켜면 **"다른 앱의 데이터에 접근하려고 합니다"** 창이 뜰 수 있어요. PlayCover 설정 파일을 읽고 바꾸려면 허용해야 해요.

## 구조

| 폴더 | 내용 |
|---|---|
| `Sources/Core` | PlayCover 설정 읽기와 바꾸기, 프리셋, CPU 계산, 설정별 기록, 열 알림 규칙. AppKit 없이 테스트해요. |
| `Sources/App` | 메뉴바, 프로세스 측정(`proc_pidinfo`), PlayCover 파일 읽고 쓰기 |
| `Tests/main.swift` | Core 자체 테스트 |

### 알아 둘 점

- Apple 실리콘에서 `proc_pidinfo`가 주는 CPU 시간은 나노초가 아니라 **마하 틱**이에요. `mach_timebase_info`로 바꿔야 활성 상태 보기와 같은 값이 나와요 (`CPUMath.nanoseconds`).
- PlayCover는 렌더 배율(`customScaler`)을 실수(`<real>`)로 저장해요. 1.5 같은 값도 쓸 수 있어요.
- 해상도 항목은 0 앱 기본값, 1 자동, 2 1080p, 3 1440p, 4 4K, 5 사용자화예요 (PlayCover 3.1.0 소스로 확인).
- PlayCover는 게임을 켤 때 들고 있던 설정을 파일에 다시 써요. PlayCover가 켜진 채로 파일을 바꾸면 되돌아갈 수 있어서, 그동안은 변경을 막아요.

## 저장 위치

- 기록: `~/Library/Application Support/Cooldown/history.json`
- 처음 설정 백업: `~/Library/Application Support/Cooldown/Backups/<번들 ID>.plist`
