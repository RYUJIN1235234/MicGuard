import SwiftUI
import Combine
import ServiceManagement

class Monitor: ObservableObject {
    @Published private(set) var mic: DeviceState = .checking
    @Published private(set) var camera: DeviceState = .checking
    private let reader: DeviceReader
    private var timer: Timer?

    init(reader: DeviceReader = SystemDeviceReader()) {
        self.reader = reader
        check()
        reader.requestCameraPermission { [weak self] in
            DispatchQueue.main.async { self?.check() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.check()
        }
    }

    func check() {
        camera = StatusRules.camera(
            StatusRules.evaluate(ids: reader.cameraIDs, isRunning: reader.isCameraRunning),
            permission: reader.cameraPermission)
        mic = StatusRules.evaluate(ids: reader.audioDeviceIDs) { id in
            try reader.hasInput(id) ? try reader.isAudioRunning(id) : nil
        }
    }
}

@main
struct MicGuardApp: App {
    @StateObject private var monitor = Monitor()
    @StateObject private var login = LoginItem()

    var body: some Scene {
        MenuBarExtra {
            Text(monitor.camera.menuText("카메라"))
            Text(monitor.mic.menuText("마이크"))
            Divider()
            Button(login.title) { login.toggle() }
            if login.status == .requiresApproval {
                Button("시스템 설정에서 자동 실행 승인하기…") {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
            if let problem = login.problem { Text("⚠️ " + problem) }
            Divider()
            Button("종료") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: StatusRules.iconName(camera: monitor.camera, mic: monitor.mic))
                .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
                    login.refresh()
                }
        }
    }
}
