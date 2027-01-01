// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum AppCacheCategory:String,CaseIterable,Codable,Sendable {
    case logos,thumbnails,epg
}
public struct AppCacheUsage:Equatable,Sendable {
    public let category:AppCacheCategory
    public let bytes:Int64
    public let files:Int
}
/// Root is the private VIONNative app-support directory. Logo/thumbnail caches live
/// under Cache/, EPG cache files in EPG/epg-cache-<UUID>.json. EPG source metadata,
/// legacy guide, playlists, backups and unrelated user files are never deleted.
public struct AppCacheManager:Sendable {
    public let root:URL
    public let epgDirectoryName:String
    public init(root:URL,epgDirectoryName:String="EPG"){self.root=root;self.epgDirectoryName=epgDirectoryName}
    private func directory(for category:AppCacheCategory)throws->URL?{
        guard try LocalFileSafety.type(at:root) != nil else{return nil}
        guard try LocalFileSafety.type(at:root) == .typeDirectory else{throw VIONError.denied}
        let names:[String]
        if category == .epg{
            guard LocalSettingsTransaction.isSafeRelative(epgDirectoryName),!epgDirectoryName.contains("/") else{throw VIONError.denied}
            names=[epgDirectoryName]
        }else{names=["Cache",category.rawValue]}
        var current=root
        for component in names{
            current.appendPathComponent(component,isDirectory:true)
            guard let kind=try LocalFileSafety.type(at:current) else{return nil}
            guard kind == .typeDirectory else{throw VIONError.denied}
        }
        return current
    }
    private func files(for category:AppCacheCategory)throws->[(url:URL,size:Int64)]{
        guard let directory=try directory(for:category) else{return []}
        let fm=FileManager.default
        var result:[(URL,Int64)]=[]
        if category == .epg{
            for file in try fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]){
                let name=file.lastPathComponent
                guard name.hasPrefix("epg-cache-"),name.hasSuffix(".json") else{continue}
                let identifier=String(name.dropFirst(10).dropLast(5))
                let legacy=identifier.count==36 && UUID(uuidString:identifier) != nil
                let generated=identifier.count==73 && identifier[identifier.index(identifier.startIndex,offsetBy:36)]=="-" &&
                    UUID(uuidString:String(identifier.prefix(36))) != nil && UUID(uuidString:String(identifier.suffix(36))) != nil
                guard legacy || generated else{continue}
                let r=try file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
                guard r.isRegularFile==true,r.isSymbolicLink != true else{throw VIONError.denied}
                result.append((file,Int64(r.fileSize ?? 0)))
            }
            return result
        }
        func scan(_ dir:URL,depth:Int=0)throws{
            guard depth<24 else{throw VIONError.tooLarge}
            for file in try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]){
                let r=try file.resourceValues(forKeys:[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                guard r.isSymbolicLink != true else{throw VIONError.denied}
                if r.isDirectory==true{try scan(file,depth:depth+1)}
                else if r.isRegularFile==true{result.append((file,Int64(r.fileSize ?? 0)))}
                else{throw VIONError.denied}
                guard result.count<=100_000 else{throw VIONError.tooLarge}
            }
        }
        try scan(directory)
        return result
    }
    public func usage(_ categories:Set<AppCacheCategory>=Set(AppCacheCategory.allCases))throws->[AppCacheUsage]{
        try AppCacheCategory.allCases.filter{categories.contains($0)}.map{category in
            let data=try files(for:category)
            return .init(category:category,bytes:data.reduce(0){$0+$1.size},files:data.count)
        }
    }
    /// Cache deletion is opt-in and limited to known, re-creatable files. Never deletes
    /// source configuration or the user's legacy guide. Preflight all selections first.
    @discardableResult public func clear(_ categories:Set<AppCacheCategory>,confirmed:Bool)throws->[AppCacheUsage]{
        guard confirmed else{throw VIONError.denied}
        var selected:[(AppCacheCategory,[(url:URL,size:Int64)])]=[]
        for category in AppCacheCategory.allCases where categories.contains(category){selected.append((category,try files(for:category)))}
        for (_,files) in selected{
            for file in files{
                guard try LocalFileSafety.type(at:file.url) == .typeRegular else{throw VIONError.denied}
                try FileManager.default.removeItem(at:file.url)
            }
        }
        return selected.map{.init(category:$0.0,bytes:$0.1.reduce(0){$0+$1.size},files:$0.1.count)}
    }
}
