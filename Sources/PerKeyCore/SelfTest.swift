import Foundation

/// Dependency-free checks that run on any Mac, including one with only the
/// Command Line Tools installed. The XCTest suite covers the same ground when
/// a full Xcode is available.
public enum SelfTest {
    public struct Result {
        public let name: String
        public let passed: Bool
    }

    public static func run() -> [Result] {
        var results: [Result] = []

        func check(_ name: String, _ condition: @autoclosure () -> Bool) {
            results.append(Result(name: name, passed: condition()))
        }

        let internalDevice = DeviceInfo(
            name: "Apple Internal Keyboard / Trackpad",
            vendorID: 0x05ac, productID: 0x0341,
            transport: "FIFO", builtIn: true
        )
        let mechanical = DeviceInfo(
            name: "Mechanical Keyboard", vendorID: 7847, productID: 119,
            locationID: 100, serial: "ABC123", transport: "USB"
        )

        // Legacy configuration
        let legacyJSON = """
        {
          "default": "com.apple.keylayout.US",
          "sound": "Pop",
          "devices": [
            { "built_in": true, "input_source": "com.apple.keylayout.Italian-Pro" },
            { "vendor_id": 7847, "product_id": 119, "input_source": "com.apple.keylayout.US" }
          ]
        }
        """.data(using: .utf8)!
        let legacy = try? JSONDecoder().decode(Config.self, from: legacyJSON)
        check("legacy config decodes", legacy != nil)
        check("legacy internal rule", legacy?.resolve(internalDevice)
              == .switchTo("com.apple.keylayout.Italian-Pro"))
        check("legacy external rule", legacy?.resolve(mechanical)
              == .switchTo("com.apple.keylayout.US"))

        // Resolution order
        let ordered = Config(devices: [
            DeviceRule(inputSource: "com.apple.keylayout.US", match: DeviceMatch(builtIn: true)),
            DeviceRule(inputSource: "com.apple.keylayout.German", match: DeviceMatch(vendorID: 7847)),
        ])
        check("first matching rule wins", ordered.resolve(mechanical)
              == .switchTo("com.apple.keylayout.German"))

        // Ignore and fallback
        let ignoring = Config(defaultSource: "com.apple.keylayout.US", devices: [
            DeviceRule(inputSource: "", ignore: true, match: DeviceMatch(vendorID: 7847)),
        ])
        check("ignore rule", ignoring.resolve(mechanical) == .ignore)
        let stranger = DeviceInfo(name: "Stranger", vendorID: 1, productID: 2, locationID: 3)
        check("default fallback", ignoring.resolve(stranger)
              == .switchTo("com.apple.keylayout.US"))
        check("unknown without fallback", Config().resolve(mechanical) == .unknown)

        // One rule per device
        var single = Config(devices: [
            DeviceRule(inputSource: "com.apple.keylayout.US",
                       match: DeviceMatch(vendorID: 7847, productID: 119)),
        ])
        single.setRule(
            DeviceRule(inputSource: "com.apple.keylayout.Italian-Pro",
                       match: DeviceMatch(vendorID: 7847, productID: 119)),
            for: mechanical
        )
        check("rule replaced, not duplicated", single.devices.count == 1)

        // Stable identity
        check("serial wins over name", mechanical.stableID == "serial:ABC123")
        check("built-in identity", internalDevice.stableID == "internal")

        // Detection
        let sources = [
            InputSourceInfo(id: "com.apple.keylayout.US", name: "U.S.", enabled: true, selectable: true),
            InputSourceInfo(id: "com.apple.keylayout.Italian-Pro", name: "Italian", enabled: true, selectable: true),
        ]
        let italianHardware = DeviceInfo(name: "Keyboard", vendorID: 1, productID: 2,
                                         locationID: 3, countryCode: 14)
        check("country code Italian", LayoutDetect.guess(for: italianHardware,
                                                         available: sources, current: nil)
              == "com.apple.keylayout.Italian-Pro")
        let noCountry = DeviceInfo(name: "Keyboard", vendorID: 1, productID: 2,
                                   locationID: 3, countryCode: 0)
        check("no country code, no guess", LayoutDetect.guess(for: noCountry,
                                                              available: sources, current: nil) == nil)
        let builtIn = DeviceInfo(name: "Apple Internal Keyboard", vendorID: 0x05ac,
                                 productID: 0x0341, builtIn: true)
        check("Italian system prefers Italian on built-in keyboard",
              LayoutDetect.guess(for: builtIn, available: sources,
                                 current: "com.apple.keylayout.US",
                                 language: "it-IT") == "com.apple.keylayout.Italian-Pro")
        let silentKeyboard = DeviceInfo(name: "Keyboard", vendorID: 1, productID: 2, locationID: 3)
        check("external keyboard falls back to active layout",
              LayoutDetect.guess(for: silentKeyboard, available: sources,
                                 current: "com.apple.keylayout.US") == "com.apple.keylayout.US")

        // Round trip
        let roundTrip = Config(devices: [
            DeviceRule(id: "abc", label: "Desk", inputSource: "com.apple.keylayout.US",
                       match: DeviceMatch(vendorID: 7847, productID: 119, serial: "ABC123")),
        ], onboardingCompleted: true)
        let encoded = try? JSONEncoder().encode(roundTrip)
        let decoded = encoded.flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
        check("configuration round trip", decoded == roundTrip)

        return results
    }
}
