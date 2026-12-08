import Foundation
import IOKit
import IOKit.hid

/// A physical keyboard seen by IOKit.
public struct DeviceInfo: Identifiable, Equatable, Sendable {
    public var name: String
    public var manufacturer: String
    public var vendorID: Int
    public var productID: Int
    public var locationID: Int
    public var serial: String
    public var transport: String
    public var builtIn: Bool
    public var countryCode: Int

    public init(
        name: String,
        manufacturer: String = "",
        vendorID: Int,
        productID: Int,
        locationID: Int = 0,
        serial: String = "",
        transport: String = "",
        builtIn: Bool = false,
        countryCode: Int = 0
    ) {
        self.name = name
        self.manufacturer = manufacturer
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.serial = serial
        self.transport = transport
        self.builtIn = builtIn
        self.countryCode = countryCode
    }

    /// Identity that survives unplugging and moving to another port.
    public var stableID: String {
        if builtIn { return "internal" }
        let trimmed = serial.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, trimmed != "0" { return "serial:\(trimmed)" }
        let normalized = name.trimmingCharacters(in: .whitespaces).lowercased()
        return "dev:\(vendorID):\(productID):\(normalized)"
    }

    public var id: String { stableID }

    public var displayName: String {
        name.isEmpty ? "Keyboard" : name
    }

    public var hardwareDescription: String {
        String(format: "0x%04x:0x%04x", vendorID, productID)
    }

    /// One line with everything the hardware exposes: maker, model id,
    /// connection and serial, skipping whatever is missing.
    public var detail: String {
        var parts: [String] = []
        if !manufacturer.isEmpty { parts.append(manufacturer) }
        parts.append(hardwareDescription)
        if !transport.isEmpty { parts.append(transport) }
        let trimmed = serial.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, trimmed != "0" { parts.append("SN \(trimmed)") }
        return parts.joined(separator: " · ")
    }
}

public enum Devices {
    /// Lists keyboards by reading IOKit registry properties.
    ///
    /// Deliberately avoids opening an `IOHIDManager`, which would trigger the
    /// Input Monitoring prompt. Listing devices needs no permission; only
    /// receiving their events does.
    public static func connected() -> [DeviceInfo] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOHIDDevice"),
            &iterator
        ) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var seen = Set<String>()
        var result: [DeviceInfo] = []

        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }

            let usagePage = int(service, "PrimaryUsagePage")
            let usage = int(service, "PrimaryUsage")
            guard usagePage == Int(kHIDPage_GenericDesktop),
                  usage == Int(kHIDUsage_GD_Keyboard) else { continue }

            let info = deviceInfo(service)
            // Two identical keyboards without serial numbers are kept distinct
            // by location id, even though their rules will share a match.
            let key = "\(info.stableID)#\(info.locationID)"
            if seen.insert(key).inserted {
                result.append(info)
            }
        }
        return result.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func property(_ service: io_service_t, _ key: String) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue()
    }

    private static func int(_ service: io_service_t, _ key: String) -> Int {
        (property(service, key) as? NSNumber)?.intValue ?? 0
    }

    private static func string(_ service: io_service_t, _ key: String) -> String {
        (property(service, key) as? String) ?? ""
    }

    private static func deviceInfo(_ service: io_service_t) -> DeviceInfo {
        let builtIn = (property(service, "Built-In") as? NSNumber)?.boolValue ?? false
        var manufacturer = string(service, "Manufacturer")
        if manufacturer.isEmpty {
            manufacturer = ancestorString(service, ["USB Vendor Name"])
        }
        return DeviceInfo(
            name: string(service, "Product"),
            manufacturer: manufacturer,
            vendorID: int(service, "VendorID"),
            productID: int(service, "ProductID"),
            locationID: int(service, "LocationID"),
            serial: string(service, "SerialNumber"),
            transport: string(service, "Transport"),
            builtIn: builtIn,
            countryCode: int(service, "CountryCode")
        )
    }

    /// Some keyboards do not expose Manufacturer themselves; the USB parent
    /// usually does.
    private static func ancestorString(_ service: io_service_t, _ keys: [String]) -> String {
        var current = service
        var ownsCurrent = false
        defer { if ownsCurrent { IOObjectRelease(current) } }

        for _ in 0..<4 {
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else {
                return ""
            }
            if ownsCurrent { IOObjectRelease(current) }
            current = parent
            ownsCurrent = true
            for key in keys {
                let value = string(current, key)
                if !value.isEmpty { return value }
            }
        }
        return ""
    }

    public static func internalKeyboard(from list: [DeviceInfo]? = nil) -> DeviceInfo? {
        (list ?? connected()).first { $0.builtIn }
    }

    public static func externalKeyboards(from list: [DeviceInfo]) -> [DeviceInfo] {
        list.filter { !$0.builtIn }
    }

    static func info(for device: IOHIDDevice) -> DeviceInfo {
        func intProperty(_ key: String) -> Int {
            (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue ?? 0
        }
        func stringProperty(_ key: String) -> String {
            (IOHIDDeviceGetProperty(device, key as CFString) as? String) ?? ""
        }
        let builtIn = (IOHIDDeviceGetProperty(device, "Built-In" as CFString) as? NSNumber)?.boolValue
            ?? false
        return DeviceInfo(
            name: stringProperty("Product"),
            manufacturer: stringProperty("Manufacturer"),
            vendorID: intProperty("VendorID"),
            productID: intProperty("ProductID"),
            locationID: intProperty("LocationID"),
            serial: stringProperty("SerialNumber"),
            transport: stringProperty("Transport"),
            builtIn: builtIn,
            countryCode: intProperty("CountryCode")
        )
    }
}
