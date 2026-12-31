// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import VIONCore
public enum PlaybackState: String, Sendable, Codable {case idle, loading, playing, buffering, paused, failed}
public struct PlaybackDiagnostics: Sendable, Equatable {
    public var videoCodec:String?;public var audioCodec:String?;public var width:Int?;public var height:Int?;public var fps:Double?;public var bitrate:Double?;public var decoder:String?
    public init(videoCodec:String?=nil,audioCodec:String?=nil,width:Int?=nil,height:Int?=nil,fps:Double?=nil,bitrate:Double?=nil,decoder:String?=nil){self.videoCodec=videoCodec;self.audioCodec=audioCodec;self.width=width;self.height=height;self.fps=fps;self.bitrate=bitrate;self.decoder=decoder}
}
public enum FailureKind:Sendable,Equatable {case transport(status:Int?,retryAfter:Double?),decoder, permanent, stopped}
public struct RetryPolicy:Sendable {
    public static let maximum=3
    public static func delay(attempt:Int,failure:FailureKind)->Double?{
        guard (0..<maximum).contains(attempt) else{return nil}
        guard case .transport(let status,let retry)=failure else{return nil}
        if let status,![404,408,425,429,500,502,503,504].contains(status){return nil}
        if let retry,(!retry.isFinite || retry>120){return nil}
        return max(pow(2,Double(attempt))*(status==429 ? 10:1),retry ?? 0)
    }
    public static func retryAfter(_ value:String,now:Date)->Double?{
        if let n=Double(value),n>=0,n.isFinite{return n}
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(secondsFromGMT:0);f.dateFormat="EEE, dd MMM yyyy HH:mm:ss z"
        return f.date(from:value).map{max(0,$0.timeIntervalSince(now))}
    }
}
public struct FrameWatch:Sendable {
    var start:Double?,frame:Double?
    public init(){}
    public mutating func observe(now:Double,frameAt:Double?,expected:Bool,observing:Bool)->Bool{
        guard expected,observing else{start=nil;frame=nil;return false}
        if start==nil{start=now};if let frameAt,frameAt >= start!{frame=frameAt}
        return now-(frame ?? start!) >= 12
    }
}
