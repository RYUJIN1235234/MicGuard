import Foundation
import ServiceManagement
import Testing
@testable import MicGuard

final class FakeLoginService: LoginService {
    struct Refused: LocalizedError { var errorDescription: String? { "시스템이 거부함" } }
    var status: SMAppService.Status = .notRegistered
    var error: Error?
    var statusAfterCall: SMAppService.Status?

    func register() throws { try change(to: .enabled) }
    func unregister() throws { try change(to: .notRegistered) }
    private func change(to next: SMAppService.Status) throws {
        if let error {
            status = statusAfterCall ?? status
            throw error
        }
        status = statusAfterCall ?? next
    }
}

@MainActor
@Suite("MG-07 자동 실행 실패 안내")
struct LoginItemTests {
    let service = FakeLoginService()
    final class Alerts { var messages: [String] = [] }
    let alerts = Alerts()

    private func makeItem() -> LoginItem {
        LoginItem(service: service) { [alerts] in alerts.messages.append($0) }
    }

    @Test("등록이 거부되면 이유를 메뉴와 경고창에 보여 준다")
    func registerFailure() {
        service.error = FakeLoginService.Refused()
        let item = makeItem()
        item.toggle()
        #expect(item.problem == "자동 실행을 켜지 못했습니다: 시스템이 거부함")
        #expect(alerts.messages == [item.problem])
        #expect(item.title.contains("꺼짐"))
    }

    @Test("해제가 거부되면 켜짐으로 남고 이유를 보여 준다")
    func unregisterFailure() {
        service.status = .enabled
        service.error = FakeLoginService.Refused()
        let item = makeItem()
        item.toggle()
        #expect(item.problem == "자동 실행을 끄지 못했습니다: 시스템이 거부함")
        #expect(item.title.contains("켜짐"))
    }

    @Test("오류가 없어도 바뀌지 않았으면 알린다")
    func silentFailure() {
        service.statusAfterCall = .notFound
        let item = makeItem()
        item.toggle()
        #expect(item.problem != nil)
        #expect(alerts.messages.count == 1)
    }

    @Test("승인이 필요하면 오류 여부와 관계없이 승인 방법을 안내한다", arguments: [true, false])
    func approval(throwsError: Bool) {
        service.error = throwsError ? FakeLoginService.Refused() : nil
        service.statusAfterCall = .requiresApproval
        let item = makeItem()
        item.toggle()
        #expect(item.title.contains("승인 필요"))
        #expect(item.problem == nil)
        #expect(alerts.messages.count == 1)
        #expect(alerts.messages.first?.contains("시스템 설정") == true)
    }

    @Test("성공하면 조용히 바뀌고, 이전 오류는 지워진다")
    func success() {
        service.error = FakeLoginService.Refused()
        let item = makeItem()
        item.toggle()
        service.error = nil
        item.toggle()
        #expect(item.title.contains("켜짐"))
        #expect(item.problem == nil)
        #expect(alerts.messages.count == 1)
    }

    @Test("시스템 설정에서 승인하면 메뉴를 열 때 반영된다")
    func refresh() {
        service.status = .requiresApproval
        let item = makeItem()
        service.status = .enabled
        item.refresh()
        #expect(item.title.contains("켜짐"))
    }
}
