import Testing
import Foundation
@testable import VIONCaptionKit
private struct MockTranslator:CaptionTranslator{func translate(_ text:String,source:String,target:String)async throws->String {try await Task.sleep(for:.milliseconds(20));return "translated"}}
struct CaptionTests {
    @Test func testSRT(){let cue=CaptionCue(start:1.5,end:3,original:"테스트",translated:"test",final:true);#expect(CaptionExport.text([cue],format:.srt) == "1\n00:00:01,500 --> 00:00:03,000\n테스트\ntest\n");#expect(CaptionExport.text([cue],format:.vtt).hasPrefix("WEBVTT\n\n"))}
    @Test func testVolatileAndFinal()async throws{
        let p=CaptionPipeline();let g=await p.switchChannel()
        let draft=CaptionCue(start:0,end:1,original:"a",final:false)
        await p.submit(draft,generation:g,source:"ja",target:"ko")
        let a=await p.snapshot();#expect(a.count == 1);#expect(!(a[0].final))
        await p.submit(.init(id:draft.id,start:0,end:1,original:"final",final:true),generation:g,source:"ja",target:"ko",translator:MockTranslator())
        try await Task.sleep(for:.milliseconds(100));let b=await p.snapshot();#expect(b.count == 1);#expect(b[0].translated == "translated")
    }
    @Test func testSwitchCancels()async throws{
        let p=CaptionPipeline();let g=await p.switchChannel()
        await p.submit(.init(start:0,end:1,original:"old",final:true),generation:g,source:"ja",target:"ko",translator:MockTranslator())
        let next=await p.switchChannel();await p.submit(.init(start:0,end:1,original:"stale",final:true),generation:g,source:"ja",target:"ko")
        await p.submit(.init(start:0,end:1,original:"new",final:true),generation:next,source:"ja",target:"ko")
        try await Task.sleep(for:.milliseconds(80));let rows=await p.snapshot();#expect(rows.map(\.original) == ["new"]);#expect(rows[0].translated == nil)
    }
    @Test func testBounded()async{
        let p=CaptionPipeline(maxCues:2,maxPending:1);let g=await p.switchChannel()
        for i in 0...4{await p.submit(.init(start:Double(i),end:Double(i+1),original:"\(i)",final:true),generation:g,source:"en",target:"ko")}
        let n=await p.snapshot();#expect(n.map(\.original) == ["3","4"])
    }
}

#if os(macOS)
@preconcurrency import Speech

struct AuthorizationCallbackTests {
    @MainActor @Test func testAuthorizationCallbackOffMainQueue() async {
        let status = await AppleCaptionController.speechAuthorization { callback in
            DispatchQueue.global(qos: .default).async { callback(.denied) }
        }
        #expect(status == .denied)
    }
}
#endif
