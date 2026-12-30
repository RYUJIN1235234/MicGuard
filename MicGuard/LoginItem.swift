import AppKit
import Combine
import ServiceManagement

/// 자동 실행 등록 창구. 테스트에서는 실패하는 가짜로 바꿔 끼운다.
protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

struct SystemLoginService: LoginService {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}

/// 로그인 시 자동 실행 설정. 실패하면 이유를 메뉴와 경고창으로 알린다.
class LoginItem: ObservableObject {
    @Published private(set) var status: SMAppService.Status
    @Published private(set) var problem: String?
    private let service: LoginService
    private let alert: (String) -> Void

    init(service: LoginService = SystemLoginService(),
         alert: @escaping (String) -> Void = LoginItem.showAlert) {
        self.service = service
        self.alert = alert
        status = service.status
    }

    var title: String {
        switch status {
        case .enabled: return "로그인 시 자동 실행: 켜짐 ✅"
        case .requiresApproval: return "로그인 시 자동 실행: 승인 필요 ⚠️"
        default: return "로그인 시 자동 실행: 꺼짐"
        }
    }

    func toggle() {
        problem = nil
        let turnOff = service.status == .enabled
        do {
            if turnOff { try service.unregister() } else { try service.register() }
            status = service.status
            // 오류 없이 끝나도 실제로 바뀌지 않았으면 실패로 본다.
            if status != .requiresApproval, turnOff == (status == .enabled) {
                problem = failureText(turnOff, "설정이 바뀌지 않았습니다")
            }
        } catch {
            status = service.status
            // 승인 대기 중에는 등록이 오류를 내기도 하므로 오류 대신 승인 안내를 보여 준다.
            if status != .requiresApproval {
                problem = failureText(turnOff, error.localizedDescription)
            }
        }
        if status == .requiresApproval {
            alert("자동 실행을 켜려면 시스템 설정 → 일반 → 로그인 항목에서 MicGuard를 허용해 주세요.")
        } else if let problem {
            alert(problem)
        }
    }

    /// 시스템 설정에서 바꾼 내용을 메뉴를 열 때 다시 읽는다.
    func refresh() {
        let latest = service.status
        guard latest != status else { return }
        status = latest
        problem = nil
    }

    private func failureText(_ turnOff: Bool, _ reason: String) -> String {
        "자동 실행을 \(turnOff ? "끄지" : "켜지") 못했습니다: \(reason)"
    }

    private static func showAlert(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "로그인 시 자동 실행"
        alert.informativeText = message
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
