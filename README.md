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
- **로그인 유지:** PlayCover가 게임의 로그인 정보를 중복해서 쌓는 문제를 고쳐서 가장 최신 것만 남겨요. 아이디나 비밀번호는 저장하지 않아요. PlayCover의 KeyCover는 꺼 두어야 해요.
- **PlayTools 자동 복구:** 게임을 껐다 켤 때마다 로그아웃되는 버그를 고친 PlayTools를 유지해요. PlayCover는 켤 때마다 원본으로 덮어쓰는데, 쿨다운이 게임이 꺼져 있을 때 되돌려 놓아요. 아래 [로그아웃 버그 고치기](#로그아웃-버그-고치기)를 먼저 해야 메뉴에 보여요.
- **게임 업데이트:** App Store에 새 버전이 나오면 알려 주고, 새 IPA를 PlayCover로 다시 설치해 줘요. 게임 메뉴의 **게임 업데이트…** 를 누르면 다운로드 폴더에서 IPA를 찾고, 아직 없으면 내려받는 대로 설치해요. 설정과 키매핑은 그대로예요. IPA는 직접 받아야 해요.
- **알림:** 게임 중에 맥이 "뜨거움" 단계 이상이 되면 알려 줘요 (10분에 한 번까지).

## 요구 사항

- macOS 14 (Sonoma) 이상, Apple Silicon·Intel 맥
- [PlayCover](https://github.com/PlayCover/PlayCover) 3.x로 설치한 게임

## 설치

1. [Releases](https://github.com/sonbumsu/cooldown/releases/latest)에서 `Cooldown-x.x.x.zip`을 내려받아 압축을 풀어요.
2. `Cooldown.app`을 **응용 프로그램** 폴더로 옮기고 실행해요.

Apple 개발자 인증서로 공증하지 않은 앱이라 처음 실행할 때 macOS가 막아요. 경고 창을 닫고 **시스템 설정 → 개인정보 보호 및 보안**에서 **그래도 열기**를 누르거나, 터미널에서 아래 명령을 실행한 뒤 다시 여세요.

```sh
xattr -dr com.apple.quarantine /Applications/Cooldown.app
```

## 빌드

Xcode 없이 Command Line Tools만으로 빌드해요.

```sh
./build.sh run     # 빌드 후 ~/Applications/Cooldown.app 설치·실행
./build.sh test    # 자체 테스트 (Sources/Core)
./build.sh --zip   # 배포용 zip
```

처음 켜면 **"다른 앱의 데이터에 접근하려고 합니다"** 창이 뜰 수 있어요. PlayCover 설정 파일을 읽고 바꾸려면 허용해야 해요.

## 로그아웃 버그 고치기

Firebase로 로그인하는 게임(림버스 컴퍼니 등)은 PlayTools가 저장된 로그인 정보를 잘못된 형식으로 돌려줘서 켤 때마다 로그아웃돼요. [수정안](https://github.com/PlayCover/PlayTools/pull/240)이 아직 정식으로 반영되지 않아서, 직접 빌드해서 써요. **PlayCover 4.0.0-prerelease**와 Xcode가 필요해요.

```sh
./Tools/build-playtools.sh
```

수정본은 `~/Library/Application Support/Cooldown/PlayTools`에 저장되고, 쿨다운이 켜져 있으면 게임이 꺼져 있을 때 자동으로 설치돼요 (이미 다른 수정본을 쓰고 있었다면 PlayCover를 한 번 열어 원본으로 되돌린 뒤에 설치돼요). PlayCover로 설치한 모든 게임에 적용되는 비공식 수정이에요. 되돌리려면 메뉴에서 **PlayTools 자동 복구**를 끄고 PlayCover를 한 번 여세요. PlayCover가 업데이트되면 새 버전은 건드리지 않고 메뉴에 알려 줘요.

## 구조

| 폴더 | 내용 |
|---|---|
| `Sources/Core` | PlayCover 설정 읽기와 바꾸기, 프리셋, CPU 계산, 설정별 기록, 열 알림 규칙. AppKit 없이 테스트해요. |
| `Sources/App` | 메뉴바, 프로세스 측정(`proc_pidinfo`), PlayCover 파일 읽고 쓰기 |
| `Tools/build-playtools.sh` | 로그아웃 버그를 고친 PlayTools 빌드 |
| `Vendor/LighthouseSDK` | 등대 SDK 복사본 (`Tools/update-lighthouse.sh`로 갱신, 직접 고치지 않음) |
| `Tests/main.swift` | Core 자체 테스트 |

### 알아 둘 점

- Apple 실리콘에서 `proc_pidinfo`가 주는 CPU 시간은 나노초가 아니라 **마하 틱**이에요. `mach_timebase_info`로 바꿔야 활성 상태 보기와 같은 값이 나와요 (`CPUMath.nanoseconds`).
- PlayCover는 렌더 배율(`customScaler`)을 실수(`<real>`)로 저장해요. 1.5 같은 값도 쓸 수 있어요.
- 해상도 항목은 0 앱 기본값, 1 자동, 2 1080p, 3 1440p, 4 4K, 5 사용자화예요 (PlayCover 3.1.0 소스로 확인).
- PlayCover는 게임을 켤 때 들고 있던 설정을 파일에 다시 써요. PlayCover가 켜진 채로 파일을 바꾸면 되돌아갈 수 있어서, 그동안은 변경을 막아요.

## 저장 위치

- 기록: `~/Library/Application Support/Cooldown/history.json`
- 로그인 정보 백업: `~/Library/Application Support/Cooldown/Backups/Login/` (로그인 정보가 들어 있으니 공유하지 마세요)
- 처음 설정 백업: `~/Library/Application Support/Cooldown/Backups/<번들 ID>.plist`

## 익명 사용 통계

쿨다운은 직접 운영하는 서버([등대](https://github.com/sonbumsu/Deungdae))로 아래 정보만 보내요.

- 새 버전 확인: 지금 버전, 칩 종류 (켤 때와 메뉴의 **업데이트 확인…**)
- 익명 사용 통계: 앱을 처음 켤 때 만드는 무작위 설치 ID, 앱·macOS 버전, 칩 종류, 실행 시각, 크래시 정보

게임 이름이나 설정, CPU 기록, 로그인 정보는 보내지 않아요. 게임의 새 버전은 애플의 App Store 조회 주소에 번들 ID를 보내서 확인해요 (켤 때와 6시간마다). 메뉴의 **익명 사용 통계 보내기**를 끄면 더 보내지 않고, 쌓여 있던 기록과 설치 ID도 지워요.
