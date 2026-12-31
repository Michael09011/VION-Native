import XCTest
import Foundation
@testable import VIONCore
final class CoreTests:XCTestCase{
    func testM3U()throws{
        let p=try PlaylistParser.parse(Data("#EXTM3U\n#EXTINF:-1 tvg-id=\"tbs\" tvg-country=\"JP\" group-title=\"News, World\",TBS HD\n#EXTVLCOPT:http-user-agent=VION\nhttps://example.invalid/live.m3u8\n#EXTINF:-1,Invalid\nfile:///etc/passwd\n".utf8),name:"Synthetic")
        XCTAssertEqual(p.channels.count,1);XCTAssertEqual(p.skipped,1);XCTAssertEqual(p.channels[0].category,"News, World");XCTAssertEqual(p.channels[0].tvgID,"tbs");XCTAssertEqual(p.channels[0].headers["User-Agent"],"VION")
    }
    func testJSON()throws{
        let p=try PlaylistParser.parse(Data(#"{"categories":[{"id":2,"name":"News"}],"data":{"channels":[{"id":1,"name":"C","stream_url":"https://example.invalid/x","category_id":2,"tvg_id":"c","headers":{"cookie":"blocked","referer":"https://example.invalid/"}}]}}"#.utf8),name:"S")
        XCTAssertEqual(p.channels[0].category,"News");XCTAssertNil(p.channels[0].headers["Cookie"]);XCTAssertEqual(p.channels[0].headers["Referer"],"https://example.invalid/")
    }
    func testHLS()throws{
        let input=Data("#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nsegment.ts".utf8)
        XCTAssertThrowsError(try PlaylistParser.parse(input,name:"HLS"))
        let p=try PlaylistParser.parse(input,name:"HLS",base:URL(string:"https://example.invalid/manifest.m3u8"))
        XCTAssertEqual(p.channels.count,1);XCTAssertEqual(p.channels[0].url,"https://example.invalid/manifest.m3u8")
    }
    func testHeadersAndURL(){
        XCTAssertEqual(PlaylistParser.address("file:///tmp/private"),"")
        XCTAssertEqual(PlaylistParser.address("https://a.invalid/a\n"),"")
        XCTAssertEqual(PlaylistParser.safeHeaders(["User-Agent":"a\rb","Origin":"https://a.invalid/?secret=1","Authorization":"bad"]),[:])
    }
    func testFiltersAndReplace()throws{
        var l=Library();let a=Channel(id:"a",name:"TBS HD",url:"https://example.invalid/a",category:"News",country:"JP",tvgID:"tbs",favorite:true,watched:Date())
        l.playlists=[Playlist(id:"p",name:"P",format:"m3u",channels:[a],inspected:1)]
        XCTAssertEqual(l.filtered(search:"tbs",country:"JP",favoritesOnly:true).map(\.id),["a"])
        let b=Channel(name:"TBS HD",url:"https://example.invalid/b",category:"News",country:"JP",tvgID:"tbs")
        try l.replacePlaylist(Playlist(name:"P",format:"m3u",channels:[b],inspected:1),id:"p")
        XCTAssertEqual(l.channels.first?.id,"a");XCTAssertEqual(l.favorites.count,1);XCTAssertEqual(l.recent.count,1)
    }
    func testCredentialRejection()throws{
        let d=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);let file=d.appendingPathComponent("profile.json");defer{try? FileManager.default.removeItem(at:d)}
        var l=Library();l.playlists=[try PlaylistParser.direct(name:"Test",url:"https://example.invalid/x?token=test")]
        XCTAssertTrue(CredentialPolicy.sensitive(l.channels[0].url))
        XCTAssertThrowsError(try ProfileStore(url:file,secrets:nil).save(l));XCTAssertFalse(FileManager.default.fileExists(atPath:file.path))
    }
    func testPersistence()throws{
        let d=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);defer{try? FileManager.default.removeItem(at:d)}
        let p=ProfileStore(url:d.appendingPathComponent("profile.json"),secrets:nil);var l=Library();l.playlists=[try PlaylistParser.direct(name:"Test",url:"https://example.invalid/live.m3u8")];try p.save(l);XCTAssertEqual(try p.load(),l)
    }
    func testBoundedData()throws{
        XCTAssertThrowsError(try BoundedData.unpack(Data(repeating:1,count:10),inputLimit:5,outputLimit:20))
        XCTAssertThrowsError(try BoundedData.unpack(Data([0x1f,0x8b,0]),inputLimit:100,outputLimit:100))
    }
    func testInvalidXMLAndEmpty()throws{
        XCTAssertThrowsError(try PlaylistParser.parse(Data("<html>".utf8),name:"S"))
        XCTAssertThrowsError(try PlaylistParser.parse(Data("[]".utf8),name:"S"))
    }
    func testLegacyMigration() throws {
        // Fixture created only by the test harness, never against user data.
        guard let path=ProcessInfo.processInfo.environment["VION_LEGACY_FIXTURE"] else{throw XCTSkip("Run scripts/test.sh for SQLite test")}
        let snap=try LegacyImport.read(URL(fileURLWithPath:path))
        XCTAssertEqual(snap.library.playlists.count,1);XCTAssertEqual(snap.library.channels.first?.favorite,true);XCTAssertEqual(snap.library.language,"ja");XCTAssertEqual(snap.guideRows.count,1);XCTAssertEqual(snap.mappings["legacy-channel-1"],"1:station")
    }
}
