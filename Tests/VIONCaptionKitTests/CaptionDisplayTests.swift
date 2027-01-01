// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import VIONCaptionKit

struct CaptionDisplayTests {
    @Test func preferencesRoundTripAndBounds() throws {
        let input=CaptionDisplayPreferences(fontFamily:.monospaced,fontSize:32,
            originalColor:.init(red:0.2,green:0.5,blue:0.7),translationColor:.white,backgroundColor:.black,
            backgroundOpacity:0.4,position:.top,displayDuration:4,mode:.translation,syncOffset:1.25)
        let decoded=try JSONDecoder().decode(CaptionDisplayPreferences.self,from:JSONEncoder().encode(input))
        #expect(decoded==input)
        let old=try JSONDecoder().decode(CaptionDisplayPreferences.self,from:Data(#"{"fontSize":100,"backgroundOpacity":-2,"displayDuration":0,"syncOffset":9,"position":"unknown"}"#.utf8))
        #expect(old.fontSize==48);#expect(old.backgroundOpacity==0);#expect(old.displayDuration==1)
        #expect(old.syncOffset==5);#expect(old.position == .bottom);#expect(old.fontFamily == .system)
        let invalid=CaptionDisplayPreferences(fontSize:.infinity,originalColor:.init(red:.nan,green:2,blue:-1),displayDuration:.nan,syncOffset:.infinity).normalized
        #expect(invalid.fontSize==20);#expect(invalid.originalColor == .init(red:0,green:1,blue:0));#expect(invalid.displayDuration==8);#expect(invalid.syncOffset==0)
    }
    @Test func expirationUsesElapsedTimeWithoutLosingHistory() {
        var timeline=CaptionDisplayTimeline()
        let cue=CaptionCue(start:0,end:1,original:"日本語",final:true)
        let preferences=CaptionDisplayPreferences(displayDuration:2)
        let first=timeline.update(cues:[cue],audioTime:1.2)
        #expect(first.presentation(preferences:preferences).original=="日本語")
        #expect(timeline.update(cues:[cue],audioTime:3.19).presentation(preferences:preferences).hasText)
        #expect(!timeline.update(cues:[cue],audioTime:3.21).presentation(preferences:preferences).hasText)
        // Repeated snapshots of unchanged history must not refresh its lifetime.
        #expect(!timeline.update(cues:[cue],audioTime:8).presentation(preferences:preferences).hasText)
    }
    @Test func independentTranslationArrivalAndDisplayModes(){
        var timeline=CaptionDisplayTimeline()
        var cue=CaptionCue(start:0,end:1,original:"日本語",final:true)
        let draft=CaptionCue(start:1.1,end:2,original:"次の",final:false)
        let duration=CaptionDisplayPreferences(displayDuration:3)
        _=timeline.update(cues:[cue],audioTime:1.3)
        _=timeline.update(cues:[cue,draft],audioTime:2)
        cue.translated="한국어"
        let snapshot=timeline.update(cues:[cue,draft],audioTime:3)
        let pair=snapshot.presentation(preferences:duration)
        #expect(pair.original=="日本語");#expect(pair.translated=="한국어");#expect(pair.liveDraft=="次の")
        let original=snapshot.presentation(preferences:.init(displayDuration:3,mode:.original))
        #expect(original.original=="次の");#expect(original.translated==nil);#expect(original.liveDraft==nil)
        let translation=snapshot.presentation(preferences:.init(displayDuration:3,mode:.translation))
        #expect(translation.original==nil);#expect(translation.translated=="한국어");#expect(translation.liveDraft==nil)
        // A late translation gets its own configured interval, not the original's earlier expiry.
        #expect(timeline.update(cues:[cue,draft],audioTime:5.9).presentation(preferences:duration).translated=="한국어")
        #expect(!timeline.update(cues:[cue,draft],audioTime:6.01).presentation(preferences:duration).hasText)
    }
    @Test func syncUsesKnownResultsAndDoesNotPredict(){
        var timeline=CaptionDisplayTimeline()
        let cue=CaptionCue(start:0,end:1,original:"hello",translated:"안녕",final:true)
        let delayed=CaptionDisplayPreferences(displayDuration:2,syncOffset:1.5)
        #expect(!timeline.update(cues:[cue],audioTime:1.4).presentation(preferences:delayed).hasText)
        #expect(!timeline.update(cues:[cue],audioTime:2.89).presentation(preferences:delayed).hasText)
        #expect(timeline.update(cues:[cue],audioTime:2.91).presentation(preferences:delayed).translated=="안녕")
        #expect(!timeline.update(cues:[cue],audioTime:4.91).presentation(preferences:delayed).hasText)
        timeline.reset()
        let ahead=CaptionDisplayPreferences(displayDuration:2,syncOffset:-4)
        #expect(!timeline.update(cues:[],audioTime:1).presentation(preferences:ahead).hasText)
        #expect(timeline.update(cues:[cue],audioTime:3).presentation(preferences:ahead).translated=="안녕")
    }
    @Test func newerExpiredTextDoesNotRevealOlderLateResult(){
        var timeline=CaptionDisplayTimeline()
        var old=CaptionCue(start:0,end:1,original:"old",final:true)
        let newer=CaptionCue(start:1,end:2,original:"new",translated:"new translation",final:true)
        let p=CaptionDisplayPreferences(displayDuration:1,mode:.translation)
        _=timeline.update(cues:[old,newer],audioTime:2.5)
        old.translated="late"
        let later=timeline.update(cues:[old,newer],audioTime:4)
        #expect(!later.presentation(preferences:p).hasText)
    }
    @Test func resetClearsDisplayAndTimedQueue(){
        var timeline=CaptionDisplayTimeline(capacity:2)
        let cues=(0..<4).map{CaptionCue(start:Double($0),end:Double($0+1),original:"\($0)",final:true)}
        #expect(timeline.update(cues:cues,audioTime:4).presentation(preferences:.init()).original=="3")
        timeline.reset()
        #expect(!timeline.update(cues:[],audioTime:0).presentation(preferences:.init()).hasText)
    }
    @Test func pipelineRejectsOutOfOrderLifecycleOperations()async throws {
        let pipeline=CaptionPipeline()
        let newer=try #require(await pipeline.beginSession(epoch:2,grouping:nil))
        await pipeline.submit(.init(start:0,end:1,original:"new session",final:true),generation:newer,source:"en",target:"en")
        #expect(await pipeline.beginSession(epoch:1,grouping:nil)==nil)
        #expect(await pipeline.snapshot().first?.original=="new session")
        let stopped=try #require(await pipeline.beginSession(epoch:3,grouping:nil))
        #expect(stopped != newer)
        await pipeline.submit(.init(start:0,end:1,original:"stale",final:true),generation:newer,source:"en",target:"en")
        #expect(await pipeline.snapshot().isEmpty)
        #expect(await pipeline.translationStats().pending==0)
    }
}
