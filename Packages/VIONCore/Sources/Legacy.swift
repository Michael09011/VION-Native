// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import VIONLegacySQLite
public struct LegacyGuideRow: Sendable, Codable {
    public var source:Int; public var station:String; public var start:Double;public var stop:Double;public var title:String;public var description:String
}
public struct LegacySnapshot: Sendable {
    public var library:Library
    public var guideRows:[LegacyGuideRow]
    public var labels:[String:[String]]
    public var mappings:[String:String]
    public var skipped:Int
}
private final class Rows {
    var rows:[[String:String]]=[]
    var overflow=false
}
public enum LegacyImport {
    private static func query(_ db:OpaquePointer,_ sql:String,optional:Bool=false)throws->[[String:String]]{
        let rows=Rows();let ptr=Unmanaged.passUnretained(rows).toOpaque()
        let code=vion_legacy_read(db,sql,{ ctx,n,values,columns in
            guard let ctx,let values,let columns else{return 1}
            let obj=Unmanaged<Rows>.fromOpaque(ctx).takeUnretainedValue()
            if obj.rows.count>=500_000{obj.overflow=true;return 1}
            var row:[String:String]=[:]
            for i in 0..<Int(n) {if let key=columns[i],let value=values[i]{row[String(cString:key)]=String(cString:value)}}
            obj.rows.append(row);return 0
        },ptr)
        if rows.overflow{throw VIONError.tooLarge}
        if code != 0 {if optional{return []};throw VIONError.invalid("Legacy database table unavailable")}
        return rows.rows
    }
    public static func read(_ url:URL)throws->LegacySnapshot{
        guard url.isFileURL,FileManager.default.fileExists(atPath:url.path),let db=vion_legacy_open(url.path) else{throw VIONError.invalid("Cannot open legacy SQLite read-only")}
        defer{vion_legacy_close(db)}
        let sources=try query(db,"SELECT id,name,kind,location,format,skipped FROM sources ORDER BY position,id")
        let channels=try query(db,"SELECT id,source,content,active,favorite,watched FROM channels ORDER BY id")
        var library=Library(),skipped=0;var bySource:[String:[Channel]]=[:]
        for c in channels {
            guard let s=c["source"],let id=c["id"],let content=c["content"],let row=(try? JSONSerialization.jsonObject(with:Data(content.utf8))) as? [String:Any] else{skipped+=1;continue}
            if c["active"]=="0" && c["favorite"]=="0" && c["watched"]==nil{continue}
            func value(_ k:String)->String{PlaylistParser.str(row[k])}
            let u=PlaylistParser.address(value("url"));let headers=PlaylistParser.safeHeaders(row["headers"] as? [String:Any] ?? [:])
            var ch=Channel(id:"legacy-channel-"+id,name:value("name"),url:u,logo:PlaylistParser.address(value("logo"),webOnly:true),category:value("category"),country:value("country"),description:value("description"),streamType:value("stream_type"),epgID:value("epg_id"),tvgID:value("tvg_id"),isLive:(row["live"] as? Bool) != false,featured:(row["featured"] as? Bool)==true,headers:headers,aliases:row["aliases"] as? [String] ?? [],favorite:c["favorite"] != "0")
            if let w=c["watched"].flatMap(Double.init),w.isFinite{ch.watched=Date(timeIntervalSince1970:w)}
            bySource[s,default:[]].append(ch)
        }
        for s in sources {guard let id=s["id"] else{continue};let rows=bySource[id] ?? [];library.playlists.append(Playlist(id:"legacy-source-"+id,name:s["name"] ?? "Unnamed",kind:s["kind"] ?? "local",location:s["location"] ?? "",format:s["format"] ?? "",channels:rows,inspected:rows.count+(Int(s["skipped"] ?? "") ?? 0)))}
        for p in try query(db,"SELECT key,value FROM preferences",optional:true){
            guard let k=p["key"],let v=p["value"],let raw=try? JSONSerialization.jsonObject(with:Data(v.utf8),options:.fragmentsAllowed) else{continue}
            if k=="language",let s=raw as? String,["en","ko","ja"].contains(s){library.language=s}
            if k=="volume",let n=raw as? NSNumber{library.volume=min(100,max(0,n.doubleValue))}
            if k=="reconnect",let b=raw as? Bool{library.reconnect=b}
            if k=="decoder",let s=raw as? String{library.decoder=s=="no" ? .software:s=="hardware-only" ? .hardwareOnly:.automatic}
        }
        var labels:[String:[String]]=[:];for r in try query(db,"SELECT source,station,label FROM epg_label",optional:true){if let a=r["source"],let b=r["station"],let c=r["label"]{labels[a+":"+b,default:[]].append(c)}}
        var guide:[LegacyGuideRow]=[]
        for r in try query(db,"SELECT source,station,start,stop,title,description FROM epg_programme",optional:true){if let src=r["source"].flatMap(Int.init),let station=r["station"],let start=r["start"].flatMap(Double.init),let stop=r["stop"].flatMap(Double.init),start.isFinite,stop.isFinite,start<stop,let title=r["title"]{guide.append(.init(source:src,station:station,start:start,stop:stop,title:title,description:r["description"] ?? ""))}}
        var mappings:[String:String]=[:];for r in try query(db,"SELECT channel,source,station FROM epg_mapping",optional:true){if let ch=r["channel"],let s=r["source"],let station=r["station"]{mappings["legacy-channel-"+ch]=s+":"+station}}
        return LegacySnapshot(library:library,guideRows:guide,labels:labels,mappings:mappings,skipped:skipped)
    }
}
