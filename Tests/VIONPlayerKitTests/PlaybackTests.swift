import XCTest
import VIONPlayerKit
final class PlaybackTests:XCTestCase {
    func testRateLimitAndRetryCap(){
        XCTAssertEqual(RetryPolicy.delay(attempt:0,failure:.transport(status:429,retryAfter:25)),25)
        XCTAssertNil(RetryPolicy.delay(attempt:3,failure:.transport(status:429,retryAfter:nil)))
        XCTAssertNil(RetryPolicy.delay(attempt:0,failure:.transport(status:429,retryAfter:121)))
        XCTAssertNil(RetryPolicy.delay(attempt:0,failure:.decoder))
        XCTAssertNil(RetryPolicy.delay(attempt:0,failure:.transport(status:401,retryAfter:nil)))
    }
    func testFrameStall(){
        var f=FrameWatch()
        XCTAssertFalse(f.observe(now:0,frameAt:nil,expected:true,observing:true))
        XCTAssertTrue(f.observe(now:13,frameAt:nil,expected:true,observing:true))
        XCTAssertFalse(f.observe(now:14,frameAt:nil,expected:false,observing:true))
        XCTAssertFalse(f.observe(now:15,frameAt:15,expected:true,observing:true))
    }
}
