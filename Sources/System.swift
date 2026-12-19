import Foundation
import CoreMediaIO
import CoreAudio
import IOKit

// MARK: - System signals

func idleSeconds() -> Double {
    let entry = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("IOHIDSystem"))
    guard entry != 0 else { return 0 }
    defer { IOObjectRelease(entry) }
    guard let v = IORegistryEntryCreateCFProperty(entry, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber else { return 0 }
    return v.doubleValue / 1_000_000_000
}

/// True if any camera is being used by any app (Zoom, WeChat, FaceTime, ...).
func cameraInUse() -> Bool {
    var addr = CMIOObjectPropertyAddress(
        mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
        mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMaster))
    var size: UInt32 = 0
    let sys = CMIOObjectID(kCMIOObjectSystemObject)
    guard CMIOObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == 0, size > 0 else { return false }
    let n = Int(size) / MemoryLayout<CMIOObjectID>.size
    var devices = [CMIOObjectID](repeating: 0, count: n)
    var used: UInt32 = 0
    guard CMIOObjectGetPropertyData(sys, &addr, 0, nil, size, &used, &devices) == 0 else { return false }
    for dev in devices {
        var a = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMaster))
        var running: UInt32 = 0
        var u: UInt32 = 0
        if CMIOObjectGetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &u, &running) == 0,
           running != 0 { return true }
    }
    return false
}

/// True if the default microphone is in use (voice calls without video).
func micInUse() -> Bool {
    var addr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMaster)
    var dev = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr,
          dev != 0 else { return false }
    addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
    var running: UInt32 = 0
    size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &running) == noErr else { return false }
    return running != 0
}

/// True if a macOS Focus mode is on. Returns false if the state file cannot be read.
func systemFocusOn() -> Bool {
    guard let data = try? Data(contentsOf: focusURL),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let items = obj["data"] as? [[String: Any]] else { return false }
    for item in items {
        if let recs = item["storeAssertionRecords"] as? [Any], !recs.isEmpty { return true }
    }
    return false
}
