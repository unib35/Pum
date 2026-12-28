import PhotosUI
import SwiftData
import SwiftUI

// MVP 직원 탭(DEC-032 · DEC-033): 1ac 목록 → 20b · 20c · 20d 직접 등록. 화면은 확정 디자인 그대로, 값만 저장소에서.

/// 1ac — 저장된 직원
struct SoloStaffListScreen: View {
    let router: AppRouter
    @Environment(SoloRegisterFlow.self) private var flow
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]
    @Query(sort: \Employee.createdAt) private var employees: [Employee]

    var body: some View {
        StaffListView(roster: roster, onMember: { member in
            if let employee = employees.first(where: { "\($0.persistentModelID)" == member.id }) {
                router.navigate(.solo(.staffDetail(employee.persistentModelID)))
            }
        }, onAdd: {
            flow.reset()
            router.navigate(.solo(.registerBasic))
        }, notice: wageNotice, onNotice: {
            router.navigate(.solo(.wageYearTransition()))
        })
    }

    private var workplaceEmployees: [Employee] {
        employees.filter { $0.workplace?.persistentModelID == workplaces.first?.persistentModelID }
    }

    /// 새해 최저임금보다 적게 받는 직원이 있으면 목록 위에 알린다(DEC-035)
    private var wageNotice: StaffListNotice? {
        let year = SoloWageTransition.targetYear(today: SeoulDayKey.from(.now))
        return SoloWageTransition.notice(SoloWageTransition.plan(workplaceEmployees, year: year))
    }

    private var roster: StaffRoster {
        let workplace = workplaces.first
        let today = SeoulDayKey.from(.now)
        let members = workplaceEmployees
            .filter { $0.leaveDayKey.map { $0 >= today } ?? true }
            .map { Self.member($0, today: today) }
        return StaffRoster(
            workplaceName: workplace?.name ?? "", workplaceInitial: workplace?.initial ?? "",
            headcount: members.count, contractedCount: 0, awaitingCount: 0, invitedCount: 0,
            members: members, isSolo: true)
    }

    static func member(_ employee: Employee, today: Int) -> StaffMember {
        let terms = employee.terms(on: today) ?? employee.terms(on: .max)
        return StaffMember(
            id: "\(employee.persistentModelID)", name: employee.name, colorIndex: employee.colorIndex,
            status: .contracted, daysText: terms.map { SoloFormat.weekdays($0.workWeekdays) },
            startHour: 0, endHour: 0, note: employee.memo.isEmpty ? nil : employee.memo,
            healthCertDaysLeft: nil, healthCertWarning: false, hourlyWage: terms?.amount, showsCallButton: false,
            hoursTextOverride: terms.map { SoloFormat.hours(start: $0.startMinute, end: $0.endMinute) },
            spokenHoursOverride: terms.map { SoloFormat.spokenHours(start: $0.startMinute, end: $0.endMinute) },
            wageUnit: terms?.wageType == .monthly ? "원/월" : "원/h",
            showsStatus: false)
    }
}

/// 20b — 이름 · 휴대폰(선택) · 입사일
struct SoloRegisterBasicScreen: View {
    let router: AppRouter
    @Environment(SoloRegisterFlow.self) private var flow
    @State private var pickingHireDate = false

    var body: some View {
        DirectRegisterBasicView(
            state: DirectRegisterBasicState(name: flow.name, phone: flow.phone, birthDate: "",
                                            startDate: SoloFormat.date(flow.hireDayKey), isSolo: true),
            onBack: router.back,
            onPickStartDate: { pickingHireDate = true },
            onNext: { value, done in
                flow.name = value.name
                flow.phone = value.phone
                done()
                router.navigate(.solo(.registerTerms))
            })
        .soloDaySheet(isPresented: $pickingHireDate, title: DirectRegisterBasicState.startDateTitle,
                      dayKey: Binding(get: { flow.hireDayKey }, set: { flow.hireDayKey = $0 }))
    }
}

/// 20c — 시급 · 월급, 요일, 시간
struct SoloRegisterTermsScreen: View {
    let router: AppRouter
    @Environment(SoloRegisterFlow.self) private var flow
    @State private var editingSchedule = false

    var body: some View {
        let year = MinimumWage.year(hireDayKey: flow.hireDayKey, today: SeoulDayKey.from(.now))
        let minimum = MinimumWage.hourly(year: year)
        DirectRegisterTermsView(
            state: DirectRegisterTermsState(
                hourlyWage: flow.amount, weekdays: flow.weekdays, minimumWage: minimum,
                minimumWageText: "\(year) 최저 \(DirectRegisterTermsState.won(minimum))",
                timeRangeText: PumFormat.timeRange(SoloFormat.clock(flow.hours.startMinutes), SoloFormat.clock(flow.hours.endMinutes)),
                breakAndDurationText: SoloFormat.breakAndDuration(
                    start: flow.hours.startMinutes, end: flow.hours.endMinutes, breakMinutes: flow.hours.breakMinutes),
                paydayText: "", deductionText: "", accountValueText: "",
                isSolo: true, isMonthly: flow.isMonthly),
            onBack: router.back,
            onEditHours: { weekdays in
                flow.weekdays = weekdays
                editingSchedule = true
            },
            onNext: { value, done in
                flow.amount = value.hourlyWage
                flow.weekdays = Set(value.weekdays)
                flow.isMonthly = value.isMonthly
                done()
                router.navigate(.solo(.registerContract))
            })
        .pumBottomSheet(isPresented: $editingSchedule) { // 27h(DEC-038)
            WorkScheduleSheet(name: flow.name, schedule: flow.schedule, onCancel: { editingSchedule = false }, onConfirm: { schedule in
                flow.schedule = schedule
                editingSchedule = false
            })
        }
    }
}

/// 20d — 계약서 사진(선택) → 등록
struct SoloRegisterContractScreen: View {
    let router: AppRouter
    @Environment(SoloRegisterFlow.self) private var flow
    @Environment(\.modelContext) private var context
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]
    @State private var picking = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var registering: Task<Void, Never>?
    @State private var failed = false

    var body: some View {
        DirectRegisterContractView(
            state: DirectRegisterContractState(
                photos: flow.photos.enumerated().map { i, p in .init(id: p.id.uuidString, name: "계약서 \(i + 1)쪽") },
                method: .photo, copyGiven: false, isSolo: true),
            onBack: router.back,
            onAddPhoto: { picking = true },
            onRegister: { _, done in
                registering = Task {
                    guard await flow.photosLoaded() else { return done() }
                    if register() {
                        flow.reset()
                        router.backToRoot()
                    } else {
                        failed = true
                        done()
                    }
                }
            })
        .onDisappear { registering?.cancel() } // 사진을 기다리다 뒤로 가면 등록하지 않는다
        .photosPicker(isPresented: $picking, selection: $picked, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            flow.loadPhotos {
                var loaded: [Data?] = []
                for item in items { loaded.append(try? await item.loadTransferable(type: Data.self)) }
                return loaded
            }
        }
        .alert("저장하지 못했어요", isPresented: $failed) {
            Button("확인", role: .cancel) {}
        } message: {
            Text("잠시 후 다시 눌러 주세요")
        }
        .alert(PumStateCopy.readFailed.title, isPresented: Binding(get: { flow.photoLoadFailed },
                                                                   set: { flow.photoLoadFailed = $0 })) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(PumStateCopy.readFailed.reason)
        }
    }

    private func register() -> Bool {
        guard let workplace = workplaces.first else { return false }
        let useCase = RegisterEmployeeUseCase(
            employees: SwiftDataEmployeeRepository(context: context),
            workDays: SwiftDataWorkDayRepository(context: context))
        return (try? useCase.execute(flow.registration, in: workplace)) != nil
    }
}

// MARK: - 날짜 고르기(디자인 없음 — 시스템 달력)

extension View {
    /// `days`가 있으면 그 안의 날만 고를 수 있다.
    func soloDaySheet(isPresented: Binding<Bool>, title: String, dayKey: Binding<Int>,
                      in days: ClosedRange<Int>? = nil) -> some View {
        pumBottomSheet(isPresented: isPresented) {
            SoloDaySheet(title: title, dayKey: dayKey, days: days) { isPresented.wrappedValue = false }
        }
    }
}

private struct SoloDaySheet: View {
    let title: String
    @Binding var dayKey: Int
    let days: ClosedRange<Int>?
    let onDone: () -> Void

    private var selection: Binding<Date> {
        Binding(get: { SeoulDayKey.date(dayKey) ?? .now }, set: { dayKey = SeoulDayKey.from($0) })
    }

    private var dates: ClosedRange<Date> {
        guard let days else { return .distantPast ... .distantFuture }
        let first = SeoulDayKey.date(days.lowerBound) ?? .distantPast
        let lastDay = SeoulDayKey.date(days.upperBound)
        let last = lastDay.flatMap { SeoulDayKey.calendar.date(byAdding: .day, value: 1, to: $0) }
            .map { $0.addingTimeInterval(-1) } ?? .distantFuture
        return first ... max(first, last)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PumTokens.Space.s12) {
            Text(title).pumText(.headline).foregroundStyle(PumColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            DatePicker(title, selection: selection, in: dates, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.timeZone, SeoulDayKey.timeZone)
                .environment(\.locale, Locale(identifier: "ko_KR"))
                .tint(PumColor.accent)
            PumButton(title: "완료", action: onDone)
        }
        .padding(.horizontal, PumTokens.Size.screenPad)
        .padding(.bottom, PumTokens.Space.s12)
    }
}
