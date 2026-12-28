// DEC-031 · DEC-033 — MVP 직원 등록 · 목록 문구
import Foundation
import Testing
@testable import Pum

struct SoloFormatTests {
    @Test func 요일_표기() {
        #expect(SoloFormat.weekdays([1, 3, 5]) == "월·수·금")
        #expect(SoloFormat.weekdays([1, 2, 3, 4, 5]) == "월–금")
        #expect(SoloFormat.weekdays([6, 7]) == "토·일")
        #expect(SoloFormat.weekdays([]) == "")
    }

    @Test func 시간_표기() {
        #expect(SoloFormat.hours(start: 1020, end: 1320) == "17–22")
        #expect(SoloFormat.hours(start: 570, end: 1080) == "09:30–18")
        #expect(SoloFormat.hours(start: 1320, end: 1560) == "22–02")
        #expect(SoloFormat.breakAndDuration(start: 1020, end: 1320, breakMinutes: 30) == "휴게 30분 · 하루 4시간 30분")
        #expect(SoloFormat.breakAndDuration(start: 540, end: 600, breakMinutes: 0) == "휴게 없음 · 하루 1시간")
    }

    @Test func 날짜_표기() {
        #expect(SoloFormat.date(20260701) == "2026. 7. 1 수")
    }

    @Test func 최저임금() {
        #expect(MinimumWage.hourly(year: 2026) == 10_320)
        #expect(MinimumWage.hourly(year: 2027) == 10_700)
        #expect(MinimumWage.hourly(year: 2030) == 10_700) // 고시 전에는 마지막 값
    }

    @Test func 최저임금_적용_해는_등록하는_날_기준() {
        #expect(MinimumWage.year(hireDayKey: 20230301, today: 20261213) == 2026)
        #expect(MinimumWage.year(hireDayKey: 20270102, today: 20261213) == 2027)
    }
}

struct SoloRegisterStateTests {
    @Test func 휴대폰은_MVP에서_선택() {
        let draft = DirectRegisterBasicDraft(name: "김민지", phone: "")
        #expect(!DirectRegisterBasicState.empty.canProceed(draft))
        var solo = DirectRegisterBasicState.empty
        solo.isSolo = true
        #expect(solo.canProceed(draft))
        #expect(!solo.canProceed(.init(name: " ", phone: "")))
    }

    @Test func 월급은_최저시급_곱하기_209와_비교() {
        let state = DirectRegisterTermsState.soloSample
        var draft = DirectRegisterTermsDraft(hourlyWage: 10_320 * 209, weekdays: [1], isMonthly: true)
        #expect(state.minimumAmount(draft) == 2_156_880)
        #expect(state.canProceed(draft))
        #expect(state.minimumText(draft) == "최저 월 2,156,880원")
        draft.hourlyWage -= 1
        #expect(state.isBelowMinimum(draft))
        #expect(!state.canProceed(draft))
        #expect(state.value(draft).isMonthly)
    }

    @Test func 계약서_사진은_MVP에서_선택() {
        let empty = DirectRegisterContractState.empty
        #expect(!empty.canRegister(empty.initialDraft))
        let solo = DirectRegisterContractState(photos: [], method: .photo, copyGiven: false, isSolo: true)
        #expect(solo.canRegister(solo.initialDraft))
    }
}

@MainActor
struct RegisterEmployeeUseCaseTests {
    private func registration(hire: Int) -> EmployeeRegistration {
        EmployeeRegistration(name: "김민지", phone: nil, hireDayKey: hire, wageType: .monthly, amount: 2_200_000,
                             weekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080, breakMinutes: 60,
                             contractPhotos: [Data([1, 2, 3])])
    }

    @Test func 직원_조건_사진을_저장하고_이번_달을_채운다() throws {
        let store = try DataTestStore()
        let workplace = try store.workplaces.create(name: "품카페", isFiveOrMore: false, deduction: .none, payday: 10)
        let useCase = RegisterEmployeeUseCase(employees: store.employees, workDays: store.workDays, today: { 20261019 })

        let employee = try useCase.execute(registration(hire: 20261001), in: workplace)

        #expect(employee.workplace?.name == "품카페")
        let terms = try #require(employee.terms(on: 20261019))
        #expect(terms.wageType == .monthly)
        #expect(terms.amount == 2_200_000)
        #expect(employee.contractPhotos?.count == 1)
        // 2026년 10월 평일 22일
        #expect(try store.workDays.days(of: employee, year: 2026, month: 10).count == 22)
    }

    @Test func 입사_전이면_근무를_채우지_않는다() throws {
        let store = try DataTestStore()
        let workplace = try store.workplaces.create(name: "품카페", isFiveOrMore: false, deduction: .none, payday: 10)
        let useCase = RegisterEmployeeUseCase(employees: store.employees, workDays: store.workDays, today: { 20261019 })

        let employee = try useCase.execute(registration(hire: 20261101), in: workplace)

        #expect(try store.workDays.days(of: employee, year: 2026, month: 10).isEmpty)
    }

    @Test func 목록_행_문구() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        let member = SoloStaffListScreen.member(employee, today: 20261019)
        #expect(member.scheduleText == "월–금 09–18")
        #expect(member.wageText == "10,320")
        #expect(member.wageUnit == "원/h")
        #expect(!member.showsStatus)
        #expect(member.accessibilityText == "김민지, 월–금 오전 9시부터 오후 6시, 시급 10,320원")
    }

    @Test func 목록_행은_분과_자정_넘김까지_읽는다() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20261001, wageType: .hourly, amount: 10_320,
                                               workWeekdays: [5, 6], startMinute: 1290, endMinute: 1560,
                                               breakMinutes: 30), to: employee)
        let member = SoloStaffListScreen.member(employee, today: 20261019)
        #expect(member.scheduleText == "금·토 21:30–02")
        #expect(member.accessibilityText == "김민지, 금·토 오후 9시 30분부터 오전 2시, 시급 10,320원")
    }
}

/// #495 — 20c 금액 기본값은 입사일의 해 최저임금을 따른다
@MainActor
struct SoloRegisterFlowTests {
    private let thisYear = SeoulDayKey.year(SeoulDayKey.from(.now))

    @Test func 손대지_않은_금액은_입사일_해의_최저임금으로() {
        let flow = SoloRegisterFlow()
        #expect(flow.amount == MinimumWage.hourly(year: thisYear))
        flow.hireDayKey = SeoulDayKey.make(year: thisYear + 1, month: 1, day: 2)
        #expect(flow.amount == MinimumWage.hourly(year: thisYear + 1))
        flow.hireDayKey = SeoulDayKey.make(year: thisYear - 1, month: 3, day: 1) // 지난 입사일은 올해 최저
        #expect(flow.amount == MinimumWage.hourly(year: thisYear))
    }

    @Test func 고친_금액은_그대로() {
        let flow = SoloRegisterFlow()
        flow.amount = 12_000
        flow.hireDayKey = SeoulDayKey.make(year: thisYear + 1, month: 1, day: 2)
        #expect(flow.amount == 12_000)
    }

    /// #502 — 늦게 온 사진이 다음 직원 등록(같은 흐름 객체)에 붙던 일
    @Test func 등록을_마친_뒤_늦게_온_사진은_붙이지_않는다() async {
        let flow = SoloRegisterFlow()
        let (gate, open) = AsyncStream<Void>.makeStream()
        flow.loadPhotos {
            for await _ in gate { break }
            return [Data([1])]
        }
        flow.reset()
        open.yield()
        #expect(await flow.photosLoaded())
        #expect(flow.photos.isEmpty)
    }

    @Test func 등록_전에_불러오는_사진을_기다린다() async {
        let flow = SoloRegisterFlow()
        flow.loadPhotos { [Data([1]), Data([2])] }
        flow.loadPhotos { [Data([3])] }
        #expect(await flow.photosLoaded())
        #expect(flow.photos.map(\.data) == [Data([1]), Data([2]), Data([3])])
    }

    // MARK: 사진 일부 실패 · 기다리는 중 그만두기(#526)

    @Test func 못_불러온_사진이_있으면_확인할_때까지_등록하지_않는다() async {
        let flow = SoloRegisterFlow()
        flow.loadPhotos { [Data([1]), nil, Data([3])] }
        #expect(await !flow.photosLoaded())
        #expect(flow.photoLoadFailed)
        #expect(flow.photos.map(\.data) == [Data([1]), Data([3])]) // 불러온 사진은 남긴다

        flow.photoLoadFailed = false // 알림을 확인했다
        #expect(await flow.photosLoaded())
    }

    @Test(arguments: [true, false]) func 사진을_기다리는_동안_그만두면_등록하지_않는다(goesBack: Bool) async {
        let flow = SoloRegisterFlow()
        flow.name = "김하나"
        let (gate, open) = AsyncStream<Void>.makeStream()
        flow.loadPhotos {
            for await _ in gate { break }
            return [Data([1])]
        }
        let (pressed, press) = AsyncStream<Void>.makeStream()
        let ready = Task { // 등록을 눌렀다
            press.yield()
            return await flow.photosLoaded()
        }
        for await _ in pressed { break }
        if goesBack { ready.cancel() } else { flow.reset() } // 20d를 떠났다 · 새 등록을 시작했다
        open.yield()
        #expect(await !ready.value)
        #expect(flow.photos.count == (goesBack ? 1 : 0)) // 뒤로만 갔으면 고른 사진은 남는다
    }
}
