// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if canImport(Security)
import Security
#endif
public struct PrivateEndpoint:Codable,Sendable {public let url:String;public let headers:[String:String]}
public protocol SecretStore:Sendable {func put(_ value:PrivateEndpoint,key:String)throws;func get(_ key:String)throws->PrivateEndpoint?}
public enum CredentialPolicy {
    public static func sensitive(_ url:String)->Bool{
        guard !url.isEmpty,let c=URLComponents(string:url),c.scheme != nil else{return false}
        if c.user != nil || c.password != nil || c.query != nil || c.fragment != nil{return true}
        let segments=c.path.lowercased().split(separator:"/").map(String.init)
        let terms:Set<String>=["token","auth","password","secret","signature","cookie","drm","license"]
        if let first=segments.first,["live","movie","series"].contains(first),segments.count>=4{return true}
        return segments.contains{ terms.contains($0) || $0.count>=24 || $0.contains("token=") || $0.contains("auth=") || $0.contains("password=")}
    }
}
public struct ProfileStore:Sendable {
    public let url:URL
    public let secrets:(any SecretStore)?
    public init(url:URL,secrets:(any SecretStore)?){self.url=url;self.secrets=secrets}
    public func save(_ original:Library)throws{
        var profile=original
        for i in profile.playlists.indices {
            if CredentialPolicy.sensitive(profile.playlists[i].location) {
                guard let secrets else{throw VIONError.denied}
                try secrets.put(.init(url:profile.playlists[i].location,headers:[:]),key:"source:"+profile.playlists[i].id)
                profile.playlists[i].location=""
            }
            for j in profile.playlists[i].channels.indices {
                var ch=profile.playlists[i].channels[j]
                if !ch.headers.isEmpty || CredentialPolicy.sensitive(ch.url) {
                    guard let secrets else{throw VIONError.denied}
                    try secrets.put(.init(url:ch.url,headers:ch.headers),key:"channel:"+ch.id)
                    ch.url="";ch.headers=[:];ch.providerHeaders=nil;ch.manualHeaders=nil;ch.manualHeadersPendingApproval=nil;ch.needsCredentials=true
                }
                if CredentialPolicy.sensitive(ch.logo){ch.logo=""}
                profile.playlists[i].channels[j]=ch
            }
        }
        let fm=FileManager.default
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let data=try JSONEncoder().encode(profile)
        try data.write(to:url,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
    public func load()throws->Library{
        guard FileManager.default.fileExists(atPath:url.path) else{return Library()}
        var p=try JSONDecoder().decode(Library.self,from:BoundedData.read(url,limit:128*1024*1024))
        if let secrets {
            for i in p.playlists.indices{
                if p.playlists[i].location.isEmpty,let a=try secrets.get("source:"+p.playlists[i].id){p.playlists[i].location=a.url}
                for j in p.playlists[i].channels.indices{if p.playlists[i].channels[j].needsCredentials,let a=try secrets.get("channel:"+p.playlists[i].channels[j].id){p.playlists[i].channels[j].url=a.url;p.playlists[i].channels[j].headers=a.headers}}
            }
        };return p
    }
}
/// Local-only profile, deliberately avoiding Keychain ACL prompts between ad-hoc builds.
/// The legacy profile and Keychain entries are never modified by this store.
public struct LocalProfileStore: Sendable {
    public let url: URL
    public let legacyURL: URL
    public init(url:URL,legacyURL:URL){self.url=url;self.legacyURL=legacyURL}
    public func load() throws -> Library {
        let fm=FileManager.default
        let source=fm.fileExists(atPath:url.path) ? url : legacyURL
        guard fm.fileExists(atPath:source.path) else{return Library()}
        return try JSONDecoder().decode(Library.self,from:BoundedData.read(source,limit:128*1024*1024))
    }
    public func save(_ library:Library) throws {
        let fm=FileManager.default,dir=url.deletingLastPathComponent()
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:dir.path)
        let bytes=try JSONEncoder().encode(library);guard bytes.count<=128*1024*1024 else{throw VIONError.tooLarge};try bytes.write(to:url,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
}
#if canImport(Security)
public struct KeychainSecrets:SecretStore {
    public init(){}
    private let service="com.vion.native.endpoint"
    private func query(_ key:String)->[String:Any]{[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:key,kSecAttrSynchronizable as String:false]}
    public func put(_ v:PrivateEndpoint,key:String)throws{
        let q=query(key),d=try JSONEncoder().encode(v)
        let status=SecItemUpdate(q as CFDictionary,[kSecValueData as String:d] as CFDictionary)
        if status==errSecItemNotFound {var item=q;item[kSecValueData as String]=d;item[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly;guard SecItemAdd(item as CFDictionary,nil)==errSecSuccess else{throw VIONError.denied}}
        else if status != errSecSuccess{throw VIONError.denied}
    }
    public func get(_ key:String)throws->PrivateEndpoint?{
        var q=query(key);q[kSecReturnData as String]=true;q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result:CFTypeRef?;let s=SecItemCopyMatching(q as CFDictionary,&result)
        if s==errSecItemNotFound{return nil};guard s==errSecSuccess,let data=result as? Data else{throw VIONError.denied}
        return try JSONDecoder().decode(PrivateEndpoint.self,from:data)
    }
}
#endif
