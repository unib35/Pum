import Foundation
import Observation

/// 직접 등록 20b → 20c → 20d 사이에 값을 모아 둔다. 등록하거나 처음 화면으로 돌아가면 비운다.
@MainActor @Observable
final class SoloRegisterFlow {
    struct Photo: Identifiable, Equatable {
        let id = UUID()
        let data: Data
    }

    var name = ""
    var phone = ""
    var hireDayKey = SeoulDayKey.from(.now) {
        didSet { followMinimumWage(from: oldValue) }
    }
    var isMonthly = false
    var amount = MinimumWage.hourly(year: SeoulDayKey.year(SeoulDayKey.from(.now)))
    var weekdays: Set<Int> = [1, 2, 3, 4, 5]
    var hours = PumTimeRangeValue(startMinutes: 9 * 60, endMinutes: 18 * 60, breakMinutes: 60)
    var photos: [Photo] = []
    /// 등록 한 번을 가리킨다. 비우면 바뀌어, 그 전에 시작한 사진 불러오기는 붙지 않는다(#502).
    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var photoLoading: Task<Void, Never>?

    /// 사진을 순서대로 불러와 이 등록에 붙인다. 다 오기 전에 비우면 버린다.
    func loadPhotos(_ load: @escaping () async -> [Data]) {
        let session = self.session
        let previous = photoLoading
        photoLoading = Task {
            await previous?.value
            let loaded = await load()
            guard session == self.session else { return }
            photos.append(contentsOf: loaded.map { Photo(data: $0) })
        }
    }

    /// 등록 직전에 불러오는 중인 사진을 기다린다.
    func photosLoaded() async {
        await photoLoading?.value
    }

    func reset() {
        let fresh = SoloRegisterFlow()
        name = fresh.name
        phone = fresh.phone
        hireDayKey = fresh.hireDayKey
        isMonthly = fresh.isMonthly
        amount = fresh.amount
        weekdays = fresh.weekdays
        hours = fresh.hours
        photos = []
        session = UUID()
    }

    /// 금액을 손대지 않았으면(그 해 최저 그대로) 바뀐 입사일의 해 최저임금으로 맞춘다(#495)
    private func followMinimumWage(from oldHireDayKey: Int) {
        let today = SeoulDayKey.from(.now)
        let before = MinimumWage.hourly(year: MinimumWage.year(hireDayKey: oldHireDayKey, today: today))
        guard !isMonthly, amount == before else { return }
        amount = MinimumWage.hourly(year: MinimumWage.year(hireDayKey: hireDayKey, today: today))
    }

    var registration: EmployeeRegistration {
        EmployeeRegistration(
            name: name, phone: phone.isEmpty ? nil : phone, hireDayKey: hireDayKey,
            wageType: isMonthly ? .monthly : .hourly, amount: amount, weekdays: weekdays,
            startMinute: hours.startMinutes, endMinute: hours.endMinutes, breakMinutes: hours.breakMinutes,
            contractPhotos: photos.map(\.data))
    }
}
