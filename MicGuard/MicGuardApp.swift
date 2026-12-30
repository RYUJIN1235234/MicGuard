import SwiftUI
import Combine
import CoreMediaIO
import CoreAudio
import AVFoundation
import ServiceManagement

class Monitor: ObservableObject {
    @Published private(set) var mic: DeviceState = .checking
    @Published private(set) var camera: DeviceState = .checking
    private var timer: Timer?
    init() {
        check()
        AVCaptureDevice.requestAccess(for: .video) { @Sendable [weak self] _ in
            DispatchQueue.main.async { self?.check() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.check()
        }
    }

    func check() {
        camera = StatusRules.camera(
            StatusRules.evaluate(ids: cameraIDs, isRunning: isCamRunning),
            permission: AVCaptureDevice.authorizationStatus(for: .video))
        mic = StatusRules.evaluate(ids: audioDeviceIDs) { id in
            try hasInput(id) ? try isAudioRunning(id) : nil
        }
    }

    private func require(_ status: OSStatus, _ action: String) throws {
        guard status == noErr else { throw ReadFailure(action: action, status: status) }
    }

    // ---------- 카메라 (CoreMediaIO) ----------
    private func cameraIDs() throws -> [CMIOObjectID] {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        try require(CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size),
                    "카메라 목록 읽기")
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        guard count > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        try require(CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &ids),
                    "카메라 목록 읽기")
        // 크기를 물은 뒤 장치가 빠졌을 수 있으므로 실제로 채워진 만큼만 쓴다.
        return Array(ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    private func isCamRunning(_ id: CMIOObjectID) throws -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
        var running: UInt32 = 0
        var used: UInt32 = 0
        try require(CMIOObjectGetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running),
                    "카메라 상태 읽기")
        return running != 0
    }

    // ---------- 마이크 (CoreAudio) ----------
    private func audioDeviceIDs() throws -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        try require(AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size),
                    "오디오 장치 목록 읽기")
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: count)
        try require(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids),
                    "오디오 장치 목록 읽기")
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private func hasInput(_ id: AudioObjectID) throws -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        try require(AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size),
                    "마이크 여부 확인")
        guard size > 0 else { return false }
        let data = UnsafeMutableRawPointer.allocate(byteCount: Int(size),
                        alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { data.deallocate() }
        try require(AudioObjectGetPropertyData(id, &addr, 0, nil, &size, data),
                    "마이크 여부 확인")
        let abl = UnsafeMutableAudioBufferListPointer(data.assumingMemoryBound(to: AudioBufferList.self))
        var channels = 0
        for buf in abl { channels += Int(buf.mNumberChannels) }
        return channels > 0
    }

    private func isAudioRunning(_ id: AudioObjectID) throws -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        try require(AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &running),
                    "마이크 상태 읽기")
        return running != 0
    }
}

@main
struct MicGuardApp: App {
    @StateObject private var monitor = Monitor()
    @State private var loginOn: Bool = (SMAppService.mainApp.status == .enabled)
    var body: some Scene {
        MenuBarExtra {
            Text(monitor.camera.menuText("카메라"))
            Text(monitor.mic.menuText("마이크"))
            Divider()
            Button(loginOn ? "로그인 시 자동 실행: 켜짐 ✅" : "로그인 시 자동 실행: 꺼짐") {
                toggleLogin()
            }
            Divider()
            Button("종료") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: StatusRules.iconName(camera: monitor.camera, mic: monitor.mic))
        }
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
