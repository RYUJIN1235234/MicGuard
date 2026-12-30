import AVFoundation
import CoreAudio
import CoreMediaIO

/// 장치를 읽는 일만 맡는다. 판단은 StatusRules가 한다. 테스트에서는 가짜로 바꿔 끼운다.
protocol DeviceReader {
    var cameraPermission: AVAuthorizationStatus { get }
    func requestCameraPermission(_ done: @escaping @Sendable () -> Void)
    func cameraIDs() throws -> [UInt32]
    func isCameraRunning(_ id: UInt32) throws -> Bool
    func audioDeviceIDs() throws -> [UInt32]
    func hasInput(_ id: UInt32) throws -> Bool
    func isAudioRunning(_ id: UInt32) throws -> Bool
}

struct SystemDeviceReader: DeviceReader {
    var cameraPermission: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    func requestCameraPermission(_ done: @escaping @Sendable () -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { @Sendable _ in done() }
    }

    private func require(_ status: OSStatus, _ action: String) throws {
        guard status == noErr else { throw ReadFailure(action: action, status: status) }
    }

    // ---------- 카메라 (CoreMediaIO) ----------
    func cameraIDs() throws -> [CMIOObjectID] {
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

    func isCameraRunning(_ id: CMIOObjectID) throws -> Bool {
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
    func audioDeviceIDs() throws -> [AudioObjectID] {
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

    func hasInput(_ id: AudioObjectID) throws -> Bool {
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
        return try Self.hasChannels(in: data, size: Int(size))
    }

    /// 크기를 물은 뒤 구성이 바뀌었을 수 있으므로 실제로 채워진 `size`바이트 안에서만 읽는다.
    /// 비었으면 입력이 없는 것이고, 내용이 잘렸으면 추측하지 않고 확인 실패로 처리한다.
    static func hasChannels(in data: UnsafeMutableRawPointer, size: Int) throws -> Bool {
        guard size > 0 else { return false }
        let truncated = ReadFailure(action: "마이크 여부 확인", status: kAudioHardwareBadPropertySizeError)
        guard size >= MemoryLayout<UInt32>.size else { throw truncated }
        let count = Int(data.load(as: UInt32.self))
        guard count > 0 else { return false }
        guard size >= AudioBufferList.sizeInBytes(maximumBuffers: count) else { throw truncated }
        let abl = UnsafeMutableAudioBufferListPointer(data.assumingMemoryBound(to: AudioBufferList.self))
        return abl.contains { $0.mNumberChannels > 0 }
    }

    func isAudioRunning(_ id: AudioObjectID) throws -> Bool {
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
