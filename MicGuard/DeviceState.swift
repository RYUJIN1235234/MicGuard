import AVFoundation

/// 카메라·마이크 한 종류의 상태. "확인하지 못함"을 "꺼짐"과 섞지 않기 위해 나눠 둔다.
enum DeviceState: Equatable {
    case checking
    case inUse
    case off
    case noDevice
    case unavailable(String)

    func menuText(_ name: String) -> String {
        switch self {
        case .checking: return "\(name)  ⚪️ 확인 중"
        case .inUse: return "\(name)  🔴 사용 중"
        case .off: return "\(name)  🟢 꺼짐"
        case .noDevice: return "\(name)  ⚪️ \(name) 없음"
        case .unavailable(let reason): return "\(name)  ⚠️ 확인 불가 (\(reason))"
        }
    }
}

/// 시스템 호출이 실패했을 때 던지는 오류.
struct ReadFailure: Error {
    let action: String
    let status: OSStatus
    var reason: String { "\(action) 실패, 오류 \(status)" }
}

enum StatusRules {
    /// 한 장치라도 사용 중이면 사용 중. 그 외에 하나라도 읽지 못했으면 확인 불가.
    /// `isRunning`이 nil을 돌려주면 감시 대상이 아닌 장치(예: 스피커)라는 뜻이다.
    static func evaluate(ids: () throws -> [UInt32],
                         isRunning: (UInt32) throws -> Bool?) -> DeviceState {
        do {
            var failure: Error?
            var found = false
            for id in try ids() {
                do {
                    guard let running = try isRunning(id) else { continue }
                    if running { return .inUse }
                    found = true
                } catch {
                    failure = failure ?? error
                }
            }
            if let failure { return unavailable(failure) }
            return found ? .off : .noDevice
        } catch {
            return unavailable(error)
        }
    }

    /// 권한이 없으면 카메라 목록이 비어 보일 수 있으므로 "꺼짐"이나 "없음"을 믿지 않는다.
    static func camera(_ state: DeviceState, permission: AVAuthorizationStatus) -> DeviceState {
        if state == .inUse { return state }
        switch permission {
        case .authorized: return state
        case .notDetermined: return .unavailable("카메라 권한 응답을 기다리는 중")
        case .denied: return .unavailable("카메라 권한이 꺼져 있음")
        case .restricted: return .unavailable("이 맥에서 카메라 권한이 제한됨")
        @unknown default: return .unavailable("카메라 권한을 알 수 없음")
        }
    }

    /// 카메라 > 마이크 > 확인 불가 > 확인 중 > 안전 순. 체크는 둘 다 실제로 확인됐을 때만 쓴다.
    static func iconName(camera: DeviceState, mic: DeviceState) -> String {
        if camera == .inUse { return "video.fill" }
        if mic == .inUse { return "mic.fill" }
        for state in [camera, mic] {
            if case .unavailable = state { return "exclamationmark.triangle.fill" }
        }
        if camera == .checking || mic == .checking { return "ellipsis.circle" }
        return "checkmark.circle.fill"
    }

    private static func unavailable(_ error: Error) -> DeviceState {
        .unavailable((error as? ReadFailure)?.reason ?? error.localizedDescription)
    }
}
