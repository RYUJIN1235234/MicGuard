import AppKit
import AVFoundation
import CoreAudio
import Testing
@testable import MicGuard

/// 실제 장치 대신 정해 둔 결과를 돌려주는 가짜.
final class FakeReader: DeviceReader {
    typealias Reading = Result<Bool, ReadFailure>
    static let failure = ReadFailure(action: "읽기", status: -50)

    var cameraPermission: AVAuthorizationStatus = .authorized
    var cameraList: Result<[UInt32], ReadFailure> = .success([])
    var cameras: [UInt32: Reading] = [:] { didSet { cameraList = .success(cameras.keys.sorted()) } }
    var audioList: Result<[UInt32], ReadFailure> = .success([])
    var inputs: [UInt32: Reading] = [:]
    var audio: [UInt32: Reading] = [:] { didSet { audioList = .success(audio.keys.sorted()) } }

    func requestCameraPermission(_ done: @escaping @Sendable () -> Void) {}
    func cameraIDs() throws -> [UInt32] { try cameraList.get() }
    func isCameraRunning(_ id: UInt32) throws -> Bool { try cameras[id]!.get() }
    func audioDeviceIDs() throws -> [UInt32] { try audioList.get() }
    func hasInput(_ id: UInt32) throws -> Bool { try (inputs[id] ?? .success(true)).get() }
    func isAudioRunning(_ id: UInt32) throws -> Bool { try audio[id]!.get() }
}

private let unread = DeviceState.unavailable("읽기 실패, 오류 -50")
private let check = "checkmark.circle.fill"
private let warning = "exclamationmark.triangle.fill"

@MainActor
@Suite("MG-01 / MG-08 상태 판단")
struct DeviceStateTests {
    let reader = FakeReader()

    private func icon(_ monitor: Monitor) -> String {
        StatusRules.iconName(camera: monitor.camera, mic: monitor.mic)
    }

    @Test("목록을 읽지 못하면 확인 불가이고 체크 아이콘이 아니다")
    func listFailure() {
        reader.cameraList = .failure(FakeReader.failure)
        reader.audioList = .failure(FakeReader.failure)
        let monitor = Monitor(reader: reader)
        #expect(monitor.camera == unread)
        #expect(monitor.mic == unread)
        #expect(icon(monitor) == warning)
        #expect(monitor.camera.menuText("카메라") == "카메라  ⚠️ 확인 불가 (읽기 실패, 오류 -50)")
    }

    @Test("장치 하나의 상태를 읽지 못하면 나머지가 꺼져 있어도 확인 불가")
    func deviceFailure() {
        reader.cameras = [1: .success(false), 2: .failure(FakeReader.failure)]
        reader.audio = [1: .failure(FakeReader.failure), 2: .success(false)]
        let monitor = Monitor(reader: reader)
        #expect(monitor.camera == unread)
        #expect(monitor.mic == unread)
    }

    @Test("한 장치라도 사용 중이면 다른 장치 확인이 실패해도 사용 중")
    func inUseWinsOverFailure() {
        reader.cameras = [1: .failure(FakeReader.failure), 2: .success(true)]
        reader.audio = [1: .failure(FakeReader.failure), 2: .success(true)]
        let monitor = Monitor(reader: reader)
        #expect(monitor.camera == .inUse)
        #expect(monitor.mic == .inUse)
    }

    @Test("마이크인지 확인하지 못한 장치가 있으면 확인 불가")
    func inputCheckFailure() {
        reader.audio = [1: .success(false)]
        reader.inputs = [1: .failure(FakeReader.failure)]
        #expect(Monitor(reader: reader).mic == unread)
    }

    @Test("권한이 없으면 목록이 비어 있든 꺼져 있든 안전하다고 하지 않는다",
          arguments: [AVAuthorizationStatus.denied, .restricted, .notDetermined])
    func noPermission(_ permission: AVAuthorizationStatus) {
        reader.cameraPermission = permission
        for cameras: [UInt32: FakeReader.Reading] in [[:], [1: .success(false)]] {
            reader.cameras = cameras
            let monitor = Monitor(reader: reader)
            guard case .unavailable = monitor.camera else {
                Issue.record("\(monitor.camera)")
                continue
            }
            #expect(icon(monitor) == warning)
        }
    }

    @Test("권한이 없어도 사용 중인 것이 보이면 사용 중")
    func inUseWithoutPermission() {
        reader.cameraPermission = .denied
        reader.cameras = [1: .success(true)]
        #expect(Monitor(reader: reader).camera == .inUse)
    }

    @Test("장치가 없으면 확인 불가가 아니라 없음")
    func noDevices() {
        reader.audio = [1: .success(true)]
        reader.inputs = [1: .success(false)] // 소리가 나는 스피커
        let monitor = Monitor(reader: reader)
        #expect(monitor.camera == .noDevice)
        #expect(monitor.mic == .noDevice)
        #expect(monitor.camera.menuText("카메라").contains("카메라 없음"))
        #expect(icon(monitor) == check)
    }

    @Test("모두 읽었고 쓰는 곳이 없을 때만 꺼짐")
    func off() {
        reader.cameras = [1: .success(false)]
        reader.audio = [1: .success(false)]
        let monitor = Monitor(reader: reader)
        #expect(monitor.camera == .off)
        #expect(monitor.mic == .off)
        #expect(icon(monitor) == check)
    }

    @Test("아이콘은 카메라 > 마이크 > 확인 불가 > 확인 중 순")
    func iconPriority() {
        #expect(StatusRules.iconName(camera: .inUse, mic: .inUse) == "video.fill")
        #expect(StatusRules.iconName(camera: unread, mic: .inUse) == "mic.fill")
        #expect(StatusRules.iconName(camera: .off, mic: unread) == warning)
        #expect(StatusRules.iconName(camera: .checking, mic: .off) == "ellipsis.circle")
        #expect(StatusRules.iconName(camera: .off, mic: .checking) == "ellipsis.circle")
    }

    @Test("MG-S2: 메뉴가 열려 있는 동안에도 상태가 바뀐다")
    func updatesWhileMenuIsOpen() {
        _ = NSApplication.shared // 메뉴 추적 모드를 공통 모드에 등록한다
        reader.cameras = [1: .success(false)]
        let monitor = Monitor(reader: reader)
        reader.cameras = [1: .success(true)]
        let deadline = Date().addingTimeInterval(3)
        while monitor.camera != .inUse, Date() < deadline {
            RunLoop.main.run(mode: .eventTracking, before: Date().addingTimeInterval(0.1))
            Thread.sleep(forTimeInterval: 0.01) // 이 모드에 타이머가 없으면 run이 곧바로 돌아온다
        }
        #expect(monitor.camera == .inUse)
    }

    @Test("Monitor가 해제되면 타이머도 멈춘다")
    func timerStopsOnRelease() throws {
        var monitor: Monitor? = Monitor(reader: reader)
        weak let released = monitor
        let timer = try #require(monitor?.timer)
        #expect(timer.isValid)
        monitor = nil
        #expect(released == nil)
        #expect(!timer.isValid)
    }

    @Test("입력 구성이 읽는 사이에 줄어들면 채워진 만큼만 믿는다")
    func inputConfigurationSize() throws {
        let list = AudioBufferList.allocate(maximumBuffers: 2)
        defer { free(list.unsafeMutablePointer) }
        list[0] = AudioBuffer(mNumberChannels: 0, mDataByteSize: 0, mData: nil)
        list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil)
        let data = UnsafeMutableRawPointer(list.unsafeMutablePointer)
        let full = AudioBufferList.sizeInBytes(maximumBuffers: 2)
        #expect(try SystemDeviceReader.hasChannels(in: data, size: full))
        #expect(try !SystemDeviceReader.hasChannels(in: data, size: 0))
        for size in [2, 4, full - 1] {
            #expect(throws: ReadFailure.self) { try SystemDeviceReader.hasChannels(in: data, size: size) }
        }
        list.count = 0
        #expect(try !SystemDeviceReader.hasChannels(in: data, size: 4))
    }

    @Test("이 맥의 실제 장치를 읽어도 오류가 없다")
    func systemReader() throws {
        let system = SystemDeviceReader()
        for id in try system.cameraIDs() { _ = try system.isCameraRunning(id) }
        for id in try system.audioDeviceIDs() where try system.hasInput(id) {
            _ = try system.isAudioRunning(id)
        }
    }
}
