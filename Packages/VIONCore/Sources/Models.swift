// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum VIONError: Error, LocalizedError, Equatable {
    case invalid(String), tooLarge, empty, denied, unavailable
    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): return reason
        case .tooLarge: return "Input exceeds the supported size."
        case .empty: return "No valid records found."
        case .denied: return "Unsafe input rejected."
        case .unavailable: return "Required component is unavailable."
        }
    }
}
public struct ChannelPlaybackSelection:Codable,Hashable,Sendable{
    public var aspect:String?
    public var zoom:Double?
    public var audio:String?
    public var subtitle:String?
    public init(aspect:String?=nil,zoom:Double?=nil,audio:String?=nil,subtitle:String?=nil){self.aspect=aspect;self.zoom=zoom;self.audio=audio;self.subtitle=subtitle}
}
public struct Channel: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var url: String
    public var logo: String
    public var category: String
    public var country: String
    public var description: String
    public var streamType: String
    public var epgID: String
    public var tvgID: String
    public var isLive: Bool
    public var featured: Bool
    public var headers: [String:String]
    public var aliases: [String]
    public var favorite: Bool
    public var watched: Date?
    public var needsCredentials: Bool
    public var providerID: String?
    public var providerHeaders: [String:String]?
    public var manualHeaders: [String:String]?
    public var manualHeadersPendingApproval:Bool?
    public var providerName:String?
    public var customName:String?
    public var playbackSelection:ChannelPlaybackSelection?
    public init(id: String = UUID().uuidString, name: String, url: String, logo: String = "", category: String = "", country: String = "", description: String = "", streamType: String = "", epgID: String = "", tvgID: String = "", isLive: Bool = true, featured: Bool = false, headers: [String:String] = [:], aliases: [String] = [], favorite: Bool = false, watched: Date? = nil, needsCredentials: Bool = false, providerID:String?=nil, providerHeaders:[String:String]?=nil, manualHeaders:[String:String]?=nil,manualHeadersPendingApproval:Bool?=nil,providerName:String?=nil,customName:String?=nil,playbackSelection:ChannelPlaybackSelection?=nil) {
        self.id=id; self.name=name; self.url=url; self.logo=logo; self.category=category; self.country=country; self.description=description; self.streamType=streamType; self.epgID=epgID; self.tvgID=tvgID; self.isLive=isLive; self.featured=featured; self.headers=headers; self.aliases=aliases; self.favorite=favorite; self.watched=watched; self.needsCredentials=needsCredentials;self.providerID=providerID;self.providerHeaders=providerHeaders;self.manualHeaders=manualHeaders;self.manualHeadersPendingApproval=manualHeadersPendingApproval;self.providerName=providerName;self.customName=customName;self.playbackSelection=playbackSelection
    }
}
public struct Playlist: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var kind: String
    public var location: String
    public var format: String
    public var channels: [Channel]
    public var inspected: Int
    public var duplicateCount:Int?
    public var retiredChannels:[Channel]?
    public var skipped: Int { max(0, inspected - channels.count) }
    public init(id: String = UUID().uuidString, name: String, kind: String = "local", location: String = "", format: String, channels: [Channel], inspected: Int, duplicateCount:Int?=nil,retiredChannels:[Channel]?=nil) {
        self.id=id; self.name=name;self.kind=kind; self.location=location;self.format=format;self.channels=channels;self.inspected=inspected;self.duplicateCount=duplicateCount;self.retiredChannels=retiredChannels
    }
}
public struct Library: Codable, Sendable, Equatable {
    public var playlists: [Playlist] = []
    public var language: String = "ko"
    public var volume: Double = 75
    public var reconnect: Bool = true
    public var decoder: DecoderMode = .automatic
    public init() {}
    public var channels: [Channel] { playlists.flatMap(\.channels) }
    public var favorites: [Channel] { channels.filter(\.favorite) }
    public var recent: [Channel] { channels.filter { $0.watched != nil }.sorted { ($0.watched ?? .distantPast) > ($1.watched ?? .distantPast) } }
    public mutating func changeChannel(_ id: String, _ change: (inout Channel)->Void) {
        for i in playlists.indices { if let j=playlists[i].channels.firstIndex(where: {$0.id == id}) { change(&playlists[i].channels[j]);return } }
    }
    public func filtered(search: String="", country:String?=nil, category:String?=nil, playlistID:String?=nil, favoritesOnly:Bool=false, recentOnly:Bool=false) -> [Channel] {
        let q=search.trimmingCharacters(in:.whitespacesAndNewlines)
        let records = playlistID.map { id in playlists.filter { $0.id == id }.flatMap(\.channels) } ?? channels
        let result=records.filter { ch in
            (!favoritesOnly || ch.favorite) && (!recentOnly || ch.watched != nil) &&
            (country == nil || ch.country == country!) && (category == nil || ch.category == category!) &&
            (q.isEmpty || ([ch.name,ch.category,ch.country,ch.description,ch.tvgID]+ch.aliases).contains { $0.localizedStandardContains(q) })
        }
        return recentOnly ? result.sorted { ($0.watched ?? .distantPast) > ($1.watched ?? .distantPast) } : result
    }
    /// Rehydrate only channels whose old URLs were redacted into Keychain.
    /// Unique provider identity or unique channel name required; preserve IDs and metadata.
    @discardableResult public mutating func restoreMissingEndpoints(from incoming: Playlist, id: String) -> Int {
        guard let i=playlists.firstIndex(where:{$0.id==id}) else{return 0}
        let current=playlists[i].channels
        let oldByID=Dictionary(grouping:current.filter{ !$0.tvgID.isEmpty },by:\.tvgID)
        let newByID=Dictionary(grouping:incoming.channels.filter{ !$0.tvgID.isEmpty && !$0.url.isEmpty },by:\.tvgID)
        let oldByName=Dictionary(grouping:current,by:{ $0.name.trimmingCharacters(in:.whitespaces).lowercased() })
        let newByName=Dictionary(grouping:incoming.channels.filter{ !$0.url.isEmpty },by:{ $0.name.trimmingCharacters(in:.whitespaces).lowercased() })
        var restored=0
        for j in current.indices where current[j].url.isEmpty && current[j].needsCredentials {
            let c=current[j],name=c.name.trimmingCharacters(in:.whitespaces).lowercased()
            let match:Channel?
            if !c.tvgID.isEmpty, oldByID[c.tvgID]?.count==1,newByID[c.tvgID]?.count==1 {match=newByID[c.tvgID]?.first}
            else if !name.isEmpty,oldByName[name]?.count==1,newByName[name]?.count==1 {match=newByName[name]?.first}
            else {match=nil}
            guard let match else{continue}
            playlists[i].channels[j].url=match.url;playlists[i].channels[j].headers=match.headers;playlists[i].channels[j].needsCredentials=false;restored+=1
        }
        return restored
    }
    /// Refresh one registered source, preserving its own name/location and unique logical channel identities.
    /// No fallback matches conflicting explicit IDs or duplicate keys, and no empty replacement is allowed.
    @discardableResult public mutating func replacePlaylist(_ incoming:Playlist,id:String)throws->PlaylistRefreshResult{
        guard let i=playlists.firstIndex(where:{$0.id==id}) else{throw VIONError.invalid("Playlist not found")}
        let old=playlists[i]
        guard !incoming.channels.isEmpty,incoming.channels.contains(where:{!$0.url.isEmpty}) else{throw VIONError.empty}
        var updated=incoming;updated.id=id;updated.name=old.name;updated.kind=old.kind;updated.location=old.location
        let historical=old.channels+(old.retiredChannels ?? []);var used=Set<Int>(),matched=Set<Int>(),changed=0,restored=0
        func normalized(_ s:String)->String{s.trimmingCharacters(in:.whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased()}
        func compatible(_ a:Channel,_ b:Channel,priority:Int)->Bool{
            let p=normalized(a.providerID ?? ""),q=normalized(b.providerID ?? "")
            let t=normalized(a.tvgID),u=normalized(b.tvgID)
            if priority==0{return true}
            if priority==1{return p==q}
            if priority==2{return p.isEmpty || q.isEmpty || p==q}
            return (p.isEmpty || q.isEmpty || p==q) && (t.isEmpty || u.isEmpty || t==u)
        }
        func endpointAuthority(_ raw:String)->String?{
            guard let c=URLComponents(string:raw),let scheme=c.scheme?.lowercased(),let host=c.host?.lowercased() else{return nil}
            return scheme+"://"+host+":"+String(c.port ?? (scheme=="https" ? 443:scheme=="http" ? 80:-1))
        }
        let keyers:[(Channel)->String]=[{ $0.id },{normalized($0.providerID ?? "")},{normalized($0.tvgID)},{ $0.url },{normalized($0.providerName ?? $0.name)}]
        for (priority,key) in keyers.enumerated() {
            let oldGroups=Dictionary(grouping:historical.indices.filter{!key(historical[$0]).isEmpty},by:{key(historical[$0])})
            let newGroups=Dictionary(grouping:updated.channels.indices.filter{!key(updated.channels[$0]).isEmpty},by:{key(updated.channels[$0])})
            for (k,indices) in newGroups where indices.count==1 && oldGroups[k]?.count==1 {
                guard let o=oldGroups[k]?.first,let n=indices.first,!used.contains(o),!matched.contains(n),compatible(historical[o],updated.channels[n],priority:priority) else{continue}
                let prior=historical[o];if o>=old.channels.count{restored+=1}
                var row=updated.channels[n];let providerName=row.providerName ?? row.name;row.id=prior.id;row.favorite=prior.favorite;row.watched=prior.watched;row.providerName=providerName;row.customName=prior.customName;row.playbackSelection=prior.playbackSelection;if let custom=prior.customName{row.name=custom}
                if row.providerID==nil{row.providerID=prior.providerID};if row.epgID.isEmpty{row.epgID=prior.epgID};if row.tvgID.isEmpty{row.tvgID=prior.tvgID}
                let fresh=row.providerHeaders ?? row.headers
                row.providerHeaders=fresh
                if let edited=prior.manualHeaders {
                    row.manualHeaders=edited
                    let pending=prior.manualHeadersPendingApproval==true || endpointAuthority(prior.url) != endpointAuthority(row.url)
                    row.manualHeadersPendingApproval=pending ? true:nil;row.headers=pending ? fresh:edited
                }else if prior.providerHeaders==nil,!prior.headers.isEmpty,prior.headers != fresh {
                    // Legacy profiles did not distinguish manual from provider headers. Keep old values until explicit reset.
                    row.manualHeaders=prior.headers
                    let pending=endpointAuthority(prior.url) != endpointAuthority(row.url)
                    row.manualHeadersPendingApproval=pending ? true:nil;row.headers=pending ? fresh:prior.headers
                }else{row.manualHeaders=nil;row.manualHeadersPendingApproval=nil;row.headers=fresh}
                if prior.url != row.url || prior.name != row.name || prior.logo != row.logo || prior.category != row.category || prior.headers != row.headers || prior.country != row.country || prior.description != row.description || prior.epgID != row.epgID{changed+=1};updated.channels[n]=row;used.insert(o);matched.insert(n)
            }
        }
        // Avoid duplicate IDs even if an incoming provider generated a coinciding row ID.
        var assigned=Set<String>(matched.map{updated.channels[$0].id})
        for n in updated.channels.indices where !matched.contains(n){
            if assigned.contains(updated.channels[n].id){updated.channels[n].id=UUID().uuidString}
            assigned.insert(updated.channels[n].id)
        }
        updated.retiredChannels=historical.indices.filter{!used.contains($0)}.map{historical[$0]}
        if updated.retiredChannels?.isEmpty==true{updated.retiredChannels=nil}
        playlists[i]=updated
        return .init(added:updated.channels.count-matched.count,removed:old.channels.indices.filter{!used.contains($0)}.count,retained:matched.count,skipped:updated.skipped,changed:changed,duplicates:updated.duplicateCount ?? 0,restored:restored)
    }
}
public struct PlaylistRefreshResult:Equatable,Sendable{
    public let added:Int,removed:Int,retained:Int,skipped:Int,changed:Int,duplicates:Int,restored:Int
}
public enum DecoderMode: String, Codable, Sendable, CaseIterable {
    case automatic, hardwareOnly, software
    public var mpvValue:String { self == .software ? "no" : "videotoolbox-copy" }
}
