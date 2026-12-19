import Foundation
import Testing

@testable import DorsoCore

@Suite("Personal tuning Codable")
struct PersonalTuningCodableTests {
    typealias F = TuningFixtures

    static let skeletonJSON = """
        {"headHeight":{"neutral":0.75,"spread":0.03},"headForward":{"neutral":0.25,"spread":0.02},\
        "shoulderTilt":{"neutral":0,"spread":0.03},"headPitch":{"neutral":0.5,"spread":0.05},"neutralNoseY":0.6}
        """

    static let oldProfileJSON = """
        {"goodPostureY":0.6,"badPostureY":0.5,"neutralY":0.55,"postureRange":0.1,"cameraID":"cam",\
        "skeleton":\(skeletonJSON)}
        """

    static func sampleJSON(id: Int, kind: String = "isFine", metric: String = "headHeight") -> String {
        """
        {"id":"\(F.uuid(id).uuidString)","kind":"\(kind)","recordedAt":0,\
        "deviations":{"headHeight":0.1,"headYaw":0.2},"metric":"\(metric)","noseY":0.6,"baseline":\(skeletonJSON)}
        """
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    @Test func profilesFromBeforeTuningDecodeWithoutIt() throws {
        let profile = try decode(ProfileData.self, Self.oldProfileJSON)
        #expect(profile.tuning == nil)
        #expect(profile.skeleton == F.standard)
        #expect(CameraCalibrationData(profile: profile).tuning == nil)
        let preDorsoPlus = try decode(
            ProfileData.self,
            #"{"goodPostureY":0.6,"badPostureY":0.5,"neutralY":0.55,"postureRange":0.1,"cameraID":"cam"}"#)
        #expect(preDorsoPlus.tuning == nil)
    }

    @Test func tuningRoundTripsAndTravelsIntoTheCalibration() throws {
        var profile = try decode(ProfileData.self, Self.oldProfileJSON)
        profile.tuning = PersonalTuning(
            isEnabled: false, samples: [F.sample(.shouldWarn, .headForward, 0.07, baseline: F.standard)],
            refusedConflicts: 1)
        let decoded = try JSONDecoder().decode(ProfileData.self, from: JSONEncoder().encode(profile))
        #expect(decoded == profile)
        #expect(CameraCalibrationData(profile: decoded).tuning == profile.tuning)
    }

    @Test func unreadableSamplesAreDroppedNotTheProfile() throws {
        let samples = [
            Self.sampleJSON(id: 1), Self.sampleJSON(id: 2, kind: "futureKind"),
            Self.sampleJSON(id: 3, metric: "headYaw"), #"{"id":"garbage"}"#, Self.sampleJSON(id: 4),
        ]
        let json = """
            {"goodPostureY":0.6,"badPostureY":0.5,"neutralY":0.55,"postureRange":0.1,"cameraID":"cam",\
            "skeleton":\(Self.skeletonJSON),"tuning":{"isEnabled":true,"futureField":1,\
            "samples":[\(samples.joined(separator: ","))]}}
            """
        let profile = try decode(ProfileData.self, json)
        #expect(profile.skeleton == F.standard)
        #expect(profile.tuning?.samples.map(\.id) == [F.uuid(1), F.uuid(4)])
        #expect(profile.tuning?.samples.first?.deviations == TuningDeviations(headHeight: 0.1))
        #expect(profile.tuning?.refusedConflicts == 0)
    }

    @Test func malformedTuningDecodesAsNilNotTheProfile() throws {
        for value in ["7", "\"x\"", "[1]"] {
            let profile = try decode(
                ProfileData.self, String(Self.oldProfileJSON.dropLast()) + #","tuning":\#(value)}"#)
            #expect(profile.tuning == nil)
            #expect(profile.skeleton == F.standard)
        }
    }

    @Test func missingOrMalformedFieldsDefault() throws {
        #expect(try decode(PersonalTuning.self, "{}") == PersonalTuning())
        let malformed = try decode(PersonalTuning.self, #"{"isEnabled":"yes","samples":7,"refusedConflicts":2}"#)
        #expect(malformed == PersonalTuning(refusedConflicts: 2))
    }
}

@MainActor
@Suite("Personal tuning desks")
struct PersonalTuningDeskTests {
    typealias F = TuningFixtures
    private let key = "displays:BUILTIN"
    private let defaults: UserDefaults
    private let store: DeskStore

    init() {
        let suite = "PersonalTuningDeskTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        store = DeskStore(userDefaults: defaults)
    }

    private func profile(_ skeleton: SkeletonBaseline?, cameraID: String = "cam") -> ProfileData {
        ProfileData(
            goodPostureY: 0.6, badPostureY: 0.5, neutralY: 0.55, postureRange: 0.1, cameraID: cameraID,
            skeleton: skeleton)
    }

    private let tuning = PersonalTuning(samples: [F.sample(.isFine, .headHeight, 0.1, baseline: F.standard)])

    private func legacyProfile() -> ProfileData? {
        guard let legacy = defaults.dictionary(forKey: SettingsKeys.profiles) as? [String: Data],
            let data = legacy[key]
        else { return nil }
        return try? JSONDecoder().decode(ProfileData.self, from: data)
    }

    @Test func savesToTheActiveDeskAndTheLegacyMirror() {
        store.replaceActiveCalibration(forKey: key, with: profile(F.standard))
        let calibration = CameraCalibrationData(profile: profile(F.standard))
        #expect(store.updateActiveTuning(tuning, matching: calibration, forKey: key))
        #expect(store.activeProfile(forKey: key)?.tuning == tuning)
        #expect(legacyProfile()?.tuning == tuning)
        // A fresh load, which reconciles with the legacy mirror, keeps it.
        #expect(DeskStore(userDefaults: defaults).activeProfile(forKey: key)?.tuning == tuning)
    }

    @Test func neverWritesToADeskWithAnotherCalibration() {
        store.replaceActiveCalibration(forKey: key, with: profile(F.learned))
        let other = CameraCalibrationData(profile: profile(F.standard))
        #expect(store.updateActiveTuning(tuning, matching: other, forKey: key) == false)
        let otherCamera = CameraCalibrationData(profile: profile(F.learned, cameraID: "usb"))
        #expect(store.updateActiveTuning(tuning, matching: otherCamera, forKey: key) == false)
        #expect(store.updateActiveTuning(tuning, matching: other, forKey: "displays:OTHER") == false)
        #expect(store.activeProfile(forKey: key)?.tuning == nil)
    }

    @Test func survivesDeskSwitchesAndRecalibrationClearsIt() {
        store.replaceActiveCalibration(forKey: key, with: profile(F.standard))
        let home = store.activeDesk(forKey: key)?.id ?? ""
        store.updateActiveTuning(tuning, matching: CameraCalibrationData(profile: profile(F.standard)), forKey: key)
        let office = store.addDesk(named: "Office", profile: profile(F.learned), forKey: key)
        #expect(store.activeProfile(forKey: key)?.tuning == nil)
        _ = store.selectDesk(id: home, forKey: key)
        #expect(store.activeProfile(forKey: key)?.tuning == tuning)
        #expect(CameraCalibrationData(profile: store.activeProfile(forKey: key) ?? profile(nil)).tuning == tuning)
        #expect(store.desks(forKey: key).first { $0.id == office.id }?.profile.tuning == nil)
        // Recalibrating saves a fresh profile with no tuning.
        store.replaceActiveCalibration(forKey: key, with: profile(F.standard))
        #expect(store.activeProfile(forKey: key)?.tuning == nil)
    }
}
