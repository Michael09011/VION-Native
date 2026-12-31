import XCTest
@testable import VIONCaptionKit
private struct MockTranslator:CaptionTranslator{func translate(_ text:String,source:String,target:String)async throws->String {try await Task.sleep(for:.milliseconds(20));return "translated"}}
final class CaptionTests:XCTestCase,@unchecked Sendable{
    func testSRT(){let cue=CaptionCue(start:1.5,end:3,original:"테스트",translated:"test",final:true);XCTAssertEqual(CaptionExport.text([cue],format:.srt),"1\n00:00:01,500 --> 00:00:03,000\n테스트\ntest\n");XCTAssertTrue(CaptionExport.text([cue],format:.vtt).hasPrefix("WEBVTT\n\n"))}
    func testVolatileAndFinal()async throws{
        let p=CaptionPipeline();let g=await p.switchChannel()
        let draft=CaptionCue(start:0,end:1,original:"a",final:false)
        await p.submit(draft,generation:g,source:"ja",target:"ko")
        let a=await p.snapshot();XCTAssertEqual(a.count,1);XCTAssertFalse(a[0].final)
        await p.submit(.init(id:draft.id,start:0,end:1,original:"final",final:true),generation:g,source:"ja",target:"ko",translator:MockTranslator())
        try await Task.sleep(for:.milliseconds(100));let b=await p.snapshot();XCTAssertEqual(b.count,1);XCTAssertEqual(b[0].translated,"translated")
    }
    func testSwitchCancels()async throws{
        let p=CaptionPipeline();let g=await p.switchChannel()
        await p.submit(.init(start:0,end:1,original:"old",final:true),generation:g,source:"ja",target:"ko",translator:MockTranslator())
        let next=await p.switchChannel();await p.submit(.init(start:0,end:1,original:"stale",final:true),generation:g,source:"ja",target:"ko")
        await p.submit(.init(start:0,end:1,original:"new",final:true),generation:next,source:"ja",target:"ko")
        try await Task.sleep(for:.milliseconds(80));let rows=await p.snapshot();XCTAssertEqual(rows.map(\.original),["new"]);XCTAssertNil(rows[0].translated)
    }
    func testBounded()async{
        let p=CaptionPipeline(maxCues:2,maxPending:1);let g=await p.switchChannel()
        for i in 0...4{await p.submit(.init(start:Double(i),end:Double(i+1),original:"\(i)",final:true),generation:g,source:"en",target:"ko")}
        let n=await p.snapshot();XCTAssertEqual(n.map(\.original),["3","4"])
    }
}
