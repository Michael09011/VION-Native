import Testing
import Foundation
import VIONPlayerKit
struct PlaybackTests {
    @Test func testRateLimitAndRetryCap(){
        #expect(RetryPolicy.delay(attempt:0,failure:.transport(status:429,retryAfter:25)) == 25)
        #expect(RetryPolicy.delay(attempt:3,failure:.transport(status:429,retryAfter:nil)) == nil)
        #expect(RetryPolicy.delay(attempt:0,failure:.transport(status:429,retryAfter:121)) == nil)
        #expect(RetryPolicy.delay(attempt:0,failure:.decoder) == nil)
        #expect(RetryPolicy.delay(attempt:0,failure:.transport(status:401,retryAfter:nil)) == nil)
    }
    @Test func testFrameStall(){
        var f=FrameWatch()
        let observation1 = f.observe(now:0,frameAt:nil,expected:true,observing:true); #expect(!observation1)
        let observation2 = f.observe(now:13,frameAt:nil,expected:true,observing:true); #expect(observation2)
        let observation3 = f.observe(now:14,frameAt:nil,expected:false,observing:true); #expect(!observation3)
        let observation4 = f.observe(now:15,frameAt:15,expected:true,observing:true); #expect(!observation4)
    }
}
