import Testing
import Foundation
import VIONCore
@testable import VIONEPGKit
struct EPGTests {
    let xml="""
    <tv><channel id="tbs"><display-name>TBS HD</display-name><display-name>TBSテレビ</display-name></channel>
    <programme channel="tbs" start="20270101120000 +0900" stop="20270101130000 +0900"><title lang="en">News</title><title lang="ja">ニュース</title><title lang="ko">뉴스</title><desc>Demo</desc></programme>
    <programme channel="bogus" start="20270101120000 +0900" stop="20270101130000 +0900"><title>Ignored</title></programme></tv>
    """
    @Test func testProgramme()throws{
        let g=try XMLTV.parse(Data(xml.utf8));#expect(g.programmes.count == 1)
        let ch=Channel(name:"TBS",url:"https://example.invalid/tbs",tvgID:"tbs")
        let now=XMLTV.timestamp("20270101123000 +0900")!
        #expect(g.current(ch,at:now)?.title(language:"ko") == "뉴스")
        #expect(g.current(ch,at:now)?.title(language:"ja") == "ニュース")
        #expect(g.current(ch,at:now)?.title(language:"en") == "News")
        #expect(abs((g.current(ch,at:now)!.progress(at:now)) - (0.5)) <= 0.001)
    }
    @Test func testAmbiguous()throws{let g=Guide(stations:["a":["News"],"b":["NEWS HD"]]);#expect(g.resolve(.init(name:"News",url:"")) == nil);var copy=g;copy.mapping["c"]="b";#expect(copy.resolve(.init(id:"c",name:"News",url:"")) == "b")}
    @Test func testDTD(){#expect(throws: (any Error).self) { _ = try XMLTV.parse(Data("<!DOCTYPE tv [<!ENTITY data SYSTEM 'file:///etc/passwd'>]><tv>&data;</tv>".utf8)) }}
    @Test func testTimezone(){#expect(XMLTV.timestamp("20270101120000 +0900") == XMLTV.timestamp("20270101030000 Z"));#expect(XMLTV.timestamp("bad") == nil)}
}
