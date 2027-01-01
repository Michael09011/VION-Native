// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Versioned portable settings. Endpoints and HTTP headers may be included as plaintext;
/// the UI must make this clear before export. EPG types stay in the EPG package, avoiding
/// a reverse dependency. The caller validates each EPG payload against its typed model.
public struct SettingsArchive: Codable, Equatable, Sendable {
    public static let maxBytes=160*1024*1024
    public let version:Int
    public let createdAt:Date
    public var library:Library
    public var preferences:AppPreferences
    public var epgFiles:[String:Data]
    public init(library:Library,preferences:AppPreferences = .init(),epgFiles:[String:Data]=[:],createdAt:Date=Date()){
        version=1;self.createdAt=createdAt;self.library=library;self.preferences=preferences;self.epgFiles=epgFiles
    }
    private enum CodingKeys:String,CodingKey{case version,createdAt,library,preferences,epgFiles}
    public init(from decoder:any Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self)
        version=try c.decode(Int.self,forKey:.version)
        createdAt=try c.decodeIfPresent(Date.self,forKey:.createdAt) ?? Date(timeIntervalSince1970:0)
        library=try c.decode(Library.self,forKey:.library)
        preferences=try c.decodeIfPresent(AppPreferences.self,forKey:.preferences) ?? .init()
        epgFiles=try c.decodeIfPresent([String:Data].self,forKey:.epgFiles) ?? [:]
    }
    public static func validateLibrary(_ library:Library)throws{
        guard library.playlists.count<=10_000,library.channels.count<=500_000,
              library.volume.isFinite,(0...100).contains(library.volume),["en","ko","ja"].contains(library.language)
        else{throw VIONError.invalid("Invalid library settings")}
        var sources=Set<String>(),channels=Set<String>()
        for p in library.playlists {
            guard !p.id.isEmpty,p.id.utf8.count<=1024,sources.insert(p.id).inserted,p.name.utf8.count<=64*1024,
                  p.location.utf8.count<=64*1024,p.inspected>=0,p.inspected<=1_000_000
            else{throw VIONError.invalid("Invalid or duplicate playlist record")}
            if p.kind=="remote" && !p.location.isEmpty && PlaylistParser.address(p.location,webOnly:true).isEmpty{throw VIONError.invalid("Unsafe source address")}
            if p.kind=="direct" && !p.location.isEmpty && PlaylistParser.address(p.location).isEmpty{throw VIONError.invalid("Unsafe direct address")}
            for c in p.channels+(p.retiredChannels ?? []){
                guard !c.id.isEmpty,c.id.utf8.count<=1024,channels.insert(c.id).inserted,
                      c.name.utf8.count<=64*1024,c.url.utf8.count<=64*1024,c.aliases.count<=2048,
                      c.aliases.allSatisfy({$0.utf8.count<=64*1024}),c.watched?.timeIntervalSinceReferenceDate.isFinite != false,
                      c.url.isEmpty || !PlaylistParser.address(c.url).isEmpty,
                      c.logo.isEmpty || !PlaylistParser.address(c.logo,webOnly:true).isEmpty,
                      PlaylistParser.safeHeaders(c.headers)==c.headers,
                      c.providerHeaders.map{PlaylistParser.safeHeaders($0)==$0} ?? true,
                      c.manualHeaders.map{PlaylistParser.safeHeaders($0)==$0} ?? true
                else{throw VIONError.invalid("Invalid or duplicate channel record")}
            }
        }
    }
    public static func validateJSON(_ name:String,_ data:Data)throws {
        let value=try JSONSerialization.jsonObject(with:data)
        guard value is [String:Any] || value is [Any] else{throw VIONError.invalid("Invalid EPG archive payload")}
    }
    public func validate(allowedEPGFiles:Set<String>=[],validateEPG:(String,Data)throws->Void=SettingsArchive.validateJSON)throws{
        guard version==1,createdAt.timeIntervalSinceReferenceDate.isFinite, epgFiles.count<=1024 else{throw VIONError.invalid("Unsupported settings archive")}
        try Self.validateLibrary(library);try preferences.validate()
        var total=0
        for (name,data) in epgFiles {
            guard allowedEPGFiles.contains(name),LocalSettingsTransaction.isSafeRelative(name),
                  data.count<=128*1024*1024 else{throw VIONError.denied}
            total+=data.count
            guard total<=128*1024*1024 else{throw VIONError.tooLarge}
            try validateEPG(name,data)
        }
    }
    public func encoded(allowedEPGFiles:Set<String>=[],validateEPG:(String,Data)throws->Void=SettingsArchive.validateJSON)throws->Data{
        try validate(allowedEPGFiles:allowedEPGFiles,validateEPG:validateEPG)
        let data=try JSONEncoder().encode(self)
        guard data.count<=Self.maxBytes else{throw VIONError.tooLarge}
        return data
    }
    public static func decode(_ data:Data,allowedEPGFiles:Set<String>=[],validateEPG:(String,Data)throws->Void=SettingsArchive.validateJSON)throws->SettingsArchive{
        guard data.count<=maxBytes else{throw VIONError.tooLarge}
        let decoder=JSONDecoder(),archive:SettingsArchive
        // Accept exported 1.0.0 library JSON only if explicitly identified as a Library.
        // A malformed versioned archive must never be silently accepted via a fallback.
        struct Shape:Decodable{
            let hasVersion:Bool;let hasPlaylists:Bool
            private enum Keys:String,CodingKey{case version,playlists}
            init(from decoder:any Decoder)throws{
                let c=try decoder.container(keyedBy:Keys.self);hasVersion=c.contains(.version);hasPlaylists=c.contains(.playlists)
            }
        }
        let shape=try decoder.decode(Shape.self,from:data)
        if shape.hasVersion{archive=try decoder.decode(Self.self,from:data)}
        else if shape.hasPlaylists{archive = .init(library:try decoder.decode(Library.self,from:data))}
        else{throw VIONError.invalid("Not a VION settings archive")}
        try archive.validate(allowedEPGFiles:allowedEPGFiles,validateEPG:validateEPG)
        return archive
    }
    public func write(to url:URL,replaceExisting:Bool=false,allowedEPGFiles:Set<String>=[],validateEPG:(String,Data)throws->Void=SettingsArchive.validateJSON)throws{
        if !replaceExisting,try LocalFileSafety.type(at:url) != nil{throw VIONError.denied}
        try LocalFileSafety.ownerWrite(encoded(allowedEPGFiles:allowedEPGFiles,validateEPG:validateEPG),to:url)
    }
    public static func read(from url:URL,allowedEPGFiles:Set<String>=[],validateEPG:(String,Data)throws->Void=SettingsArchive.validateJSON)throws->SettingsArchive{
        guard try LocalFileSafety.type(at:url) == .typeRegular else{throw VIONError.denied}
        return try decode(BoundedData.read(url,limit:maxBytes),allowedEPGFiles:allowedEPGFiles,validateEPG:validateEPG)
    }
}

public struct LocalSettingsBackup: Equatable, Sendable {
    public let directory:URL
    public let files:[String]
}
public struct LocalSettingsTransaction:Sendable {
    public let root:URL
    public let allowedFiles:Set<String>
    private static let backupFolder="settings-backups"
    public static let maxFileBytes=128*1024*1024
    public init(root:URL,allowedFiles:Set<String>){self.root=root;self.allowedFiles=allowedFiles}
    public static func isSafeRelative(_ path:String)->Bool{
        let parts=path.split(separator:"/",omittingEmptySubsequences:false)
        guard !parts.isEmpty,parts.count<=5,path.utf8.count<=512,parts.first.map(String.init) != backupFolder else{return false}
        return parts.allSatisfy{part in
            !part.isEmpty && part != "." && part != ".." && part.utf8.count<=200 &&
            part.utf8.allSatisfy{$0>=48 && $0<=57 || $0>=65 && $0<=90 || $0>=97 && $0<=122 || [45,46,95].contains($0)}
        }
    }
    private struct Record:Codable{let name:String;let existed:Bool;let size:Int;let integrity:String?}
    // Portable corruption check for local owner-only backups; not a signature or authentication.
    private static func integrity(_ data:Data)->String{
        var hash:UInt64=14695981039346656037
        for byte in data{hash=(hash ^ UInt64(byte)) &* 1099511628211}
        return String(hash,radix:16)
    }
    private struct Manifest:Codable{let version:Int;let records:[Record]}
    private func checked(_ name:String,base:URL,createParents:Bool=false)throws->URL{
        guard allowedFiles.contains(name),Self.isSafeRelative(name),try LocalFileSafety.type(at:base) == .typeDirectory else{throw VIONError.denied}
        var current=base
        let parts=name.split(separator:"/").map(String.init)
        for part in parts.dropLast(){
            current.appendPathComponent(part,isDirectory:true)
            if let kind=try LocalFileSafety.type(at:current){guard kind == .typeDirectory else{throw VIONError.denied}}
            else if createParents{try LocalFileSafety.ownerDirectory(current)}
            else{return parts.reduce(base){$0.appendingPathComponent($1)}}
        }
        current.appendPathComponent(parts.last!)
        if let kind=try LocalFileSafety.type(at:current){guard kind == .typeRegular else{throw VIONError.denied}}
        return current
    }
    public func resetPlan()throws->[String]{
        guard try LocalFileSafety.type(at:root) != nil else{return []}
        return try allowedFiles.sorted().filter{try LocalFileSafety.type(at:checked($0,base:root)) != nil}
    }
    private func backup(_ names:[String])throws->LocalSettingsBackup{
        try LocalFileSafety.ownerDirectory(root)
        let parent=root.appendingPathComponent(Self.backupFolder,isDirectory:true)
        try LocalFileSafety.ownerDirectory(parent)
        let directory=parent.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try LocalFileSafety.ownerDirectory(directory)
        let files=directory.appendingPathComponent("files",isDirectory:true)
        try LocalFileSafety.ownerDirectory(files)
        var records:[Record]=[]
        for name in names {
            let from=try checked(name,base:root)
            if try LocalFileSafety.type(at:from) != nil{
                let data=try BoundedData.read(from,limit:Self.maxFileBytes)
                let to=try checked(name,base:files,createParents:true)
                try LocalFileSafety.ownerWrite(data,to:to)
                guard try BoundedData.read(to,limit:Self.maxFileBytes)==data else{throw VIONError.invalid("Backup verification failed")}
                records.append(.init(name:name,existed:true,size:data.count,integrity:Self.integrity(data)))
            }else{records.append(.init(name:name,existed:false,size:0,integrity:nil))}
        }
        let manifest=try JSONEncoder().encode(Manifest(version:1,records:records))
        try LocalFileSafety.ownerWrite(manifest,to:directory.appendingPathComponent("manifest.json"))
        return .init(directory:directory,files:names)
    }
    /// All inputs must be decoded/validated before calling. The caller serializes access.
    /// Per-file writes are atomic; the verified backup allows rollback after a process crash
    /// (multi-file transactions are not inherently crash-atomic).
    public func replace(files:[String:Data],removing:Set<String>=[])throws->LocalSettingsBackup{
        let names=Set(files.keys).union(removing)
        guard !names.isEmpty, names.isSubset(of:allowedFiles),names.allSatisfy(Self.isSafeRelative),
              Set(files.keys).isDisjoint(with:removing),files.values.allSatisfy({$0.count<=Self.maxFileBytes})
        else{throw VIONError.denied}
        let stored=try backup(names.sorted())
        do {
            for name in names.sorted(){
                let path=try checked(name,base:root,createParents:files[name] != nil)
                if let data=files[name] {
                    try LocalFileSafety.ownerWrite(data,to:path)
                    guard try BoundedData.read(path,limit:Self.maxFileBytes)==data else{throw VIONError.invalid("Settings write verification failed")}
                }else if try LocalFileSafety.type(at:path) != nil{try FileManager.default.removeItem(at:path)}
            }
            return stored
        }catch{
            do {try restore(stored)}
            catch{throw VIONError.invalid("Settings rollback failed. Verified backup retained.")}
            throw error
        }
    }
    public func restore(_ backup:LocalSettingsBackup)throws{
        let parent=root.appendingPathComponent(Self.backupFolder,isDirectory:true)
        guard backup.directory.deletingLastPathComponent().standardizedFileURL==parent.standardizedFileURL,
              UUID(uuidString:backup.directory.lastPathComponent) != nil,
              try LocalFileSafety.type(at:parent) == .typeDirectory,
              try LocalFileSafety.type(at:backup.directory) == .typeDirectory
        else{throw VIONError.denied}
        let manifestURL=backup.directory.appendingPathComponent("manifest.json")
        guard try LocalFileSafety.type(at:manifestURL) == .typeRegular else{throw VIONError.denied}
        let manifest=try JSONDecoder().decode(Manifest.self,from:BoundedData.read(manifestURL,limit:4*1024*1024))
        guard manifest.version==1,Set(manifest.records.map(\.name)).count==manifest.records.count,
              Set(manifest.records.map(\.name))==Set(backup.files),
              Set(backup.files).isSubset(of:allowedFiles)
        else{throw VIONError.invalid("Invalid backup manifest")}
        let source=backup.directory.appendingPathComponent("files",isDirectory:true)
        // Validate every backup file before changing any original.
        for row in manifest.records where row.existed{
            let input=try checked(row.name,base:source)
            let bytes=try BoundedData.read(input,limit:Self.maxFileBytes)
            guard bytes.count==row.size,row.integrity==Self.integrity(bytes) else{throw VIONError.invalid("Damaged backup")}
        }
        for row in manifest.records{
            let output=try checked(row.name,base:root,createParents:row.existed)
            if row.existed{
                let data=try BoundedData.read(checked(row.name,base:source),limit:Self.maxFileBytes)
                try LocalFileSafety.ownerWrite(data,to:output)
                guard try BoundedData.read(output,limit:Self.maxFileBytes)==data else{throw VIONError.invalid("Rollback verification failed")}
            }else if try LocalFileSafety.type(at:output) != nil{try FileManager.default.removeItem(at:output)}
        }
    }
    /// The UI must show a destructive confirmation first. The app-owned allowlist and
    /// verified backup prevent reset from deleting media, downloads or unrelated files.
    public func reset(confirmed:Bool)throws->LocalSettingsBackup?{
        guard confirmed else{throw VIONError.denied}
        let plan=try resetPlan()
        guard !plan.isEmpty else{return nil}
        return try replace(files:[:],removing:Set(plan))
    }
}
