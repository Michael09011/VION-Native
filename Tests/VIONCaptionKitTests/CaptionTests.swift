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
    @Test func testCompletedTranslationStaysVisibleWithNextDraft() async throws {
        let p=CaptionPipeline();let g=await p.switchChannel()
        let utterance=CaptionCue(start:0,end:2,original:"first",final:true)
        await p.submit(utterance,generation:g,source:"ja",target:"ko",translator:MockTranslator())
        let next=CaptionCue(start:2,end:3,original:"next partial",final:false)
        await p.submit(next,generation:g,source:"ja",target:"ko")
        try await Task.sleep(for:.milliseconds(100));let cues=await p.snapshot()
        let view=CaptionPresentation(cues:cues);#expect(view.paired?.id==utterance.id);#expect(view.paired?.translated=="translated");#expect(view.live?.id==next.id)
        let stats=await p.translationStats();#expect(stats.completed==1)
        let later=CaptionCue(start:20,end:21,original:"later",final:false)
        #expect(CaptionPresentation(cues:cues+[later]).paired==nil)
        _ = await p.switchChannel();let reset=await p.translationStats();#expect(reset.completed==0)
    }
    @Test func testBounded()async{
        let p=CaptionPipeline(maxCues:2,maxPending:1);let g=await p.switchChannel()
        for i in 0...4{await p.submit(.init(start:Double(i),end:Double(i+1),original:"\(i)",final:true),generation:g,source:"en",target:"ko")}
        let n=await p.snapshot();#expect(n.map(\.original) == ["3","4"])
    }
}

#if os(macOS)
@preconcurrency import Speech

struct AppleTranslationIntegrationTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VION_TEST_APPLE_TRANSLATION"] == "1"))
    func testActualAppleTranslationWithNextDraft() async throws {
        let available=await AppleCaptionTranslator.installed(source:"ja-JP",target:"ko-KR");try #require(available)
        let pipeline=CaptionPipeline();let token=await pipeline.switchChannel()
        let sentence=CaptionCue(start:0,end:2,original:"今日は天気がいいです。",final:true)
        let next=CaptionCue(start:2,end:3,original:"次の文です。",final:false)
        await pipeline.submit(sentence,generation:token,source:"ja-JP",target:"ko-KR",translator:AppleCaptionTranslator())
        await pipeline.submit(next,generation:token,source:"ja-JP",target:"ko-KR")
        var view=CaptionPresentation(cues:await pipeline.snapshot())
        for _ in 0..<80{if view.paired != nil{break};try await Task.sleep(for:.milliseconds(100));view=CaptionPresentation(cues:await pipeline.snapshot())}
        let translated=try #require(view.paired?.translated)
        #expect(translated.unicodeScalars.contains{ (0xAC00...0xD7A3).contains($0.value) })
        #expect(view.paired?.id==sentence.id);#expect(view.live?.id==next.id)
    }
}
struct AuthorizationCallbackTests {
    @MainActor @Test func testAuthorizationCallbackOffMainQueue() async {
        let status = await AppleCaptionController.speechAuthorization { callback in
            DispatchQueue.global(qos: .default).async { callback(.denied) }
        }
        #expect(status == .denied)
    }
}
#endif
