import Foundation
import Testing
import VIONCore
@testable import VIONEPGKit

struct EPGRefreshTests {
    private let validXML = """
    <tv><channel id="c"><display-name>Channel</display-name></channel>
    <programme channel="c" start="20270102010000 +0900" stop="20270102020000 +0900"><title>Updated</title></programme></tv>
    """

    @Test func configurationRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = EPGRefreshStore(url: dir.appendingPathComponent("source.json"))
        #expect(try store.load().source == nil)
        let source = try EPGSource.remote("https://example.invalid/guide.xml.gz")
        var config = EPGRefreshConfiguration(source: source, autoEnabled: true, intervalHours: 6)
        config.recordSuccess(at: Date(timeIntervalSince1970: 100))
        config.recordFailure(at: Date(timeIntervalSince1970: 101))
        try store.save(config)
        #expect(try store.load() == config)
        let mode = try FileManager.default.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
    }

    @Test func autoScheduleAndBackoff() throws {
        let start = Date(timeIntervalSince1970: 1000)
        var config = EPGRefreshConfiguration(source: try .remote("https://example.invalid/guide.xml"))
        #expect(config.isDue(at: start))
        config.recordSuccess(at: start)
        #expect(!config.isDue(at: start.addingTimeInterval(43_199)))
        #expect(config.isDue(at: start.addingTimeInterval(43_200)))
        let fail = start.addingTimeInterval(43_200)
        config.recordFailure(at: fail)
        #expect(config.lastSuccess == start)
        #expect(config.nextRefresh(at: fail) == fail.addingTimeInterval(900))
        let retry = fail.addingTimeInterval(900)
        config.recordFailure(at: retry)
        #expect(config.nextRefresh(at: retry) == retry.addingTimeInterval(1800))
        config.autoEnabled = false
        #expect(!config.isDue(at: retry.addingTimeInterval(10_000)))
        config.autoEnabled = true
        config.recordSuccess(at: retry)
        #expect(config.consecutiveFailures == 0)
        config.setSource(try .remote("https://example.invalid/new.xml"))
        #expect(config.lastSuccess == nil)
        #expect(config.isDue(at: retry))
        config.intervalHours = Int.max
        #expect(config.intervalHours == 168)
    }

    @Test func sourceValidationAndLocalRefresh() async throws {
        #expect(throws: (any Error).self) { _ = try EPGSource.remote("file:///private/guide.xml") }
        #expect(throws: (any Error).self) { _ = try EPGSource.remote("https://example.invalid/\n") }
        #expect(throws: (any Error).self) { _ = try EPGSource.file(URL(string:"https://example.invalid/guide")!) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("guide.xml")
        try Data(validXML.utf8).write(to: file)
        let source = try EPGSource.file(file)
        let original = Guide(stations:["c":["Channel"]], mapping:["local-channel":"c"])
        let fresh = try await EPGRefresh.fetch(source, preservingMappingFrom: original)
        #expect(fresh.programmes.first?.title(language: "en") == "Updated")
        #expect(fresh.mapping == original.mapping)
        #expect(original.programmes.isEmpty)
        try Data("<tv><channel id=\"c\"/></tv>".utf8).write(to: file)
        await #expect(throws: (any Error).self) { _ = try await EPGRefresh.fetch(source, preservingMappingFrom: fresh) }
        #expect(fresh.programmes.count == 1)
        try Data("<invalid>".utf8).write(to: file)
        await #expect(throws: (any Error).self) { _ = try await EPGRefresh.fetch(source, preservingMappingFrom: fresh) }
    }
}

extension EPGRefreshTests {
    @Test func multiSourceIsolationOffsetPruningAndMapping() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = EPGSourceLibraryStore(directory: dir)
        let first = EPGSourceEntry(name:"First", configuration:.init(source:try .remote("https://example.invalid/a.xml")), offsetMinutes:60)
        let second = EPGSourceEntry(name:"Second", configuration:.init(source:try .remote("https://example.invalid/b.xml")))
        let now = Date(timeIntervalSince1970: 1_000_000)
        let rawA = Guide(stations:["same":["First"]], programmes:[
            Programme(station:"same",start:now.addingTimeInterval(-100_000),stop:now.addingTimeInterval(-96_000),titles:[.init("en","Expired")]),
            Programme(station:"same",start:now.addingTimeInterval(-3700),stop:now.addingTimeInterval(-3500),titles:[.init("en","Shifted current")]),
            Programme(station:"same",start:now.addingTimeInterval(-3400),stop:now.addingTimeInterval(-3200),titles:[.init("en","Shifted next")])
        ])
        let rawB = Guide(stations:["same":["Second"]], programmes:[Programme(station:"same",start:now,stop:now.addingTimeInterval(600),titles:[.init("en","Second source")])])
        let mapped = EPGSourceLibrary.stationID(sourceID:first.id,station:"same")
        var library = EPGSourceLibrary(sources:[first,second], mapping:["user-channel":mapped])
        try store.save(library)
        try store.saveGuide(rawA,for:first.id)
        try store.saveGuide(rawB,for:second.id)
        #expect(try store.load() == library)
        #expect(try store.loadGuide(for:first.id) == rawA)
        #expect(try store.loadGuide(for:second.id) == rawB)
        let caches = [first.id:rawA,second.id:rawB]
        var result = try library.combine(caches:caches,at:now)
        #expect(result.stations.count == 2)
        #expect(!result.programmes.contains{$0.title(language:"en") == "Expired"})
        let channel = Channel(id:"user-channel",name:"Ambiguous",url:"",tvgID:"same")
        let pair = result.currentAndNext(channel,at:now)
        #expect(pair.current?.title(language:"en") == "Shifted current")
        #expect(pair.next?.title(language:"en") == "Shifted next")
        #expect(result.resolve(Channel(name:"Unknown",url:"",tvgID:"same")) == nil)
        library.sources[1].configuration.recordFailure(at:now)
        result = try library.combine(caches:caches,at:now)
        #expect(result.programmes.contains{$0.title(language:"en") == "Second source"})
        library.sources.removeLast()
        result = try library.combine(caches:caches,at:now)
        #expect(result.stations.count == 1)
        #expect(try store.loadGuide(for:second.id) == rawB)
        #expect(result.mapping["user-channel"] == mapped)
    }
}

extension EPGRefreshTests {
    @Test func atomicCommitPublishesOnlyValidCache() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = EPGSourceLibraryStore(directory:dir)
        let entry = EPGSourceEntry(name:"Source",configuration:.init(source:try .remote("https://example.invalid/guide.xml")))
        let library = EPGSourceLibrary(sources:[entry])
        let guide = try XMLTV.parse(Data(validXML.utf8))
        let committed = try store.commitRefresh(guide,for:entry.id,updating:library)
        #expect(committed.sources[0].cacheRevision != nil)
        #expect(try store.load() == committed)
        #expect(try store.loadGuide(for:entry.id) == guide)
        #expect(throws:(any Error).self) { _ = try store.commitRefresh(Guide(),for:entry.id,updating:committed) }
        #expect(try store.load() == committed)
        #expect(try store.loadGuide(for:entry.id) == guide)

        // Simulate failure at the metadata commit point in a synthetic directory.
        let config = dir.appendingPathComponent("epg-sources.json")
        let backup = dir.appendingPathComponent("saved-metadata.json")
        try FileManager.default.moveItem(at:config,to:backup)
        try FileManager.default.createDirectory(at:config,withIntermediateDirectories:false)
        let existing = try FileManager.default.contentsOfDirectory(atPath:dir.path).sorted()
        var replacement = guide
        replacement.programmes[0].titles = [.init("en","Different")]
        #expect(throws:(any Error).self) { _ = try store.commitRefresh(replacement,for:entry.id,updating:committed) }
        #expect(try store.loadGuide(for:committed.sources[0]) == guide)
        #expect(try FileManager.default.contentsOfDirectory(atPath:dir.path).sorted() == existing)
    }
}

struct RemoteEPGRefreshRegression {
    @Test(.enabled(if:ProcessInfo.processInfo.environment["VION_TEST_REFRESH_URL"] != nil))
    func remoteSourceInvalidResponseRetainsPreviousGuide()async throws{
        let url=try #require(ProcessInfo.processInfo.environment["VION_TEST_REFRESH_URL"])
        let source=try EPGSource.remote(url+"/epg")
        let guide=try await EPGRefresh.fetch(source)
        #expect(guide.stations.count==1 && guide.programmes.count==1)
        do{_ = try await EPGRefresh.fetch(source,preservingMappingFrom:guide);Issue.record("malformed EPG accepted")}catch{}
        #expect(guide.programmes.count==1)
    }
}
