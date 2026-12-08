import Foundation
import IOKit.hid

/// Read-only keyboard listener.
///
/// IOKit delivers key events with the device that produced them, so the
/// application can tell which physical keyboard was used. The content of the
/// events is never stored or transmitted.
public final class KeyboardMonitor {
    public enum Permission: String {
        case granted
        case denied
        case unknown
    }

    public var onKey: ((DeviceInfo) -> Void)?
    public var onDevicesChanged: (() -> Void)?

    public private(set) var isListening = false
    private var manager: IOHIDManager?
    private var deviceCache: [String: DeviceInfo] = [:]

    public init() {}

    public static func permission() -> Permission {
        let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        if access == kIOHIDAccessTypeGranted { return .granted }
        if access == kIOHIDAccessTypeDenied { return .denied }
        return .unknown
    }

    public static func requestPermission() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// Starts listening. Returns an error message on failure.
    public func start() -> String? {
        stop()

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            "DeviceUsagePage": kHIDPage_GenericDesktop,
            "DeviceUsage": kHIDUsage_GD_Keyboard,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, perkeyValueCallback, context)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, perkeyDeviceCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, perkeyDeviceCallback, context)

        IOHIDManagerScheduleWithRunLoop(
            manager,
            CFRunLoopGetMain(),
            CFRunLoopMode.defaultMode.rawValue
        )
        let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard status == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(
                manager,
                CFRunLoopGetMain(),
                CFRunLoopMode.defaultMode.rawValue
            )
            return String(format: "cannot open HID manager (0x%x)", status)
        }

        self.manager = manager
        isListening = true
        return nil
    }

    public func stop() {
        guard let manager else { return }
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerUnscheduleFromRunLoop(
            manager,
            CFRunLoopGetMain(),
            CFRunLoopMode.defaultMode.rawValue
        )
        self.manager = nil
        isListening = false
    }

    func handle(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == UInt32(kHIDPage_KeyboardOrKeypad) else { return }
        // 1 = key down, 0 = key up. Modifiers arrive first, so pressing Shift
        // before typing already triggers the layout change.
        guard IOHIDValueGetIntegerValue(value) != 0 else { return }
        let device = IOHIDElementGetDevice(element)
        onKey?(deviceInfo(device))
    }

    private func deviceInfo(_ device: IOHIDDevice) -> DeviceInfo {
        let key = String(UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque()))
        if let cached = deviceCache[key] { return cached }
        let info = Devices.info(for: device)
        deviceCache[key] = info
        return info
    }

    func devicesChanged() {
        // Pointers can be reused after a device is unplugged, so cached
        // descriptions must not survive a device change.
        deviceCache.removeAll()
        DispatchQueue.main.async { [weak self] in
            self?.onDevicesChanged?()
        }
    }
}

private func perkeyValueCallback(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    value: IOHIDValue
) {
    guard let context else { return }
    Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue().handle(value)
}

private func perkeyDeviceCallback(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue().devicesChanged()
}
