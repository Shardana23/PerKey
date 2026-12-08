import XCTest
@testable import PerKeyCore

final class ConfigTests: XCTestCase {
    private func internalDevice() -> DeviceInfo {
        DeviceInfo(name: "Apple Internal Keyboard / Trackpad", vendorID: 0x05ac, productID: 0x0341,
                   locationID: 0, transport: "FIFO", builtIn: true)
    }

    private func mechanical() -> DeviceInfo {
        DeviceInfo(name: "Mechanical Keyboard", vendorID: 7847, productID: 119,
                   locationID: 100, serial: "ABC123", transport: "USB")
    }

    func testLegacyConfigurationIsImported() throws {
        let json = """
        {
          "default": "com.apple.keylayout.US",
          "sound": "Pop",
          "devices": [
            { "built_in": true, "input_source": "com.apple.keylayout.Italian-Pro" },
            { "vendor_id": 7847, "product_id": 119, "input_source": "com.apple.keylayout.US" }
          ]
        }
        """.data(using: .utf8)!

        let config = try JSONDecoder().decode(Config.self, from: json)
        XCTAssertEqual(config.version, 1)
        XCTAssertEqual(config.devices.count, 2)
        XCTAssertEqual(config.resolve(internalDevice()), .switchTo("com.apple.keylayout.Italian-Pro"))
        XCTAssertEqual(config.resolve(mechanical()), .switchTo("com.apple.keylayout.US"))
        XCTAssertFalse(config.onboardingCompleted)
    }

    func testFirstMatchingRuleWins() throws {
        let config = Config(devices: [
            DeviceRule(inputSource: "com.apple.keylayout.US", match: DeviceMatch(builtIn: true)),
            DeviceRule(inputSource: "com.apple.keylayout.German", match: DeviceMatch(vendorID: 7847)),
        ])
        XCTAssertEqual(config.resolve(internalDevice()), .switchTo("com.apple.keylayout.US"))
        XCTAssertEqual(config.resolve(mechanical()), .switchTo("com.apple.keylayout.German"))
    }

    func testIgnoreRuleAndDefault() throws {
        let config = Config(defaultSource: "com.apple.keylayout.US", devices: [
            DeviceRule(inputSource: "", ignore: true, match: DeviceMatch(vendorID: 7847)),
        ])
        XCTAssertEqual(config.resolve(mechanical()), .ignore)
        let other = DeviceInfo(name: "Other", vendorID: 1, productID: 2, locationID: 3)
        XCTAssertEqual(config.resolve(other), .switchTo("com.apple.keylayout.US"))
    }

    func testUnknownWithoutDefault() throws {
        let config = Config()
        XCTAssertEqual(config.resolve(mechanical()), .unknown)
    }

    func testSetRuleKeepsSingleRulePerDevice() throws {
        var config = Config(devices: [
            DeviceRule(inputSource: "com.apple.keylayout.US", match: DeviceMatch(vendorID: 7847, productID: 119)),
        ])
        config.setRule(
            DeviceRule(inputSource: "com.apple.keylayout.Italian-Pro",
                       match: DeviceMatch(vendorID: 7847, productID: 119)),
            for: mechanical()
        )
        XCTAssertEqual(config.devices.count, 1)
        XCTAssertEqual(config.resolve(mechanical()), .switchTo("com.apple.keylayout.Italian-Pro"))
    }

    func testStableIDPrefersSerial() {
        XCTAssertEqual(mechanical().stableID, "serial:ABC123")
        let withoutSerial = DeviceInfo(name: "Mechanical Keyboard", vendorID: 7847, productID: 119, locationID: 1)
        XCTAssertEqual(withoutSerial.stableID, "dev:7847:119:mechanical keyboard")
        XCTAssertEqual(internalDevice().stableID, "internal")
    }

    func testRoundTrip() throws {
        let config = Config(devices: [
            DeviceRule(id: "abc", label: "Desk", inputSource: "com.apple.keylayout.US",
                       match: DeviceMatch(vendorID: 7847, productID: 119, serial: "ABC123")),
        ], onboardingCompleted: true)
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertEqual(decoded, config)
    }
}

final class LayoutDetectTests: XCTestCase {
    private let sources = [
        InputSourceInfo(id: "com.apple.keylayout.US", name: "U.S.", enabled: true, selectable: true),
        InputSourceInfo(id: "com.apple.keylayout.Italian-Pro", name: "Italian", enabled: true, selectable: true),
        InputSourceInfo(id: "com.apple.keylayout.British", name: "British", enabled: true, selectable: true),
    ]

    func testCountryCodeItalian() {
        let device = DeviceInfo(name: "Keyboard", vendorID: 1, productID: 2, locationID: 3, countryCode: 14)
        XCTAssertEqual(LayoutDetect.guess(for: device, available: sources, current: nil),
                       "com.apple.keylayout.Italian-Pro")
    }

    func testCountryCodeUS() {
        let device = DeviceInfo(name: "Keyboard", vendorID: 1, productID: 2, locationID: 3, countryCode: 32)
        XCTAssertEqual(LayoutDetect.guess(for: device, available: sources, current: nil),
                       "com.apple.keylayout.US")
    }

    func testMissingCountryCodeReturnsNil() {
        let device = DeviceInfo(name: "Keyboard", vendorID: 1, productID: 2, locationID: 3, countryCode: 0)
        XCTAssertNil(LayoutDetect.guess(for: device, available: sources, current: nil))
    }

    func testBuiltInUsesCurrentLayout() {
        let device = DeviceInfo(name: "Internal", vendorID: 1, productID: 2, locationID: 3, builtIn: true)
        XCTAssertEqual(LayoutDetect.guess(for: device, available: sources,
                                          current: "com.apple.keylayout.Italian-Pro"),
                       "com.apple.keylayout.Italian-Pro")
    }

    func testItalianLanguageReplacesGenericBuiltInLayout() {
        let device = DeviceInfo(name: "Internal", vendorID: 1, productID: 2, locationID: 3, builtIn: true)
        XCTAssertEqual(
            LayoutDetect.guess(for: device, available: sources,
                               current: "com.apple.keylayout.US", language: "it-IT"),
            "com.apple.keylayout.Italian-Pro"
        )
    }

    func testSpecificCurrentLayoutIsKeptForItalianSystem() {
        let german = sources + [
            InputSourceInfo(id: "com.apple.keylayout.German", name: "German", enabled: true, selectable: true),
        ]
        let device = DeviceInfo(name: "Internal", vendorID: 1, productID: 2, locationID: 3, builtIn: true)
        XCTAssertEqual(
            LayoutDetect.guess(for: device, available: german,
                               current: "com.apple.keylayout.German", language: "it-IT"),
            "com.apple.keylayout.German"
        )
    }

    func testExternalKeyboardFallsBackToActiveLayout() {
        let device = DeviceInfo(name: "Keyboard", vendorID: 1, productID: 2, locationID: 3, countryCode: 0)
        XCTAssertEqual(
            LayoutDetect.guess(for: device, available: sources,
                               current: "com.apple.keylayout.US", language: "it-IT"),
            "com.apple.keylayout.US"
        )
    }

    func testExternalKeyboardWithoutActiveLayoutReturnsNil() {
        let device = DeviceInfo(name: "Keyboard", vendorID: 1, productID: 2, locationID: 3, countryCode: 0)
        XCTAssertNil(
            LayoutDetect.guess(for: device, available: sources,
                               current: nil, language: "it-IT")
        )
    }
}
