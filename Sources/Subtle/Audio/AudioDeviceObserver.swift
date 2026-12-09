import CoreAudio
import Foundation

struct AudioInputDevice: Identifiable, Equatable {
    /// CoreAudio device UID, stable across launches.
    let id: String
    let name: String
    let deviceID: AudioDeviceID
}

/// Watches the system's default input device and enumerates available inputs.
///
/// A USB microphone unplug or AirPods connect/disconnect changes the default
/// input device and fires `onChange`, which the capture manager uses to rebuild
/// its audio tap with the new hardware format.
final class AudioDeviceObserver {

    var onChange: (() -> Void)?

    private let queue = DispatchQueue(label: "com.sujaya.subtle.audio-device-observer")
    private let systemObject = AudioObjectID(kAudioObjectSystemObject)
    private var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    deinit {
        stop()
    }

    func start() {
        guard listeners.isEmpty else { return }
        addListener(selector: kAudioHardwarePropertyDefaultInputDevice)
        addListener(selector: kAudioHardwarePropertyDevices)
    }

    func stop() {
        for (address, block) in listeners {
            var mutableAddress = address
            AudioObjectRemovePropertyListenerBlock(systemObject, &mutableAddress, queue, block)
        }
        listeners.removeAll()
    }

    private func addListener(selector: AudioObjectPropertySelector) {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.onChange?()
        }

        let status = AudioObjectAddPropertyListenerBlock(systemObject, &address, queue, block)
        if status == noErr {
            listeners.append((address, block))
        }
    }

    // MARK: - Queries

    static func defaultInputDevice() -> AudioInputDevice? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != 0 else { return nil }
        return makeDevice(deviceID)
    }

    static func inputDevices() -> [AudioInputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let systemObject = AudioObjectID(kAudioObjectSystemObject)

        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr else {
            return []
        }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }

        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &deviceIDs) == noErr else {
            return []
        }

        return deviceIDs.compactMap(makeDevice)
    }

    static func deviceID(forUID uid: String) -> AudioDeviceID? {
        inputDevices().first(where: { $0.id == uid })?.deviceID
    }

    // MARK: - Device properties

    private static func makeDevice(_ deviceID: AudioDeviceID) -> AudioInputDevice? {
        guard inputChannelCount(deviceID) > 0 else { return nil }
        guard let uid = stringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID),
              !uid.isEmpty
        else { return nil }

        let name = stringProperty(deviceID, selector: kAudioObjectPropertyName) ?? uid
        return AudioInputDevice(id: uid, name: name, deviceID: deviceID)
    }

    private static func stringProperty(
        _ deviceID: AudioDeviceID,
        selector: AudioObjectPropertySelector
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        // CoreAudio returns a +1 CFString for name/UID properties.
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)

        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func inputChannelCount(_ deviceID: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0

        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size > 0
        else { return 0 }

        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { raw.deallocate() }

        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, raw) == noErr else {
            return 0
        }

        let bufferList = UnsafeMutableAudioBufferListPointer(
            raw.assumingMemoryBound(to: AudioBufferList.self)
        )
        return bufferList.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}
