# 프로젝트 설정 — 스킬 · hook · 검증 스크립트가 모두 이 파일 하나를 읽는다(sh로 source).
# 프로젝트마다 다른 값은 여기에만 둔다. 스크립트 본체는 고치지 않는다.
# 처음 채우기: Claude Code에서 /project-setup

# 세션 시작 hook 출력 앞에 붙는 짧은 이름(영어 소문자)
PROJECT_TAG="pum"

# GitHub 저장소 owner/name. 비우면 `gh repo view`로 알아낸다.
GH_REPO="unib35/Pum"

# Git 전략 · 컨벤션 — 설치할 때 기존 저장소(브랜치 · 커밋 이력 · commitlint 등)에서 감지한 값.
# 바꾸려면 docs/conventions/git.md도 함께(/project-setup). 이미 쓰는 도구가 있으면 그 도구가 기준이다.
#   github-flow: 기본 브랜치 하나에서 작업 브랜치 → PR
#   git-flow:    develop에서 작업 브랜치 → PR, 배포 브랜치(main)는 release · hotfix로만
#   trunk:       기본 브랜치에 작은 커밋을 바로(브랜치는 선택)
GIT_STRATEGY="github-flow"
BASE_BRANCH="main"         # 작업 브랜치를 만들고 PR을 보내는 곳
RELEASE_BRANCH="main"   # 배포 브랜치 (github-flow · trunk면 BASE와 같음)
# 1: BASE_BRANCH에 직접 push 허용(git.md 조건) · 0: 항상 PR  (trunk는 1)
DIRECT_PUSH="1"

# 브랜치 컨벤션
BRANCH_TYPES="feat fix docs chore"       # 허용 접두어(공백 구분). hotfix · release는 RELEASE_BRANCH에서 갈라짐
ISSUE_STYLE="github"         # github: <type>/<번호>-<slug> · jira: <type>/<ABC-123>-<slug> · none: <type>/<slug>
BRANCH_REGEX=''       # 비우면 위 값으로 만든다. 기존 규칙이 특이하면 정규식(ERE)을 직접

# 커밋 컨벤션
COMMIT_STYLE="conventional"       # conventional · gitmoji · jira(ABC-123: …) · free(형식 검사 안 함)
COMMIT_TYPES="feat fix docs chore revert refactor test ci perf style build"       # conventional일 때 허용 type
COMMIT_SCOPE="optional"       # optional · required
COMMIT_LANG="ko"         # ko: 요약에 한글 필수 · any: 검사 안 함
COMMIT_TOOL=""         # 감지한 기존 도구(commitlint · husky 등). 있으면 그 설정이 기준

# 기획 원본 — /project-setup · /design-sync 가 읽는다. 둘 다 비면 대화로 기획 초안을 만든다.
# Claude Design 프로젝트 링크 (https://claude.ai/design/p/<id>)
DESIGN_URL="https://claude.ai/design/p/e13de358-3eeb-4e97-b6a0-9dedc3eaf083"
# 로컬 기획 문서 경로(저장소 기준, 공백 구분). 예: "docs/spec"
SPEC_PATHS=""

# 이슈 본문에서 뽑아 안내할 연결 ID (grep -E). 예: REQ-012 · DEC-003 · UI-IOS-10t
REF_PATTERN='(REQ-[0-9]{3}|DEC-[0-9]{3}|UI-[A-Z]+-[0-9]+[a-z]*)'

# 연결 ID 접두어 → 찾을 문서 (공백으로 구분, "접두어=경로")
REF_DOCS="REQ=docs/requirements/traceability.md UI=docs/design/screen-index.md DEC=docs/design/decisions.md"

# 바뀐 경로 → 검증 영역. 한 줄에 "정규식(ERE, 공백 없이) 영역". 위에서부터 첫 일치.
# 아무 줄에도 안 맞으면 영역 other.
AREAS='
^\.claude/                  claude
^\.github/                  claude
^Pum/                       ios
^packages/design-tokens/    tokens
^packages/payroll-engine/   payroll
^supabase/                  db
^apps/android/              android
^apps/web/                  web
^docs/                      docs
\.md$                       docs
'

# 영역별 검증 — verify_<영역> 함수가 있으면 실행, 없으면 SKIP으로 보고한다.
# 종료 코드 0 = PASS. 출력은 로그 파일로 간다. 없는 명령을 성공 처리하지 않는다.
# 예시(주석 해제 후 수정):
# verify_web()  { npm --prefix apps/web test --silent && npm --prefix apps/web run typecheck --silent; }
# verify_ios()  { xcodebuild test -quiet -project App/App.xcodeproj -scheme App \
#                   -destination "platform=iOS Simulator,name=${SIM:-iPhone 17}" -parallel-testing-enabled NO; }
# verify_api()  { (cd server && go test ./...); }
#
# 시뮬레이터: PUM_SIM (기본 "iPhone 17"). 병렬 테스트는 끈다(켜면 시뮬레이터 복제 실패, 2026-10-12).
# PUM_DERIVED_DATA (선택): 여러 세션 · 에이전트가 같은 경로에서 동시에 빌드하면 기본 DerivedData를 같이 써서
#   「Failed to create a bundle instance … PumTests.xctest」가 난다(2026-10-12). 작업마다 다른 폴더를 준다.
pum_xcodebuild_test() {
  xcodebuild test -quiet -project Pum/Pum.xcodeproj -scheme Pum \
    -destination "platform=iOS Simulator,name=${PUM_SIM:-iPhone 17}" -parallel-testing-enabled NO \
    ${PUM_DERIVED_DATA:+-derivedDataPath "$PUM_DERIVED_DATA"} "$@"
}
verify_ios()    { pum_xcodebuild_test -only-testing:PumTests; }   # 단위 테스트(약 3–4분)
verify_ios_ui() { pum_xcodebuild_test; }                          # verify.sh ios-ui — UI 테스트 포함 전체
verify_tokens() { npm --prefix packages/design-tokens test --silent && npm --prefix packages/design-tokens run check --silent; }
# payroll · db · android · web: 테스트 명령 미정(docs/conventions/code.md 「테스트」) — SKIP으로 보고된다
#
# 아키텍처 검사 — /project-setup이 고른 아키텍처 프리셋(.claude/presets/architecture/)의 verify_arch를 붙인다.
# check.sh가 코드 영역을 찾으면 verify.sh <영역> arch 로 함께 돌린다.
