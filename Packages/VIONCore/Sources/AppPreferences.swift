// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Stored independently from the 1.0.0 Library JSON so older data remains readable.
public enum AppLanguageMode: String, Codable, CaseIterable, Sendable { case manual, system }
public enum AppAppearance: String, Codable, CaseIterable, Sendable { case system, dark, light }

public struct PlaylistRefreshStatus: Codable, Equatable, Sendable {
    public var lastAttempt: Date?
    public var lastSuccess: Date?
    public var lastFailure: Date?
    public var consecutiveFailures: Int
    public var added: Int
    public var removed: Int
    public var retained: Int
    public var skipped: Int
    public var changed: Int?
    public var duplicates: Int?
    public init(lastAttempt:Date?=nil,lastSuccess:Date?=nil,lastFailure:Date?=nil,consecutiveFailures:Int=0,added:Int=0,removed:Int=0,retained:Int=0,skipped:Int=0,changed:Int?=nil,duplicates:Int?=nil) {
        self.lastAttempt=lastAttempt;self.lastSuccess=lastSuccess;self.lastFailure=lastFailure;self.consecutiveFailures=consecutiveFailures
        self.added=added;self.removed=removed;self.retained=retained;self.skipped=skipped;self.changed=changed;self.duplicates=duplicates
    }
    public var lastSucceeded: Bool? {
        guard let attempt=lastAttempt else{return nil}
        if let lastSuccess,lastSuccess>=attempt{return true}
        if let lastFailure,lastFailure>=attempt{return false}
        return nil
    }
    func validate() throws {
        guard (0...64).contains(consecutiveFailures), [added,removed,retained,skipped,changed ?? 0,duplicates ?? 0].allSatisfy({(0...500_000).contains($0)}),
              [lastAttempt,lastSuccess,lastFailure].compactMap({$0}).allSatisfy({$0.timeIntervalSinceReferenceDate.isFinite})
        else{throw VIONError.invalid("Invalid refresh metadata")}
    }
}

public struct PlaylistRefreshPreferences: Codable, Equatable, Sendable {
    public var autoEnabled: Bool
    public var intervalHours: Int
    public var refreshOnLaunch: Bool
    public var statusByPlaylistID: [String:PlaylistRefreshStatus]
    public init(autoEnabled:Bool=false,intervalHours:Int=12,refreshOnLaunch:Bool=false,statusByPlaylistID:[String:PlaylistRefreshStatus]=[:]) {
        self.autoEnabled=autoEnabled;self.intervalHours=max(1,min(168,intervalHours));self.refreshOnLaunch=refreshOnLaunch;self.statusByPlaylistID=statusByPlaylistID
    }
    private enum CodingKeys:String,CodingKey{case autoEnabled,intervalHours,refreshOnLaunch,statusByPlaylistID}
    public init(from decoder:any Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self)
        autoEnabled=try c.decodeIfPresent(Bool.self,forKey:.autoEnabled) ?? false
        intervalHours=try c.decodeIfPresent(Int.self,forKey:.intervalHours) ?? 12
        refreshOnLaunch=try c.decodeIfPresent(Bool.self,forKey:.refreshOnLaunch) ?? false
        statusByPlaylistID=try c.decodeIfPresent([String:PlaylistRefreshStatus].self,forKey:.statusByPlaylistID) ?? [:]
        try validate()
    }
    public var interval:TimeInterval{TimeInterval(max(1,min(168,intervalHours))) * 3600}
    public func validate()throws{
        guard (1...168).contains(intervalHours),statusByPlaylistID.count<=10_000,
              statusByPlaylistID.keys.allSatisfy({!$0.isEmpty && $0.utf8.count<=1024})
        else {throw VIONError.invalid("Invalid playlist refresh preferences")}
        for value in statusByPlaylistID.values{try value.validate()}
    }
    /// Capped exponential backoff: 1 min, 2 min, ... up to one normal interval / 4 hours.
    /// After six uninterrupted failures, wait a full normal interval instead of retrying continuously.
    public func retryDelay(failures:Int)->TimeInterval{
        guard failures>0 else{return interval}
        if failures>=6{return interval}
        return min(interval,14_400,60 * pow(2,Double(failures-1)))
    }
    public func nextRefresh(id:String,at now:Date=Date())->Date{
        guard let s=statusByPlaylistID[id],let attempt=s.lastAttempt else{return now}
        if s.consecutiveFailures>0,let lastFailure=s.lastFailure {
            return max(attempt,lastFailure).addingTimeInterval(retryDelay(failures:s.consecutiveFailures))
        }
        if let success=s.lastSuccess,success>=attempt{return success.addingTimeInterval(interval)}
        // A stale in-flight attempt (e.g. interrupted process) cannot cause a tight restart loop.
        return attempt.addingTimeInterval(60)
    }
    /// Call on launch exactly once; a launch refresh may bypass the normal interval only when
    /// the last refresh succeeded. Recent or failed attempts still obey minimum cooldown/backoff.
    public func dueIDs(_ ids:[String],at now:Date=Date(),onLaunch:Bool=false)->[String]{
        guard (onLaunch && refreshOnLaunch) || autoEnabled else{return []}
        var seen=Set<String>()
        return ids.filter { id in
            guard !id.isEmpty,seen.insert(id).inserted else{return false}
            let s=statusByPlaylistID[id]
            if onLaunch,refreshOnLaunch,let s,s.consecutiveFailures==0,s.lastSucceeded==true,let attempt=s.lastAttempt {
                return now.timeIntervalSince(attempt)>=60
            }
            return now>=nextRefresh(id:id,at:now)
        }
    }
    public mutating func recordAttempt(id:String,at now:Date=Date()){
        var s=statusByPlaylistID[id] ?? .init();s.lastAttempt=now;statusByPlaylistID[id]=s
    }
    public mutating func recordSuccess(id:String,at now:Date=Date(),added:Int,removed:Int,retained:Int,skipped:Int,changed:Int?=nil,duplicates:Int?=nil){
        var s=statusByPlaylistID[id] ?? .init()
        if s.lastAttempt==nil{s.lastAttempt=now}
        s.lastSuccess=now;s.consecutiveFailures=0;s.added=max(0,added);s.removed=max(0,removed);s.retained=max(0,retained);s.skipped=max(0,skipped);s.changed=changed.map{max(0,$0)};s.duplicates=duplicates.map{max(0,$0)};statusByPlaylistID[id]=s
    }
    public mutating func recordFailure(id:String,at now:Date=Date()){
        var s=statusByPlaylistID[id] ?? .init()
        if s.lastAttempt==nil{s.lastAttempt=now}
        s.lastFailure=now;s.consecutiveFailures=min(64,s.consecutiveFailures+1);statusByPlaylistID[id]=s
    }
    public mutating func prune(validIDs:Set<String>){statusByPlaylistID=statusByPlaylistID.filter{validIDs.contains($0.key)}}
}

/// Non-persisted serial gate; a force-quit never leaves a durable in-flight lock.
public actor PlaylistRefreshGate {
    private var owner:UUID?
    public init(){}
    public func claim()->UUID?{
        guard owner==nil else{return nil}
        let id=UUID();owner=id;return id
    }
    public func release(_ token:UUID){if owner==token{owner=nil}}
    public var isBusy:Bool{owner != nil}
}

public struct PlayerPreferences: Codable, Equatable, Sendable {
    public var aspectRatio:String
    public var zoom:Double
    public var audioDelay:Double
    public var subtitleDelay:Double
    public var deinterlace:String
    public var muted:Bool
    public var maxReconnectAttempts:Int
    public var networkTimeout:Double
    public var stallTimeout:Double
    public var decoderFallback:Bool
    public init(aspectRatio:String="original",zoom:Double=1,audioDelay:Double=0,subtitleDelay:Double=0,deinterlace:String="automatic",muted:Bool=false,maxReconnectAttempts:Int=5,networkTimeout:Double=15,stallTimeout:Double=12,decoderFallback:Bool=true){
        self.aspectRatio=aspectRatio;self.zoom=zoom;self.audioDelay=audioDelay;self.subtitleDelay=subtitleDelay;self.deinterlace=deinterlace;self.muted=muted;self.maxReconnectAttempts=maxReconnectAttempts;self.networkTimeout=networkTimeout;self.stallTimeout=stallTimeout;self.decoderFallback=decoderFallback
    }
    public func validate()throws{
        guard aspectRatio.utf8.count<=64,!aspectRatio.isEmpty,aspectRatio.utf8.allSatisfy({$0>=32 && $0<127}),
              zoom.isFinite,(0.5...3).contains(zoom),["automatic","on","off"].contains(deinterlace),audioDelay.isFinite,(-60...60).contains(audioDelay),
              subtitleDelay.isFinite,(-60...60).contains(subtitleDelay),(0...30).contains(maxReconnectAttempts),
              networkTimeout.isFinite,(1...120).contains(networkTimeout),stallTimeout.isFinite,(2...120).contains(stallTimeout)
        else{throw VIONError.invalid("Invalid playback preferences")}
    }
}
public struct AppPreferences: Codable, Equatable, Sendable {
    public var languageMode: AppLanguageMode
    public var appearance: AppAppearance
    public var playlistRefresh: PlaylistRefreshPreferences
    public var player: PlayerPreferences
    public var captionDisplayData: Data?
    public var sourceLanguage:String?
    public var targetLanguage:String?
    public var groupedTranslation:Bool?
    public var refine:Bool?
    public init(languageMode:AppLanguageMode = .manual,appearance:AppAppearance = .dark,playlistRefresh:PlaylistRefreshPreferences = .init(),player:PlayerPreferences = .init(),captionDisplayData:Data?=nil,sourceLanguage:String?=nil,targetLanguage:String?=nil,groupedTranslation:Bool?=nil,refine:Bool?=nil){
        self.languageMode=languageMode;self.appearance=appearance;self.playlistRefresh=playlistRefresh;self.player=player;self.captionDisplayData=captionDisplayData;self.sourceLanguage=sourceLanguage;self.targetLanguage=targetLanguage;self.groupedTranslation=groupedTranslation;self.refine=refine
    }
    private enum CodingKeys:String,CodingKey{case languageMode,appearance,playlistRefresh,player,captionDisplayData,sourceLanguage,targetLanguage,groupedTranslation,refine}
    public init(from decoder:any Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self)
        languageMode=try c.decodeIfPresent(AppLanguageMode.self,forKey:.languageMode) ?? .manual
        appearance=try c.decodeIfPresent(AppAppearance.self,forKey:.appearance) ?? .dark
        playlistRefresh=try c.decodeIfPresent(PlaylistRefreshPreferences.self,forKey:.playlistRefresh) ?? .init()
        player=try c.decodeIfPresent(PlayerPreferences.self,forKey:.player) ?? .init()
        captionDisplayData=try c.decodeIfPresent(Data.self,forKey:.captionDisplayData)
        sourceLanguage=try c.decodeIfPresent(String.self,forKey:.sourceLanguage)
        targetLanguage=try c.decodeIfPresent(String.self,forKey:.targetLanguage)
        groupedTranslation=try c.decodeIfPresent(Bool.self,forKey:.groupedTranslation)
        refine=try c.decodeIfPresent(Bool.self,forKey:.refine)
        try validate()
    }
    public func validate()throws{
        try playlistRefresh.validate();try player.validate()
        for locale in [sourceLanguage,targetLanguage].compactMap({$0}){guard !locale.isEmpty,locale.utf8.count<=64,locale.utf8.allSatisfy({$0>=65 && $0<=90 || $0>=97 && $0<=122 || $0>=48 && $0<=57 || $0==45 || $0==95}) else{throw VIONError.invalid("Invalid caption locale")}}
        if let captionDisplayData{guard captionDisplayData.count<=64*1024,(try? JSONSerialization.jsonObject(with:captionDisplayData)) is [String:Any] else{throw VIONError.invalid("Invalid caption preferences")}}
    }
    /// Keeps an explicit 1.0.0 selection; system mode uses first supported preferred language.
    public func language(manual:String,preferred:[String]=Locale.preferredLanguages)->String{
        let valid=Set(["ko","en","ja"]),fallback=valid.contains(manual) ? manual:"en"
        guard languageMode == .system else{return fallback}
        for raw in preferred{
            let code=raw.lowercased().replacingOccurrences(of:"_",with:"-").split(separator:"-").first.map(String.init) ?? ""
            if valid.contains(code){return code}
        }
        return fallback
    }
}

public struct AppPreferencesStore: Sendable {
    public let url:URL
    public init(url:URL){self.url=url}
    public func load()throws->AppPreferences{
        guard try LocalFileSafety.type(at:url) != nil else{return .init()}
        guard try LocalFileSafety.type(at:url) == .typeRegular else{throw VIONError.denied}
        let prefs=try JSONDecoder().decode(AppPreferences.self,from:BoundedData.read(url,limit:4*1024*1024))
        try prefs.validate();return prefs
    }
    public func save(_ prefs:AppPreferences)throws{
        try prefs.validate()
        try LocalFileSafety.ownerDirectory(url.deletingLastPathComponent())
        try LocalFileSafety.ownerWrite(JSONEncoder().encode(prefs),to:url)
    }
}

/// Only used for files within app-owned storage; callers must supply their own app root.
enum LocalFileSafety {
    static func type(at url:URL)throws->FileAttributeType?{
        guard url.isFileURL else{throw VIONError.denied}
        do {return try FileManager.default.attributesOfItem(atPath:url.path)[.type] as? FileAttributeType}
        catch let e as NSError where e.domain==NSCocoaErrorDomain && (e.code==NSFileNoSuchFileError || e.code==NSFileReadNoSuchFileError){return nil}
    }
    static func ownerDirectory(_ url:URL)throws{
        let f=FileManager.default
        if let kind=try type(at:url){guard kind == .typeDirectory else{throw VIONError.denied}}
        else {try f.createDirectory(at:url,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
        guard try type(at:url) == .typeDirectory else{throw VIONError.denied}
        try f.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
    }
    static func ownerWrite(_ data:Data,to url:URL)throws{
        if let kind=try type(at:url){guard kind == .typeRegular else{throw VIONError.denied}}
        try data.write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
}
