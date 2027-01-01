// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import VIONCore
public struct EPGText: Codable, Hashable, Sendable {public var lang:String;public var text:String;public init(_ lang:String,_ text:String){self.lang=lang;self.text=text}}
public struct Programme: Codable, Hashable, Sendable, Identifiable {
    public var station:String;public var start:Date;public var stop:Date;public var titles:[EPGText];public var descriptions:[EPGText]
    public var id:String{"\(station):\(start.timeIntervalSince1970)"}
    public init(station:String,start:Date,stop:Date,titles:[EPGText],descriptions:[EPGText]=[]){self.station=station;self.start=start;self.stop=stop;self.titles=titles;self.descriptions=descriptions}
    public func title(language:String)->String {Self.pick(titles,language)}
    public func detail(language:String)->String {Self.pick(descriptions,language)}
    static func pick(_ values:[EPGText],_ lang:String)->String{values.first{ String($0.lang.lowercased().split(separator:"-").first ?? "") == lang.lowercased() }?.text ?? values.first?.text ?? ""}
    public func progress(at now:Date)->Double{guard stop>start else{return 0};return max(0,min(1,now.timeIntervalSince(start)/stop.timeIntervalSince(start)))}
}
public struct Guide: Codable, Sendable, Equatable {
    public var stations:[String:[String]]
    public var programmes:[Programme]
    public var mapping:[String:String]
    public init(stations:[String:[String]]=[:],programmes:[Programme]=[],mapping:[String:String]=[:]){self.stations=stations;self.programmes=programmes;self.mapping=mapping}
    public init(legacy:LegacySnapshot){
        stations=legacy.labels;mapping=legacy.mappings;programmes=legacy.guideRows.map{Programme(station:"\($0.source):\($0.station)",start:Date(timeIntervalSince1970:$0.start),stop:Date(timeIntervalSince1970:$0.stop),titles:[EPGText("",$0.title)],descriptions:[EPGText("",$0.description)])}
    }
    public func resolve(_ ch:Channel)->String?{
        if let manual=mapping[ch.id],stations[manual] != nil{return manual}
        for id in [ch.epgID,ch.tvgID] where !id.isEmpty{
            if stations[id] != nil{return id}
            let qualified=stations.keys.filter{$0.hasSuffix(":"+id)};if qualified.count==1{return qualified.first}
        }
        let normalized=normalize(ch.name),names=Set(([ch.name]+ch.aliases).map(normalize));let matches=stations.filter{$0.value.contains{names.contains(normalize($0))}}
        if matches.count==1{return matches.first?.key};if !matches.isEmpty{return nil}
        let alias=aliasIndex[normalized];guard let alias else{return nil}
        let candidates=stations.filter{$0.value.contains{aliasIndex[normalize($0)]==alias}}
        return candidates.count==1 ? candidates.first?.key:nil
    }
    public func current(_ ch:Channel,at now:Date=Date())->Programme?{guard let id=resolve(ch) else{return nil};return programmes.first{$0.station==id && $0.start<=now && now<$0.stop}}
    public func next(_ ch:Channel,at now:Date=Date())->Programme?{
        guard let id=resolve(ch) else{return nil}
        return programmes.filter{$0.station==id && $0.start>now}.min{$0.start<$1.start}
    }
    public func currentAndNext(_ ch:Channel,at now:Date=Date())->(current:Programme?,next:Programme?){
        (current(ch,at:now),next(ch,at:now))
    }
    public func schedule(_ ch:Channel,from:Date,to:Date)->[Programme]{guard let id=resolve(ch) else{return []};return programmes.filter{$0.station==id && $0.stop>from && $0.start<to}.sorted{$0.start<$1.start}}
}
func normalize(_ name:String)->String {
    let n=name.precomposedStringWithCompatibilityMapping.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
    return n.replacingOccurrences(of:#"(?:\s+|\s*\()(?:hd|sd|4k|uhd)\)?$"#,with:"",options:.regularExpression).filter{ !$0.isWhitespace }
}
let aliasIndex:[String:String] = {
    let groups=[["ntv","日本テレビ","日テレ"],["tbs","tbsテレビ"],["fuji tv","フジテレビ"],["tv asahi","テレビ朝日"],["tv tokyo","テレビ東京"],["mbs","毎日放送"],["abc","朝日放送"],["ytv","読売テレビ"]]
    return Dictionary(uniqueKeysWithValues:groups.flatMap{g in g.map{(normalize($0),normalize(g[0]))}})
}()
public enum XMLTV {
    public static func timestamp(_ raw:String)->Date?{
        let t=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard t.range(of:#"^\d{14}(?:\s+(?:Z|[+-]\d{4}))?$"#,options:.regularExpression) != nil else{return nil}
        let parts=t.split(whereSeparator:\.isWhitespace)
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.calendar=Calendar(identifier:.gregorian);f.timeZone=TimeZone(secondsFromGMT:0);f.dateFormat="yyyyMMddHHmmss Z";f.isLenient=false
        return f.date(from:String(parts[0])+" "+(parts.count==1 || parts[1]=="Z" ? "+0000":String(parts[1])))
    }
    public static func parse(_ input:Data)throws->Guide{
        let data=try BoundedData.unpack(input,inputLimit:30_000_000,outputLimit:120_000_000)
        // Reject DTD/entity declarations even in UTF-16/32 encodings. No external entity resolution.
        let ascii=String(decoding:data.filter{$0 != 0},as:UTF8.self).uppercased()
        guard !ascii.contains("<!DOCTYPE"),!ascii.contains("<!ENTITY") else{throw VIONError.denied}
        let parser=XMLParser(data:data),delegate=Reader();parser.delegate=delegate;parser.shouldResolveExternalEntities=false
        guard parser.parse(),delegate.validRoot,!delegate.overflow else{throw VIONError.invalid("Invalid or oversized XMLTV")}
        guard !delegate.stations.isEmpty else{throw VIONError.empty}
        return Guide(stations:delegate.stations,programmes:delegate.programmes.filter{delegate.stations[$0.station] != nil}.sorted{$0.start<$1.start})
    }
    private final class Reader:NSObject,XMLParserDelegate{
        var stations:[String:[String]]=[:],programmes:[Programme]=[]
        var depth=0,validRoot=false,overflow=false;var channel="",station="",start:Date?,stop:Date?
        var collect="",lang="",buf="",titles:[EPGText]=[],descs:[EPGText]=[]
        func parser(_ parser:XMLParser,didStartElement e:String,namespaceURI:String?,qualifiedName:String?,attributes a:[String:String]){
            depth+=1;if depth==1{validRoot=e=="tv";if !validRoot{parser.abortParsing()};return}
            if depth==2 && e=="channel"{channel=a["id"] ?? "";if !channel.isEmpty{stations[channel]=[]}}
            if depth==2 && e=="programme"{station=a["channel"] ?? "";start=XMLTV.timestamp(a["start"] ?? "");stop=XMLTV.timestamp(a["stop"] ?? "");titles=[];descs=[]}
            if depth==3 && ["display-name","title","desc"].contains(e){collect=e;lang=a["lang"] ?? "";buf=""}
            if depth>64 || stations.count>100_000 || programmes.count>500_000{overflow=true;parser.abortParsing()}
        }
        func parser(_ parser:XMLParser,foundCharacters string:String){if !collect.isEmpty{buf+=string;if buf.utf8.count>64*1024{overflow=true;parser.abortParsing()}}}
        func parser(_ parser:XMLParser,didEndElement e:String,namespaceURI:String?,qualifiedName:String?){
            if depth==3 && collect==e{let text=buf.trimmingCharacters(in:.whitespacesAndNewlines);if !text.isEmpty{if e=="display-name" && !channel.isEmpty{stations[channel,default:[]].append(text)}else if e=="title"{titles.append(.init(lang,text))}else if e=="desc"{descs.append(.init(lang,text))}};collect="";buf=""}
            if depth==2 && e=="channel"{channel=""}
            if depth==2 && e=="programme"{if !station.isEmpty,let start,let stop,start<stop,!titles.isEmpty{programmes.append(.init(station:station,start:start,stop:stop,titles:titles,descriptions:descs))};station=""}
            depth-=1
        }
    }
}
