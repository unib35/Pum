# MVP 출시 준비

계획: [README.md](README.md) 단계 5. 앱 이름 「품」, 분류 비즈니스, iPhone 전용 · 세로 고정, 최소 iOS 18. 출시 결정: DEC-034.

## 코드 · 설정에서 한 것

| 항목 | 값 | 위치 |
|---|---|---|
| 표시 이름 | 품 | Xcode `INFOPLIST_KEY_CFBundleDisplayName` |
| 분류 | 비즈니스 | `INFOPLIST_KEY_LSApplicationCategoryType` |
| 화면 방향 | iPhone 세로만(디자인이 세로 기준) | `INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone` |
| 암호화 신고 | 표준 암호화 외 없음(`ITSAppUsesNonExemptEncryption = NO`) | Xcode 설정 |
| 개인정보 매니페스트 | 추적 없음 · 수집 없음 · UserDefaults(CA92.1, 앱 자체 설정 읽기) | `Pum/Pum/Resources/PrivacyInfo.xcprivacy` |
| 기기 | iPhone 전용 | `TARGETED_DEVICE_FAMILY = 1` |
| 앱 아이콘 | 「앱 아이콘」 2g — 라이트 블루 · 다크 먹색 · 틴트 회색조, 1024 · 알파 없음 | `Assets.xcassets/AppIcon.appiconset` |
| 최저임금 | 2025 · 2026 · 2027년(10,700원, 고용노동부 2026-08-05 고시). 해마다 8월 고시 후 추가 | `Features/Solo/SoloFormat.swift` `MinimumWage` |
| 저장 | 기기만(iCloud 권한 없음 → `.automatic`이 로컬로 동작). iPhone iCloud 백업에는 포함 | `Data/PumModelContainer.swift` |
| 개발용 화면 | 출시 빌드에 없음(`#if DEBUG`) | `ContentView` · `DevLauncher` |
| 흐름 캡처용 예시 데이터 | 개발 빌드만. `-PumApp solo -PumSeed demo -PumTab pay`(빈 저장소에 사업장 1 · 직원 2명) | `App/DevSeed.swift` |

## App Store 「앱 개인정보」 답

- 데이터 수집: **수집하지 않음**. 모든 기록은 iPhone에만 저장되고 개발자 서버로 보내지 않는다(DEC-030 · DEC-034).
- 추적: 없음. 광고 · 분석 SDK 없음.

## 공개 페이지

`docs/release/site/`를 main에 올리면 `.github/workflows/pages.yml`이 GitHub Pages로 배포한다(저장소 설정 › Pages › Source를 GitHub Actions로 한 번 켜야 함).

| 페이지 | 주소 | App Store Connect 칸 |
|---|---|---|
| 첫 화면 | https://unib35.github.io/Pum/ | 마케팅 URL(선택) |
| 지원 | https://unib35.github.io/Pum/support.html | 지원 URL |
| 개인정보 처리방침 | https://unib35.github.io/Pum/privacy.html | 개인정보 처리방침 URL |

문의는 GitHub 이슈(https://github.com/unib35/Pum/issues). 이메일 · 실명은 쓰지 않는다. 기능이나 저장 방식(예: iCloud 동기화)이 바뀌면 처리방침의 해당 항과 시행일을 함께 고친다.

## 사용자가 할 일

1. 저장소 설정에서 GitHub Pages 켜기(Source: GitHub Actions) — 위 주소가 열리는지 확인.
2. 출시 전 노무사 확인: [payroll-rules.md](payroll-rules.md) 「노무 검토 필요」 항목.
3. App Store Connect에 앱 만들기(번들 ID `kr.co.lee.Pum`), 설명 · 키워드 · 스크린샷(6.9인치) 입력.
4. Xcode에서 Archive → Distribute(App Store Connect) → TestFlight 확인 → 심사 제출.
5. 다음 업데이트: iCloud 동기화(컨테이너 만들기 + iCloud · Background Modes 권한 + 스키마 Production 배포, [data-model.md](data-model.md)).
