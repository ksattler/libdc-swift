import XCTest
@testable import LibDCSwift

/// Apps persist `DiveData` through its hand-written `Codable` conformance.
/// A stored property without a coding key is lost silently on every save
/// (this is how `fingerprint` went missing), so these tests compare the
/// stored properties (via `Mirror`) with the keys that actually get encoded.
///
/// The fixtures set every optional property: `encodeIfPresent` skips `nil`,
/// so a property left `nil` here would show up as missing. When a property
/// is added to one of these types, set it in the fixture and encode it, or
/// list it in `notEncoded` with the reason.
final class DiveDataCodableTests: XCTestCase {

    // MARK: - Coverage

    func testEveryDiveDataPropertyIsEncoded() throws {
        try assertEncodesAllStoredProperties(Self.fullDive, notEncoded: [
            "id",            // regenerated per instance, not part of the dive
            "vendorSamples", // raw diagnostic bytes, deliberately not stored
        ])
    }

    func testEveryProfilePointPropertyIsEncoded() throws {
        try assertEncodesAllStoredProperties(Self.fullPoint, notEncoded: [
            "rawEvents", // decoded form is in `events`; raw payloads not stored yet
        ])
    }

    func testEveryNestedPropertyIsEncoded() throws {
        let dive = Self.fullDive
        try assertEncodesAllStoredProperties(try XCTUnwrap(dive.tanks?.first))
        try assertEncodesAllStoredProperties(try XCTUnwrap(dive.gasMixes?.first))
        try assertEncodesAllStoredProperties(try XCTUnwrap(dive.decoModel))
        try assertEncodesAllStoredProperties(try XCTUnwrap(dive.location))
        try assertEncodesAllStoredProperties(try XCTUnwrap(dive.decoStop))
    }

    // MARK: - Round trip

    func testFingerprintSurvivesRoundTrip() throws {
        let decoded = try roundTrip(Self.fullDive)
        XCTAssertEqual(decoded.fingerprint, Data([0xDE, 0xAD, 0xBE, 0xEF]))
    }

    func testProfilePointKeepsTankPressuresAndDecoKind() throws {
        let decoded = try XCTUnwrap(roundTrip(Self.fullDive).profile.first)
        XCTAssertEqual(decoded.tankPressures, [0: 180, 1: 200])
        XCTAssertEqual(decoded.decoKind, .ndl)
    }

    func testEmptyTankPressuresAreNotWritten() throws {
        let point = DiveProfilePoint(time: 0, depth: 1)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.encoder.encode(point)) as? [String: Any])
        XCTAssertNil(object["tankPressures"])
        let decoded = try JSONDecoder().decode(DiveProfilePoint.self, from: Self.encoder.encode(point))
        XCTAssertEqual(decoded.tankPressures, [:])
        XCTAssertNil(decoded.decoKind)
    }

    func testRoundTripKeepsEveryEncodedValue() throws {
        let original = Self.fullDive
        let decoded = try roundTrip(original)
        // Re-encoding the decoded value must give the same JSON.
        XCTAssertEqual(try Self.json(decoded), try Self.json(original))
    }

    func testLocationTrackSurvivesRoundTrip() throws {
        let decoded = try roundTrip(Self.fullDive)
        XCTAssertEqual(decoded.locationTrack, Self.fullDive.locationTrack)
    }

    func testPayloadWithoutLocationTrackStillDecodes() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.encoder.encode(Self.fullDive)) as? [String: Any])
        object.removeValue(forKey: "locationTrack")
        let legacy = try JSONSerialization.data(withJSONObject: object)

        XCTAssertEqual(try JSONDecoder().decode(DiveData.self, from: legacy).locationTrack, [])
    }

    func testPayloadWithoutFingerprintStillDecodes() throws {
        // Payloads written before the fingerprint was encoded.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.encoder.encode(Self.fullDive)) as? [String: Any])
        object.removeValue(forKey: "fingerprint")
        let legacy = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(DiveData.self, from: legacy)
        XCTAssertNil(decoded.fingerprint)
        XCTAssertEqual(decoded.number, 7)
    }

    // MARK: - Helpers

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    private static func json<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func roundTrip(_ dive: DiveData) throws -> DiveData {
        try JSONDecoder().decode(DiveData.self, from: Self.encoder.encode(dive))
    }

    private func assertEncodesAllStoredProperties<T: Encodable>(
        _ value: T, notEncoded: Set<String> = [], file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let stored = Set(Mirror(reflecting: value).children.compactMap(\.label))
        let object = try JSONSerialization.jsonObject(with: Self.encoder.encode(value))
        let encoded = Set(try XCTUnwrap(object as? [String: Any], file: file, line: line).keys)

        XCTAssertEqual(stored.subtracting(encoded).subtracting(notEncoded), [],
                       "\(T.self): stored properties that are not encoded", file: file, line: line)
        XCTAssertEqual(notEncoded.subtracting(stored), [],
                       "\(T.self): notEncoded names properties that do not exist", file: file, line: line)
        XCTAssertEqual(notEncoded.intersection(encoded), [],
                       "\(T.self): notEncoded names properties that are encoded", file: file, line: line)
    }

    // MARK: - Fixtures

    private static let fullPoint = DiveProfilePoint(
        time: 60, depth: 12.5, temperature: 21, pressure: 180,
        tankPressures: [0: 180, 1: 200], po2: 1.1, pn2: 0.8, phe: 0.2,
        events: [.safetyStop(mandatory: true)],
        rawEvents: [], decoKind: .ndl, ndl: 600, decoStop: 3, decoTime: 180, tts: 240,
        currentGas: 0, cns: 12, rbt: 30, heartbeat: 80, bearing: 270, setpoint: 1.3,
        diveMode: .closedCircuit)

    private static let fullDive = DiveData(
        number: 7, datetime: Date(timeIntervalSince1970: 1_760_000_000),
        maxDepth: 30.2, avgDepth: 18.4, divetime: 3600, temperature: 19,
        profile: [fullPoint], tankPressure: [200, 60],
        gasMix: 0, gasMixCount: 1,
        gasMixes: [GasMix(helium: 0.2, oxygen: 0.21, nitrogen: 0.59, usage: DC_USAGE_DILUENT)],
        salinity: 1.025, atmospheric: 1.013, surfaceTemperature: 24,
        minTemperature: 18, maxTemperature: 25,
        tankCount: 1,
        tanks: [DiveData.Tank(name: "D12", volume: 24, workingPressure: 232, beginPressure: 200,
                              endPressure: 60, gasMix: 0, usage: .diluent, beginTime: 0, endTime: 3600)],
        diveMode: .closedCircuit,
        decoModel: DiveData.DecoModel(type: .buhlmann, conservatism: 1, gfLow: 30, gfHigh: 70),
        location: DiveData.Location(latitude: 12.1, longitude: -68.9, altitude: 0),
        rbt: 20, heartbeat: 75, bearing: 90, setpoint: 1.3,
        ppo2Readings: [(sensor: 0, value: 1.29)], cns: 25,
        decoStop: DiveData.DecoStop(depth: 3, time: 180, type: 1),
        fingerprint: Data([0xDE, 0xAD, 0xBE, 0xEF]),
        vendorSamples: [DiveData.VendorSample(time: 60, type: 1, data: Data([1, 2]))],
        locationTrack: [DiveData.TimedLocation(time: 0, latitude: 12.1, longitude: -68.9),
                        DiveData.TimedLocation(time: 3600, latitude: 12.2, longitude: -68.8)],
        reportedDivetime: 3620)
}
