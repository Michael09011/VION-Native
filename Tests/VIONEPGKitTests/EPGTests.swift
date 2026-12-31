import XCTest
import VIONCore
@testable import VIONEPGKit
final class EPGTests:XCTestCase {
    let xml="""
    <tv><channel id="tbs"><display-name>TBS HD</display-name><display-name>TBSテレビ</display-name></channel>
    <programme channel="tbs" start="20270101120000 +0900" stop="20270101130000 +0900"><title lang="en">News</title><title lang="ja">ニュース</title><title lang="ko">뉴스</title><desc>Demo</desc></programme>
    <programme channel="bogus" start="20270101120000 +0900" stop="20270101130000 +0900"><title>Ignored</title></programme></tv>
    """
    func testProgramme()throws{
        let g=try XMLTV.parse(Data(xml.utf8));XCTAssertEqual(g.programmes.count,1)
        let ch=Channel(name:"TBS",url:"https://example.invalid/tbs",tvgID:"tbs")
        let now=XMLTV.timestamp("20270101123000 +0900")!
        XCTAssertEqual(g.current(ch,at:now)?.title(language:"ko"),"뉴스")
        XCTAssertEqual(g.current(ch,at:now)?.title(language:"ja"),"ニュース")
        XCTAssertEqual(g.current(ch,at:now)?.title(language:"en"),"News")
        XCTAssertEqual(g.current(ch,at:now)!.progress(at:now),0.5,accuracy:0.001)
    }
    func testAmbiguous()throws{let g=Guide(stations:["a":["News"],"b":["NEWS HD"]]);XCTAssertNil(g.resolve(.init(name:"News",url:"")));var copy=g;copy.mapping["c"]="b";XCTAssertEqual(copy.resolve(.init(id:"c",name:"News",url:"")),"b")}
    func testDTD(){XCTAssertThrowsError(try XMLTV.parse(Data("<!DOCTYPE tv [<!ENTITY data SYSTEM 'file:///etc/passwd'>]><tv>&data;</tv>".utf8)))}
    func testTimezone(){XCTAssertEqual(XMLTV.timestamp("20270101120000 +0900"),XMLTV.timestamp("20270101030000 Z"));XCTAssertNil(XMLTV.timestamp("bad"))}
}
