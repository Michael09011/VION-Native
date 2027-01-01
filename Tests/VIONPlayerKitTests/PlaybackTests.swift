import Testing
import Foundation
import VIONPlayerKit
struct PlaybackTests {
    @Test func testRateLimitAndRetryCap(){
        #expect(RetryPolicy.delay(attempt:0,failure:.transport(status:429,retryAfter:25)) == 25)
        #expect(RetryPolicy.delay(attempt:0,failure:.transport(status:429,retryAfter:nil)) == nil)
        #expect(RetryPolicy.delay(attempt:3,failure:.transport(status:503,retryAfter:nil)) == nil)
        #expect(RetryPolicy.delay(attempt:0,failure:.transport(status:429,retryAfter:121)) == nil)
        #expect(RetryPolicy.delay(attempt:0,failure:.decoder) == nil)
        #expect(RetryPolicy.delay(attempt:0,failure:.transport(status:401,retryAfter:nil)) == nil)
        #expect(RetryPolicy.delay(attempt:1,failure:.transport(status:nil,retryAfter:nil),maximumAttempts:2) == 2)
        #expect(RetryPolicy.delay(attempt:2,failure:.transport(status:nil,retryAfter:nil),maximumAttempts:2) == nil)
    }
    @Test func testFrameStall(){
        var f=FrameWatch()
        for i in 0..<12{let observation1=f.observe(now:Double(i),frameAt:nil,expected:true,observing:true);#expect(!observation1)}
        let observation2=f.observe(now:12,frameAt:nil,expected:true,observing:true);#expect(observation2)
        let observation3=f.observe(now:13,frameAt:nil,expected:false,observing:true);#expect(!observation3)
        let observation4=f.observe(now:14,frameAt:14,expected:true,observing:true);#expect(!observation4)
        let observation5=f.observe(now:30,frameAt:14,expected:true,observing:true);#expect(!observation5) // sleep/event-loop gap
        let observation6=f.observe(now:31,frameAt:30,expected:true,observing:false);#expect(!observation6)
    }
    @Test func testLiveEndClassification(){
        #expect(RetryPolicy.isRemote("https://example.invalid/playlist.m3u8"))
        #expect(!RetryPolicy.isRemote("file:///tmp/sample"))
        #expect(RetryPolicy.endFailure(error:0,status:nil,eof:true,remote:true,isLive:true,hasPlayed:true) == .transport(status:nil,retryAfter:nil))
        #expect(RetryPolicy.endFailure(error:0,status:nil,eof:true,remote:true,isLive:false,hasPlayed:true) == .stopped)
        #expect(RetryPolicy.endFailure(error:-13,status:403,eof:false,remote:true,isLive:true,hasPlayed:false) == .transport(status:403,retryAfter:nil))
        #expect(RetryPolicy.endFailure(error:-17,status:nil,eof:false,remote:true,isLive:true,hasPlayed:false) == .decoder)
        #expect(RetryPolicy.endFailure(error:-20,status:nil,eof:false,remote:true,isLive:true,hasPlayed:false) == .permanent)
    }
    @Test func testPlaybackProgressAndPause(){
        var watch=PlaybackProgressWatch()
        for i in 0..<12{let observation7=watch.observe(now:Double(i),state:.playing,timePos:3,seeking:false,userPaused:false);#expect(observation7==nil)}
        let observation8=watch.observe(now:12,state:.playing,timePos:3,seeking:false,userPaused:false);#expect(observation8==PlaybackStall.noProgress)
        let observation9=watch.observe(now:13,state:.paused,timePos:3,seeking:false,userPaused:true);#expect(observation9==nil)
        for i in 14...30{let observation10=watch.observe(now:Double(i),state:.playing,timePos:Double(i),seeking:false,userPaused:false);#expect(observation10==nil)}
        let observation11=watch.observe(now:60,state:.playing,timePos:30,seeking:false,userPaused:false);#expect(observation11==nil)
        let observation12=watch.observe(now:61,state:.playing,timePos:30,seeking:true,userPaused:false);#expect(observation12==nil)
    }
    @Test func testOpeningAndCacheTimeouts(){
        var watch=PlaybackProgressWatch()
        for i in 0..<25{let observation13=watch.observe(now:Double(i),state:.loading,timePos:nil,seeking:false,userPaused:false);#expect(observation13==nil)}
        let observation14=watch.observe(now:25,state:.loading,timePos:nil,seeking:false,userPaused:false);#expect(observation14==PlaybackStall.opening)
        watch.reset()
        for i in 0..<20{let observation15=watch.observe(now:Double(i),state:.buffering,timePos:nil,seeking:false,userPaused:false);#expect(observation15==nil)}
        let observation16=watch.observe(now:20,state:.buffering,timePos:nil,seeking:false,userPaused:false);#expect(observation16==PlaybackStall.buffering)
        watch.reset()
        for i in 0...30{let observation17=watch.observe(now:Double(i),state:.playing,timePos:nil,seeking:false,userPaused:false);#expect(observation17==nil)} // unavailable position is not evidence
    }
    @Test func testAspectAndTrackDisplay(){
        #expect(PlaybackAspectRatio.fill.mpvOptions["panscan"]=="1")
        #expect(PlaybackAspectRatio.original.mpvOptions["panscan"]=="0")
        #expect(PlaybackAspectRatio.stretch.mpvOptions["keepaspect"]=="no")
        #expect(PlaybackAspectRatio.ratio16x9.mpvOptions["video-aspect-override"]=="16:9")
        #expect(PlaybackAspectRatio.ratio4x3.mpvOptions["video-aspect-override"]=="4:3")
        #expect(PlaybackTrack(id:2,title:"AAC",language:"ko",codec:nil,selected:true).label=="#2 · AAC · ko")
        #expect(PlaybackTrack(id:4).label=="#4")
        #expect(PlaybackTrack(id:4,title:"A\nB").label=="#4 · AB")
    }
}
