import CoreServices
import Foundation
import Testing
@testable import NotchLimits

@MainActor
struct CatalogMediaTests {
    @Test(arguments: [CatalogMediaSource.music, .spotify])
    func passiveReadAsksForStateBeforeMetadataAndSkipsVolume(source: CatalogMediaSource) throws {
        var properties: [String] = []
        let commands = CatalogMediaEvents { _, _, object, _ in
            let property = try Self.property(of: object)
            properties.append(property)
            switch property {
            case "pPlS": return NSAppleEventDescriptor(enumCode: 0x6B505350)
            case "pnam": return NSAppleEventDescriptor(string: "  A Quiet Morning  ")
            default: return .null()
            }
        }
        let result = try CatalogMediaAutomation.run(
            source,
            .read(includeManualDetails: false),
            validate: {},
            permission: { #expect(!$0) },
            events: commands
        )
        #expect(result == .playback(.playing(CatalogTrack(title: "A Quiet Morning", subtitle: nil, active: true)), playing: true))
        #expect(properties == ["pPlS", "pnam", "pArt"])
    }

    @Test(arguments: [0x6B505370, 0x6B505353, 0x6B505346, 0x6B505352] as [UInt32])
    func passiveNonPlayingReadStopsAfterTheStateAndManualReadKeepsTheTrack(phase: UInt32) throws {
        var properties: [String] = []
        let commands = CatalogMediaEvents { _, _, object, _ in
            let property = try Self.property(of: object)
            properties.append(property)
            switch property {
            case "pPlS": return NSAppleEventDescriptor(enumCode: phase)
            case "pnam": return NSAppleEventDescriptor(string: "A Quiet Morning")
            case "pVol": return NSAppleEventDescriptor(int32: 70)
            default: return .null()
            }
        }
        #expect(try commands.playbackState(includeManualDetails: false) == .playback(.unavailable(.nothingPlaying), playing: false))
        #expect(properties == ["pPlS"])
        let seeking = phase == 0x6B505346 || phase == 0x6B505352
        let track = CatalogTrack(title: "A Quiet Morning", subtitle: nil, active: seeking, volume: 70)
        #expect(try commands.playbackState(includeManualDetails: true) == .playback(.playing(track), playing: false))
    }

    @Test func grantFailureAndExplicitAuthorizationDoNotSendEvents() throws {
        let commands = CatalogMediaEvents { _, _, _, _ in
            Issue.record("An Apple Event was sent")
            return .null()
        }
        var prompts: [Bool] = []
        #expect(throws: CatalogMediaFailure.denied) {
            try CatalogMediaAutomation.run(
                .music,
                .command(.pause, requirePlaying: true),
                validate: {},
                permission: { prompt in
                    prompts.append(prompt)
                    throw CatalogMediaFailure.denied
                },
                events: commands
            )
        }
        #expect(try CatalogMediaAutomation.run(
            .music, .authorize, validate: {}, permission: { prompts.append($0) }, events: commands
        ) == .completed)
        #expect(prompts == [false, true])
        #expect(CatalogMediaAutomation.sendOptions.rawValue & UInt(kAEDoNotPromptForUserConsent) != 0)
    }

    @Test func blankTitleAndInvalidRemoteStateCannotCreatePlayback() throws {
        var phase: UInt32 = 0
        let commands = CatalogMediaEvents { _, _, object, _ in
            if try Self.property(of: object) == "pPlS" { return NSAppleEventDescriptor(enumCode: phase) }
            return NSAppleEventDescriptor(string: " \n ")
        }
        #expect(throws: CatalogMediaFailure.failed(OSStatus(errAEWrongDataType))) {
            try commands.playbackState(includeManualDetails: false)
        }
        phase = 0x6B505350
        #expect(throws: CatalogMediaFailure.nothingPlaying) {
            try commands.playbackState(includeManualDetails: false)
        }
    }

    @Test(arguments: [CatalogMediaFailure.denied, .notRunning])
    func secondaryMetadataFailureInvalidatesTheWholeSample(failure: CatalogMediaFailure) throws {
        let commands = CatalogMediaEvents { _, _, object, _ in
            switch try Self.property(of: object) {
            case "pPlS": return NSAppleEventDescriptor(enumCode: 0x6B505350)
            case "pnam": return NSAppleEventDescriptor(string: "A Quiet Morning")
            default: throw failure
            }
        }
        #expect(throws: failure) { try commands.playbackState(includeManualDetails: false) }
    }

    @Test(arguments: [CatalogMediaSource.music, .spotify])
    func compactTransportChecksTheRemotePhaseBeforeSendingTheExplicitVerb(source: CatalogMediaSource) throws {
        var calls: [String] = []
        var phase: UInt32 = 0x6B505370
        let commands = CatalogMediaEvents { suite, verb, _, _ in
            calls.append(suite + verb)
            return NSAppleEventDescriptor(enumCode: phase)
        }
        #expect(throws: CatalogMediaFailure.nothingPlaying) {
            try commands.perform(.pause, source: source, requirePlaying: true)
        }
        #expect(calls == ["coregetd"])
        phase = 0x6B505350
        #expect(try commands.perform(.pause, source: source, requirePlaying: true) == .completed)
        #expect(calls == ["coregetd", "coregetd", source == .music ? "hookPaus" : "spfyPaus"])
    }

    private static func property(of object: NSAppleEventDescriptor?) throws -> String {
        let code = try #require(object?.paramDescriptor(forKeyword: AEKeyword(keyAEKeyData))?.typeCodeValue)
        return try #require(String(bytes: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, encoding: .utf8))
    }

    @Test func detailAloneReadsOneSourceAndClosingTheLastSurfaceClearsPlayback() async throws {
        var resolved: [String] = []
        var requests: [CatalogMediaRequest] = []
        let backend = CatalogMediaBackend(
            running: { bundleID in
                resolved.append(bundleID)
                return [.init(pid: 7, identity: NSObject())]
            },
            isInstalled: { _ in
                Issue.record("Passive observation checked for an installed app")
                return true
            },
            watch: { _ in {} },
            access: { _, _, request, _, _ in
                requests.append(request)
                return .success(.playback(.playing(Self.song), playing: true))
            }
        )
        let player = CatalogMediaPlayer(backend: backend)
        defer { player.tearDown() }
        player.setPreferences(enabled: true, source: .spotify)
        #expect(resolved.isEmpty)
        player.setPresentationDemand(upperSurfaceVisible: false, detailVisible: true)
        player.setPresentationDemand(upperSurfaceVisible: true, detailVisible: true)
        await Self.waitUntilIdle(player)
        let id = try #require(player.nowPlaying?.id)
        player.setPresentationDemand(upperSurfaceVisible: true, detailVisible: false)
        player.performNowPlaying(id: id, action: .pause)
        #expect(player.nowPlaying?.id == id)
        #expect(requests == [.read(includeManualDetails: false)])
        #expect(resolved == ["com.spotify.client"])
        player.setPresentationDemand(upperSurfaceVisible: false, detailVisible: false)
        #expect(player.nowPlaying == nil)
    }

    static func waitUntilIdle(_ player: CatalogMediaPlayer) async {
        for _ in 0..<200 {
            if !player.busy { return }
            await Task.yield()
        }
        Issue.record("Media operation did not finish")
    }
    @Test func automationStatusesDistinguishStoppedApplicationsAndPermission() {
        #expect(CatalogMediaFailure(status: OSStatus(procNotFound)) == .notRunning)
        #expect(CatalogMediaFailure(status: OSStatus(errAEEventNotPermitted)) == .denied)
        #expect(CatalogMediaFailure(status: OSStatus(errAEEventWouldRequireUserConsent)) == .needsPermission)
        #expect(CatalogMediaFailure(status: OSStatus(errAENoSuchObject)) == .nothingPlaying)
    }

    @Test func metadataPropertyTargetsTheCurrentTrackObject() throws {
        let track = try catalogMediaProperty("pTrk")
        let name = try catalogMediaProperty("pnam", of: track)
        #expect(name.descriptorType == typeObjectSpecifier)
        let contents = try #require(name.aeDesc)
        var property = AEDesc()
        var container = AEDesc()
        #expect(AEGetParamDesc(contents, AEKeyword(keyAEKeyData), typeWildCard, &property) == noErr)
        #expect(AEGetParamDesc(contents, AEKeyword(keyAEContainer), typeWildCard, &container) == noErr)
        #expect(NSAppleEventDescriptor(aeDescNoCopy: &property).typeCodeValue == 0x706E616D)
        #expect(NSAppleEventDescriptor(aeDescNoCopy: &container).data == track.data)
    }

    @Test func spokenAudioSeekDoesNotCrossPlayableBounds() {
        #expect(mediaSeekPosition(8, by: -15, duration: 30) == 0)
        #expect(mediaSeekPosition(18, by: 15, duration: 30) == 30)
        #expect(mediaSeekPosition(3, by: 15, duration: 30) == 18)
        #expect(mediaSeekPosition(.nan, by: 15, duration: 30) == nil)
    }

    @Test func bluetoothBatteryRequiresOnePercentageByte() {
        #expect(catalogBatteryPercent(Data([78])) == 78)
        #expect(catalogBatteryPercent(Data([101])) == nil)
        #expect(catalogBatteryPercent(Data([50, 50])) == nil)
        #expect(catalogBatteryPercent(nil) == nil)
    }

    @Test func localAudioMeterClampsDecibelsToDisplayRange() {
        #expect(catalogAudioMeter(-120) == 0)
        #expect(catalogAudioMeter(-30) == 0.5)
        #expect(catalogAudioMeter(2) == 1)
        #expect(catalogAudioMeter(.nan) == 0)
    }

    @Test func stereoVolumeKeepsTheRelativeBalance() {
        #expect(catalogVolumeTargets([0.5, 0.25], level: 1) == [1, 0.5])
        #expect(catalogVolumeTargets([0, 0], level: 0.5) == [0.5, 0.5])
        #expect(catalogVolumeTargets([1, 0.5], level: 0) == [0, 0])
    }

    @Test func localAudioRejectsUnsupportedFilesWithoutStartingPlayback() {
        let audio = CatalogLocalAudio()
        let dir = TempDir()
        audio.load(URL(fileURLWithPath: dir.write("invalid.mp3", "Fixture with no audio")))
        #expect(audio.title == nil)
        #expect(!audio.active)
        #expect(audio.error != nil)
    }

    @Test func timedLyricsOrderCuesAndSelectTheLastElapsedLine() {
        let cues = catalogLyricCues("[ar:Fixture]\n[00:12.5]Second\n[00:03][00:23]First\n[00:70]Invalid")
        #expect(cues.map(\.time) == [3, 12.5, 23])
        #expect(catalogLyricLine(in: cues, at: 2) == nil)
        #expect(catalogLyricLine(in: cues, at: 12.5) == "Second")
        #expect(catalogLyricLine(in: cues, at: 24) == "First")
    }

    @Test func loadingAudioAndLyricsWaitsForExplicitPlayback() throws {
        let dir = TempDir()
        let audio = try Self.localAudio(in: dir)
        #expect(audio.title == "Interview Practice")
        #expect(audio.lyricLine == "Ready when you are")
        #expect(audio.hasLyrics)
        #expect(!audio.active)
        audio.setSpeed(1.5)
        #expect(audio.speed == 1.5)
        audio.stop()
        #expect(audio.title == nil)
        #expect(audio.lyricLine == nil)
        #expect(audio.speed == 1)
    }

    static let song = CatalogTrack(title: "A Quiet Morning", subtitle: "Studio Session", active: true, volume: 70)

    static func localAudio(in dir: TempDir) throws -> CatalogLocalAudio {
        let url = URL(fileURLWithPath: dir.path).appendingPathComponent("Interview Practice.wav")
        // WAVE PCM de um segundo em silêncio, mono, 8 kHz, 8 bits.
        let header: [UInt8] = [
            82, 73, 70, 70, 100, 31, 0, 0, 87, 65, 86, 69,
            102, 109, 116, 32, 16, 0, 0, 0, 1, 0, 1, 0,
            64, 31, 0, 0, 64, 31, 0, 0, 1, 0, 8, 0,
            100, 97, 116, 97, 64, 31, 0, 0,
        ]
        try (Data(header) + Data(repeating: 128, count: 8_000)).write(to: url)
        let audio = CatalogLocalAudio()
        audio.load(url)
        let lyrics = dir.write("Interview Practice.lrc", "[00:00]Ready when you are\n[00:00.50]Let's begin")
        audio.loadLyrics(URL(fileURLWithPath: lyrics))
        return audio
    }
}

extension CatalogMediaTests {
    @Test(arguments: ["pArt", "pVol"])
    func nativeMissingValueOmitsOptionalTrackMetadata(property: String) throws {
        let commands = Self.trackEvents(replacing: property, with: NSAppleEventDescriptor(typeCode: 0x6D736E67))
        let track = CatalogTrack(
            title: "A Quiet Morning",
            subtitle: property == "pArt" ? nil : "Harbor Sessions",
            active: true,
            volume: property == "pVol" ? nil : 70
        )
        #expect(try commands.playbackState(includeManualDetails: true) == .playback(.playing(track), playing: true))
    }

    @Test func nativeMissingTitleMeansThereIsNoCurrentTrack() {
        let commands = Self.trackEvents(replacing: "pnam", with: NSAppleEventDescriptor(typeCode: 0x6D736E67))
        #expect(throws: CatalogMediaFailure.nothingPlaying) {
            try commands.playbackState(includeManualDetails: false)
        }
    }

    @Test func anotherTypeCodeIsInvalidTrackMetadata() {
        let commands = Self.trackEvents(replacing: "pArt", with: NSAppleEventDescriptor(typeCode: OSType(typeSInt32)))
        #expect(throws: CatalogMediaFailure.failed(OSStatus(errAEWrongDataType))) {
            try commands.playbackState(includeManualDetails: false)
        }
    }

    private static func trackEvents(replacing property: String, with descriptor: NSAppleEventDescriptor) -> CatalogMediaEvents {
        CatalogMediaEvents { _, _, object, _ in
            switch try Self.property(of: object) {
            case property: return descriptor
            case "pPlS": return NSAppleEventDescriptor(enumCode: 0x6B505350)
            case "pnam": return NSAppleEventDescriptor(string: "A Quiet Morning")
            case "pArt": return NSAppleEventDescriptor(string: "Harbor Sessions")
            case "pVol": return NSAppleEventDescriptor(int32: 70)
            default: return .null()
            }
        }
    }
}
