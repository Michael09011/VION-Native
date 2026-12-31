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
    public init(id: String = UUID().uuidString, name: String, url: String, logo: String = "", category: String = "", country: String = "", description: String = "", streamType: String = "", epgID: String = "", tvgID: String = "", isLive: Bool = true, featured: Bool = false, headers: [String:String] = [:], aliases: [String] = [], favorite: Bool = false, watched: Date? = nil, needsCredentials: Bool = false) {
        self.id=id; self.name=name; self.url=url; self.logo=logo; self.category=category; self.country=country; self.description=description; self.streamType=streamType; self.epgID=epgID; self.tvgID=tvgID; self.isLive=isLive; self.featured=featured; self.headers=headers; self.aliases=aliases; self.favorite=favorite; self.watched=watched; self.needsCredentials=needsCredentials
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
    public var skipped: Int { max(0, inspected - channels.count) }
    public init(id: String = UUID().uuidString, name: String, kind: String = "local", location: String = "", format: String, channels: [Channel], inspected: Int) {
        self.id=id; self.name=name;self.kind=kind; self.location=location;self.format=format;self.channels=channels;self.inspected=inspected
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
    // Preserve identities on unique provider IDs / TVG IDs when signed stream URLs rotate.
    public mutating func replacePlaylist(_ incoming: Playlist, id:String) throws {
        guard let i=playlists.firstIndex(where:{$0.id==id}) else {throw VIONError.invalid("Playlist not found")}
        let old=playlists[i]; var updated=incoming; updated.id=id
        let oldByTVG=Dictionary(grouping:old.channels.filter{ !$0.tvgID.isEmpty },by:\.tvgID)
        let newByTVG=Dictionary(grouping:updated.channels.filter{ !$0.tvgID.isEmpty },by:\.tvgID)
        var used=Set<String>()
        for j in updated.channels.indices {
            let row=updated.channels[j]
            let prior=old.channels.first{$0.id==row.id} ?? (oldByTVG[row.tvgID]?.count==1 && newByTVG[row.tvgID]?.count==1 ? oldByTVG[row.tvgID]?.first : nil)
            if let prior, !used.contains(prior.id) {updated.channels[j].id=prior.id;updated.channels[j].favorite=prior.favorite;updated.channels[j].watched=prior.watched;used.insert(prior.id)}
        }
        playlists[i]=updated
    }
}
public enum DecoderMode: String, Codable, Sendable, CaseIterable {
    case automatic, hardwareOnly, software
    public var mpvValue:String { self == .software ? "no" : "videotoolbox-copy" }
}
