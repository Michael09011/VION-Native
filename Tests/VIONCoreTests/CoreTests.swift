import Testing
import Foundation
@testable import VIONCore
struct CoreTests {
    @Test func testM3U()throws{
        let p=try PlaylistParser.parse(Data("#EXTM3U\n#EXTINF:-1 tvg-id=\"tbs\" tvg-country=\"JP\" group-title=\"News, World\",TBS HD\n#EXTVLCOPT:http-user-agent=VION\nhttps://example.invalid/live.m3u8\n#EXTINF:-1,Invalid\nfile:///etc/passwd\n".utf8),name:"Synthetic")
        #expect(p.channels.count == 1);#expect(p.skipped == 1);#expect(p.channels[0].category == "News, World");#expect(p.channels[0].tvgID == "tbs");#expect(p.channels[0].headers["User-Agent"] == "VION")
    }
    @Test func testJSON()throws{
        let p=try PlaylistParser.parse(Data(#"{"categories":[{"id":2,"name":"News"}],"data":{"channels":[{"id":1,"name":"C","stream_url":"https://example.invalid/x","category_id":2,"tvg_id":"c","headers":{"cookie":"blocked","referer":"https://example.invalid/"}}]}}"#.utf8),name:"S")
        #expect(p.channels[0].category == "News");#expect(p.channels[0].headers["Cookie"] == nil);#expect(p.channels[0].headers["Referer"] == "https://example.invalid/")
    }
    @Test func testHeaderFormsAndIsolation() throws {
        let data = Data("""
        #EXTM3U
        #EXTINF:-1 http-user-agent="attribute-agent",First
        #EXTVLCOPT:http-user-agent=vlc-agent
        #EXTHTTP:{"User-Agent":"json-agent","referer":"https://example.invalid/watch","Authorization":"reject"}
        #KODIPROP:inputstream.adaptive.manifest_headers=Origin=https%3A%2F%2Fexample.invalid
        https://example.invalid/one.m3u8|User-Agent=pipe%20agent
        #EXTINF:-1,Second
        https://example.invalid/two.m3u8
        """.utf8)
        let list=try PlaylistParser.parse(data,name:"Synthetic")
        #expect(list.channels[0].headers == ["User-Agent":"pipe agent","Referer":"https://example.invalid/watch","Origin":"https://example.invalid"])
        #expect(list.channels[1].headers.isEmpty)
        let json=Data(#"[{"title":"JSON","url":"https://example.invalid/one","http_headers":{"user_agent":"base","Origin":"https://example.invalid"},"userAgent":"override","http_referrer":"https://example.invalid/watch","cookie":"reject"}]"#.utf8)
        let parsed=try PlaylistParser.parse(json,name:"JSON")
        #expect(parsed.channels[0].headers == ["User-Agent":"override","Referer":"https://example.invalid/watch","Origin":"https://example.invalid"])
    }
    @Test func testHLS()throws{
        let input=Data("#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nsegment.ts".utf8)
        #expect(throws: (any Error).self) { _ = try PlaylistParser.parse(input,name:"HLS") }
        let p=try PlaylistParser.parse(input,name:"HLS",base:URL(string:"https://example.invalid/manifest.m3u8"))
        #expect(p.channels.count == 1);#expect(p.channels[0].url == "https://example.invalid/manifest.m3u8")
    }
    @Test func testHeadersAndURL(){
        #expect(PlaylistParser.address("file:///tmp/private") == "")
        #expect(PlaylistParser.address("https://a.invalid/a\n") == "")
        #expect(PlaylistParser.safeHeaders(["User-Agent":"a\rb","Origin":"https://a.invalid/?secret=1","Authorization":"bad"]) == [:])
    }
    @Test func testFiltersAndReplace()throws{
        var l=Library();let a=Channel(id:"a",name:"TBS HD",url:"https://example.invalid/a",category:"News",country:"JP",tvgID:"tbs",favorite:true,watched:Date())
        l.playlists=[Playlist(id:"p",name:"P",format:"m3u",channels:[a],inspected:1)]
        #expect(l.filtered(search:"tbs",country:"JP",favoritesOnly:true).map(\.id) == ["a"])
        let b=Channel(name:"TBS HD",url:"https://example.invalid/b",category:"News",country:"JP",tvgID:"tbs")
        try l.replacePlaylist(Playlist(name:"P",format:"m3u",channels:[b],inspected:1),id:"p")
        #expect(l.channels.first?.id == "a");#expect(l.favorites.count == 1);#expect(l.recent.count == 1)
    }
    @Test func testCredentialRejection()throws{
        let d=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);let file=d.appendingPathComponent("profile.json");defer{try? FileManager.default.removeItem(at:d)}
        var l=Library();l.playlists=[try PlaylistParser.direct(name:"Test",url:"https://example.invalid/x?token=test")]
        #expect(CredentialPolicy.sensitive(l.channels[0].url))
        #expect(throws: (any Error).self) { _ = try ProfileStore(url:file,secrets:nil).save(l) };#expect(!(FileManager.default.fileExists(atPath:file.path)))
    }
    @Test func testPersistence()throws{
        let d=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:d)}
        let p=ProfileStore(url:d.appendingPathComponent("profile.json"),secrets:nil);var l=Library();l.playlists=[try PlaylistParser.direct(name:"Test",url:"https://example.invalid/live.m3u8")];try p.save(l);#expect(try p.load() == l)
    }
    @Test func testLocalProfileMigrationNoSecrets() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let old=directory.appendingPathComponent("library.json"),new=directory.appendingPathComponent("library-local.json")
        var lib=Library();lib.playlists=[Playlist(id:"p",name:"Test",kind:"remote",location:"https://example.invalid/list",format:"m3u",channels:[Channel(id:"old",name:"Test",url:"",tvgID:"test",favorite:true,needsCredentials:true)],inspected:1)]
        let original=try JSONEncoder().encode(lib);try original.write(to:old)
        let store=LocalProfileStore(url:new,legacyURL:old);var loaded=try store.load()
        let source=Playlist(name:"Test",format:"m3u",channels:[Channel(name:"Test",url:"https://example.invalid/live",tvgID:"test",headers:["User-Agent":"VION"])],inspected:1)
        let n=loaded.restoreMissingEndpoints(from:source,id:"p");#expect(n==1);#expect(loaded.channels[0].favorite);#expect(loaded.channels[0].id=="old");#expect(loaded.channels[0].headers["User-Agent"]=="VION")
        try store.save(loaded);#expect(try store.load()==loaded);#expect(try Data(contentsOf:old)==original)
        let attrs=try FileManager.default.attributesOfItem(atPath:new.path);#expect((attrs[.posixPermissions] as? NSNumber)?.intValue==0o600)
    }
    @Test func testBoundedData()throws{
        #expect(throws: (any Error).self) { _ = try BoundedData.unpack(Data(repeating:1,count:10),inputLimit:5,outputLimit:20) }
        #expect(throws: (any Error).self) { _ = try BoundedData.unpack(Data([0x1f,0x8b,0]),inputLimit:100,outputLimit:100) }
    }
    @Test func testInvalidXMLAndEmpty()throws{
        #expect(throws: (any Error).self) { _ = try PlaylistParser.parse(Data("<html>".utf8),name:"S") }
        #expect(throws: (any Error).self) { _ = try PlaylistParser.parse(Data("[]".utf8),name:"S") }
    }
    @Test func testLegacyMigration() throws {
        // Fixture created only by the test harness, never against user data.
        let path=try #require(ProcessInfo.processInfo.environment["VION_LEGACY_FIXTURE"], "Run scripts/test.sh for SQLite fixture")
        let snap=try LegacyImport.read(URL(fileURLWithPath:path))
        #expect(snap.library.playlists.count == 1);#expect(snap.library.channels.first?.favorite == true);#expect(snap.library.language == "ja");#expect(snap.guideRows.count == 1);#expect(snap.mappings["legacy-channel-1"] == "1:station")
    }
}
