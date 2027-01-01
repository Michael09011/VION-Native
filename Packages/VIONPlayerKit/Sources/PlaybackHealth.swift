// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import VIONCore
public enum PlaybackState: String, Sendable, Codable {case idle, loading, playing, buffering, paused, failed}
public struct PlaybackDiagnostics: Sendable, Equatable {
    public var videoCodec:String?;public var audioCodec:String?;public var width:Int?;public var height:Int?;public var fps:Double?;public var bitrate:Double?;public var decoder:String?
    public init(videoCodec:String?=nil,audioCodec:String?=nil,width:Int?=nil,height:Int?=nil,fps:Double?=nil,bitrate:Double?=nil,decoder:String?=nil){self.videoCodec=videoCodec;self.audioCodec=audioCodec;self.width=width;self.height=height;self.fps=fps;self.bitrate=bitrate;self.decoder=decoder}
}
public enum PlaybackAspectRatio:String,CaseIterable,Codable,Sendable,Identifiable{
    case original,fill,stretch,ratio16x9,ratio4x3
    public var id:String {rawValue}
    /// Explicitly reset every relevant mpv option when changing modes.
    public var mpvOptions:[String:String]{
        switch self {
        case .original: ["keepaspect":"yes","video-aspect-override":"no","panscan":"0"]
        case .fill: ["keepaspect":"yes","video-aspect-override":"no","panscan":"1"]
        case .stretch: ["keepaspect":"no","video-aspect-override":"no","panscan":"0"]
        case .ratio16x9: ["keepaspect":"yes","video-aspect-override":"16:9","panscan":"0"]
        case .ratio4x3: ["keepaspect":"yes","video-aspect-override":"4:3","panscan":"0"]
        }
    }
}
public enum PlaybackDeinterlace:String,CaseIterable,Codable,Sendable,Identifiable{
    case off,on,automatic
    public var id:String{rawValue}
    public var mpvValue:String{switch self{case .off:"no";case .on:"yes";case .automatic:"auto"}}
}
public struct PlaybackTrack:Identifiable,Equatable,Sendable{
    public let id:Int64
    public let title:String?,language:String?,codec:String?
    public let selected:Bool
    public init(id:Int64,title:String?=nil,language:String?=nil,codec:String?=nil,selected:Bool=false){
        self.id=id;self.title=title;self.language=language;self.codec=codec;self.selected=selected
    }
    private func safe(_ value:String?)->String? {
        guard let value else{return nil}
        let clean=String(value.unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0)}).trimmingCharacters(in:.whitespacesAndNewlines)
        return clean.isEmpty ? nil:String(clean.prefix(140))
    }
    public var label:String{
        let details=[safe(title),safe(language),safe(codec)].compactMap{$0}
        return details.isEmpty ? "#\(id)" : "#\(id) · "+details.joined(separator:" · ")
    }
}
public enum FailureKind:Sendable,Equatable {case transport(status:Int?,retryAfter:Double?),decoder, permanent, stopped}
public struct RetryPolicy:Sendable {
    public static let maximum=3
    public static let stableRecoverySeconds:Double=30
    public static func delay(attempt:Int,failure:FailureKind,maximumAttempts:Int=maximum)->Double?{
        guard (0..<max(0,min(10,maximumAttempts))).contains(attempt) else{return nil}
        guard case .transport(let status,let retry)=failure else{return nil}
        if let status,![404,408,425,429,500,502,503,504].contains(status){return nil}
        // Do not hammer a rate-limited server when the Retry-After value is unavailable.
        if status==429 && retry==nil{return nil}
        if let retry,(!retry.isFinite || retry<0 || retry>120){return nil}
        return max(min(120,pow(2,Double(attempt))*(status==429 ? 10:1)),retry ?? 0)
    }
    public static func retryAfter(_ value:String,now:Date)->Double?{
        if let n=Double(value),n>=0,n.isFinite{return n}
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(secondsFromGMT:0);f.dateFormat="EEE, dd MMM yyyy HH:mm:ss z"
        return f.date(from:value).map{max(0,$0.timeIntervalSince(now))}
    }
    /// Only remote live media is automatically restarted on EOF or stall.
    public static func isRemote(_ url:String)->Bool{
        guard let scheme=URLComponents(string:url)?.scheme?.lowercased() else{return false}
        return ["http","https","rtmp","rtmps","rtsp","rtsps","udp","rtp","srt"].contains(scheme)
    }
    public static func endFailure(error:Int,status:Int?,eof:Bool,remote:Bool,isLive:Bool,hasPlayed:Bool)->FailureKind{
        guard remote else{return .permanent}
        if let status{return .transport(status:status,retryAfter:nil)}
        if eof{return isLive ? .transport(status:nil,retryAfter:nil):.stopped}
        // mpv's ERROR_LOADING_FAILED can include a network interruption. Decoder, unsupported
        // format, and generic errors before playback may be permanent and are not retried.
        if error == -13 || (error == -20 && hasPlayed) {return .transport(status:nil,retryAfter:nil)}
        if error == -14 || error == -15 || error == -17 || error == -18 {return .decoder}
        return .permanent
    }
}
public struct FrameWatch:Sendable {
    var start:Double?,frame:Double?,lastObservation:Double?
    public init(){}
    public mutating func reset(){start=nil;frame=nil;lastObservation=nil}
    public mutating func observe(now:Double,frameAt:Double?,expected:Bool,observing:Bool,stallTimeout:Double=12)->Bool{
        guard expected,observing else{reset();return false}
        if let prior=lastObservation,now<prior || now-prior>5{start=nil;frame=nil}
        lastObservation=now
        if start==nil{start=now};if let frameAt,frameAt >= start!,frameAt <= now{frame=frameAt}
        return now-(frame ?? start!) >= max(5,min(60,stallTimeout))
    }
}
public enum PlaybackStall:Sendable,Equatable {case opening,buffering,noProgress}
/// Monotonic poll-time watchdog, independent of the renderer and wall-clock time.
/// Sleep/event-loop gaps reset its observation baseline; unknown audio-only playback positions do not trigger a false stall.
public struct PlaybackProgressWatch:Sendable {
    private var baseline:Double?,last:Double?,position:Double?,phase:PlaybackState?
    public init(){}
    public mutating func reset(){baseline=nil;last=nil;position=nil;phase=nil}
    public mutating func observe(now:Double,state:PlaybackState,timePos:Double?,seeking:Bool,userPaused:Bool,stallTimeout:Double=12)->PlaybackStall?{
        guard now.isFinite,!seeking,!userPaused,[.loading,.buffering,.playing].contains(state) else{reset();return nil}
        let current=timePos.flatMap{$0.isFinite ? $0:nil}
        if let previous=last,now<previous || now-previous>5{reset()}
        last=now
        if phase != state{phase=state;baseline=now;position=current;return nil}
        if baseline==nil{baseline=now;position=current;return nil}
        if let current,let old=position,abs(current-old)>=0.125 {position=current;baseline=now;return nil}
        if position==nil,let current {position=current;baseline=now;return nil}
        let age=now-(baseline ?? now)
        let limit=max(5,min(60,stallTimeout))
        if state == .loading && age>=max(25,limit) {return .opening}
        if state == .buffering && age>=max(20,limit) {return .buffering}
        if state == .playing && current != nil && age>=limit {return .noProgress}
        return nil
    }
}
