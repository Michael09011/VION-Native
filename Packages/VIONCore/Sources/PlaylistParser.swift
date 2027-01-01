// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
public enum PlaylistParser {
    public static let limit=32*1024*1024
    private struct ChannelFingerprint:Hashable{
        var name:String,url:String,tvgID:String,providerID:String,category:String,country:String,streamType:String
        var headers:[String:String]
        init(_ row:Channel){name=row.name;url=row.url;tvgID=row.tvgID;providerID=row.providerID ?? "";category=row.category;country=row.country;streamType=row.streamType;headers=row.headers}
    }
    static let schemes:Set<String>=["http","https","rtmp","rtmps","rtsp","rtsps","udp","rtp","srt"]
    public static func address(_ raw:String,base:URL?=nil,webOnly:Bool=false)->String {
        guard !raw.unicodeScalars.contains(where:{$0.value<32 || $0.value==127}),let u=URL(string:raw.trimmingCharacters(in:.whitespacesAndNewlines),relativeTo:base)?.absoluteURL,
              let scheme=u.scheme?.lowercased(),(webOnly ? ["http","https"].contains(scheme):schemes.contains(scheme)),
              let host=u.host,!host.isEmpty,u.port != 0 else{return ""}
        return u.absoluteString
    }
    static func str(_ x:Any?)->String { if let s=x as? String {return s.trimmingCharacters(in:.whitespacesAndNewlines)}; if let n=x as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(){return n.stringValue};return "" }
    static let headerKeys=["user-agent":"User-Agent","http-user-agent":"User-Agent","user_agent":"User-Agent","useragent":"User-Agent","http_user_agent":"User-Agent","referer":"Referer","referrer":"Referer","http-referrer":"Referer","http-referer":"Referer","http_referer":"Referer","http_referrer":"Referer","origin":"Origin","http-origin":"Origin","http_origin":"Origin"]
    public static func safeHeaders(_ raw:[String:Any])->[String:String] {
        var out:[String:String]=[:]
        for k in raw.keys.sorted() {
            let v=raw[k]
            guard let key=headerKeys[k.lowercased()],let val=v as? String,!val.isEmpty,val.utf8.count<=2048,val.utf8.allSatisfy({$0>=32 && $0<127}) else{continue}
            if key != "User-Agent" {
                guard !address(val,webOnly:true).isEmpty,let u=URLComponents(string:val),u.user==nil,u.password==nil else{continue}
                if key=="Origin" && (!(u.path.isEmpty || u.path=="/") || u.query != nil || u.fragment != nil){continue}
            }
            out[key]=val
        };return out
    }
    static func stream(_ raw:String)->(String,[String:String]){
        let parts=raw.split(separator:"|",maxSplits:1,omittingEmptySubsequences:false)
        guard parts.count==2,parts[1].contains("="),parts[1].filter({$0=="&"}).count<64 else{return(raw,[:])}
        var parsed:[String:Any]=[:];let fields=URLComponents(string:"https://example.invalid/?"+parts[1])?.queryItems ?? []
        for field in fields {parsed[field.name]=field.value};return(String(parts[0]),safeHeaders(parsed))
    }
    public static func parse(_ input:Data,name:String,base:URL?=nil,expected:String="auto") throws->Playlist {
        let data=try BoundedData.unpack(input,inputLimit:limit,outputLimit:limit)
        guard var text=String(data:data,encoding:.utf8) else{throw VIONError.invalid("Invalid UTF-8")}
        if text.hasPrefix("\u{FEFF}"){text.removeFirst()};text=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else{throw VIONError.empty};guard !text.hasPrefix("<") else{throw VIONError.invalid("HTML is not a playlist")}
        let format=(text.hasPrefix("{") || text.hasPrefix("[")) ? "json":"m3u"
        guard expected=="auto" || expected==format else{throw VIONError.invalid("Unexpected playlist format")}
        let (rows,total)=try format=="json" ? parseJSON(text,base:base) : parseM3U(text,base:base)
        guard !rows.isEmpty else{throw VIONError.empty}
        var result:[Channel]=[];let source=UUID().uuidString;var seen=Set<ChannelFingerprint>()
        for (i,var row) in rows.enumerated(){guard seen.insert(ChannelFingerprint(row)).inserted else{continue};row.id=source+":"+String(i);row.providerHeaders=row.headers;row.providerName=row.name;result.append(row)}
        return Playlist(id:source,name:name,kind:base==nil ? "local":"remote",location:base?.absoluteString ?? "",format:format,channels:result,inspected:total,duplicateCount:rows.count-result.count)
    }
    public static func direct(name:String,url:String) throws->Playlist {
        let (u,h)=stream(url);let valid=address(u);guard !valid.isEmpty else{throw VIONError.invalid("Invalid stream URL")}
        return Playlist(name:name,kind:"direct",location:valid,format:"direct",channels:[Channel(name:name,url:valid,headers:h,providerHeaders:h,providerName:name)],inspected:1)
    }
    static func parseJSON(_ text:String,base:URL?) throws->([Channel],Int){
        let root=try JSONSerialization.jsonObject(with:Data(text.utf8));var dict=root as? [String:Any] ?? [:]
        var rows=(root as? [Any]) ?? (dict["channels"] as? [Any])
        if rows==nil {for key in ["data","playlist"] {if let list=dict[key] as? [Any]{rows=list;break};if let nested=dict[key] as? [String:Any],let list=nested["channels"] as? [Any]{rows=list;if nested["categories"] != nil {dict["categories"]=nested["categories"]};break}}}
        guard let rows else{throw VIONError.invalid("JSON must contain a channel array")}
        var cats:[String:String]=[:];for x in dict["categories"] as? [[String:Any]] ?? []{cats[str(x["id"])]=str(x["name"])}
        func first(_ row:[String:Any],_ keys:[String])->String{keys.map{str(row[$0])}.first{ !$0.isEmpty } ?? ""}
        let result=rows.compactMap{element -> Channel? in
            guard let row=element as? [String:Any] else{return nil}
            let name=first(row,["name","title","tvg_name"]), raw=first(row,["stream_url","url","file","link","stream"])
            let (u,uh)=stream(raw);let url=address(u,base:base)
            var aliases=(row["channels"] as? [Any] ?? []).map(str).filter{ !$0.isEmpty }
            if let quality=row["quality"] as? [String:Any]{for value in quality.values{aliases += ((value as? [Any]) ?? [value]).map(str).filter{ !$0.isEmpty }}}
            guard !url.isEmpty || (!name.isEmpty && raw.isEmpty && (!aliases.isEmpty || row["number"] != nil || row["epg"] != nil)) else {return nil}
            var h=safeHeaders(row["headers"] as? [String:Any] ?? row["http_headers"] as? [String:Any] ?? row["httpHeaders"] as? [String:Any] ?? [:]);h.merge(safeHeaders(row)){_,new in new}
            let id=first(row,["id"]);let category=str(row["category_id"])
            let firstCategory=first(row,["category","group"])
            return Channel(id:id.isEmpty ? (url.isEmpty ? name:url):id,name:name.isEmpty ? "Unnamed":name,url:url,logo:address(first(row,["logo","tvg_logo","icon"]),base:base,webOnly:true),category:cats[category] ?? (firstCategory.isEmpty ? category:firstCategory),country:str(row["country"]),description:str(row["description"]),streamType:first(row,["stream_type","streamType"]).lowercased(),epgID:first(row,["epg_id","epg"]),tvgID:first(row,["tvg_id","tvgId"]),isLive:(row["live"] as? Bool) != false,featured:(row["featured"] as? Bool)==true,headers:h.merging(uh){_,new in new},aliases:aliases,providerID:id.isEmpty ? nil:id)
        };return(result,rows.count)
    }
    static func parseM3U(_ text:String,base:URL?)throws->([Channel],Int){
        let lines=text.components(separatedBy:.newlines).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{ !$0.isEmpty }
        if lines.contains(where:{$0.uppercased().hasPrefix("#EXT-X-TARGETDURATION:") || $0.uppercased().hasPrefix("#EXT-X-STREAM-INF:")}){
            guard let base else {throw VIONError.invalid("Register HLS as a direct stream URL")}
            return([Channel(id:base.absoluteString,name:base.deletingPathExtension().lastPathComponent,url:base.absoluteString,streamType:"hls")],1)
        }
        let re=try NSRegularExpression(pattern:#"([\w-]+)\s*=\s*(?:"([^"]*)"|([^\s"]+))"#)
        var attrs:[String:Any]=[:],hints:[String:Any]=[:],name="",total=0,rows:[Channel]=[]
        for line in lines{
            let upper=line.uppercased()
            if upper.hasPrefix("#EXTINF:"){
                var quoted=false,split:String.Index?
                for i in line.indices{if line[i]=="\""{quoted.toggle()};if line[i]=="," && !quoted{split=i;break}}
                let header=split.map{String(line[..<$0])} ?? line;name=split.map{String(line[line.index(after:$0)...]).trimmingCharacters(in:.whitespaces)} ?? "";attrs=[:];hints=[:]
                for m in re.matches(in:header,range:NSRange(header.startIndex...,in:header)){
                    guard let k=Range(m.range(at:1),in:header) else{continue};let v=Range(m.range(at:2),in:header) ?? Range(m.range(at:3),in:header);attrs[String(header[k]).lowercased()]=v.map{String(header[$0])} ?? ""
                }
            } else if upper.hasPrefix("#EXTVLCOPT:") {
                let p=line.dropFirst(11).split(separator:"=",maxSplits:1).map(String.init);if p.count==2{hints.merge(safeHeaders([p[0]:p[1]])){_,new in new}}
            } else if upper.hasPrefix("#EXTHTTP:") {
                if let data=String(line.dropFirst(9)).data(using:.utf8),data.count<=8192,
                   let raw=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] {
                    hints.merge(safeHeaders(raw)){_,new in new}
                }
            } else if upper.hasPrefix("#KODIPROP:") {
                let p=line.dropFirst(10).split(separator:"=",maxSplits:1).map(String.init);if p.count==2,["inputstream.adaptive.stream_headers","inputstream.adaptive.manifest_headers"].contains(p[0].lowercased()){for(k,v) in stream("https://example.invalid/|"+p[1]).1{hints[k]=v}}
            } else if upper.hasPrefix("#EXTGRP:"){attrs["group-title"]=String(line.dropFirst(8))}
            else if !line.hasPrefix("#"){
                total+=1;let (u,uh)=stream(line);let url=address(u,base:base)
                if !url.isEmpty {let tvg=str(attrs["tvg-name"]);let title=name.isEmpty ? (tvg.isEmpty ? URL(string:url)?.host ?? "Unnamed":tvg):name
                    rows.append(Channel(id:url,name:title,url:url,logo:address(str(attrs["tvg-logo"]),base:base,webOnly:true),category:str(attrs["group-title"] ?? attrs["group"]),country:str(attrs["tvg-country"]),tvgID:str(attrs["tvg-id"] ?? attrs["tvgid"]),headers:safeHeaders(attrs).merging(safeHeaders(hints)){_,new in new}.merging(uh){_,new in new},aliases:tvg.isEmpty ? []:[tvg]))
                };attrs=[:];hints=[:];name=""
            }
        };return(rows,total)
    }
}
import CoreFoundation
