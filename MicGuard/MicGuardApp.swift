import SwiftUI
import Combine
import CoreMediaIO
import CoreAudio
import AVFoundation
import ServiceManagement

class Monitor: ObservableObject {
    @Published var micOn: Bool = false
    @Published var camOn: Bool = false
    private var timer: Timer?
    init() {
        AVCaptureDevice.requestAccess(for: .video) { _ in }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.check()
        }
    }

    func check() {
        camOn = cameraIDs().contains(where: { isCamRunning($0) })
        micOn = inputDeviceIDs().contains(where: { isAudioRunning($0) })
    }

    // ---------- 카메라 (CoreMediaIO) ----------
    private func cameraIDs() -> [CMIOObjectID] {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size)
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        guard count > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &ids)
        return ids
    }

    private func isCamRunning(_ id: CMIOObjectID) -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
        var running: UInt32 = 0
        var used: UInt32 = 0
        CMIOObjectGetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running)
        return running != 0
    }

    // ---------- 마이크 (CoreAudio) ----------
    private func inputDeviceIDs() -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size)
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: count)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids)
        return ids.filter { hasInput($0) }
    }

    private func hasInput(_ id: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size)
        guard size > 0 else { return false }
        let data = UnsafeMutableRawPointer.allocate(byteCount: Int(size),
                        alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { data.deallocate() }
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, data)
        let abl = UnsafeMutableAudioBufferListPointer(data.assumingMemoryBound(to: AudioBufferList.self))
        var channels = 0
        for buf in abl { channels += Int(buf.mNumberChannels) }
        return channels > 0
    }

    private func isAudioRunning(_ id: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &running)
        return running != 0
    }
}

@main
struct MicGuardApp: App {
    @StateObject private var monitor = Monitor()
    @State private var loginOn: Bool = (SMAppService.mainApp.status == .enabled)
    var body: some Scene {
        MenuBarExtra {
            Text("카메라  " + (monitor.camOn ? "🔴 사용 중" : "🟢 꺼짐"))
            Text("마이크  " + (monitor.micOn ? "🔴 사용 중" : "🟢 꺼짐"))
            Divider()
            Button(loginOn ? "로그인 시 자동 실행: 켜짐 ✅" : "로그인 시 자동 실행: 꺼짐") {
                toggleLogin()
            }
            Divider()
            Button("종료") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: iconName)
        }
    }
    // 아이콘: 카메라 > 마이크 > 안전 순으로 표시 (카메라가 안 묻히게)
    var iconName: String {
        if monitor.camOn { return "video.fill" }
        if monitor.micOn { return "mic.fill" }
        return "checkmark.circle.fill"
    }

    func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            print("자동 실행 설정 오류: \(error)")
        }
        loginOn = (SMAppService.mainApp.status == .enabled)
    }
}
