// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
public struct CaptionCue: Codable, Equatable, Sendable, Identifiable {
    public var id:UUID;public var start:Double;public var end:Double;public var original:String;public var translated:String?;public var corrected:String?;public var final:Bool
    public init(id:UUID=UUID(),start:Double,end:Double,original:String,translated:String?=nil,corrected:String?=nil,final:Bool){self.id=id;self.start=start;self.end=end;self.original=original;self.translated=translated;self.corrected=corrected;self.final=final}
}
/// A finalized translation must stay paired with its own original even as the next partial arrives.
public struct CaptionPresentation: Equatable, Sendable {
    public let paired: CaptionCue?
    public let live: CaptionCue?
    public init(cues:[CaptionCue],maxTranslationAge:Double = 12) {
        let latest=cues.last
        paired=cues.last(where:{cue in cue.final && !(cue.translated ?? "").isEmpty && (latest?.end ?? cue.end)-cue.end <= maxTranslationAge})
        live=latest?.id == paired?.id ? nil:latest
    }
}
public enum CaptionTranslationError:Error,Sendable {case modelNotInstalled}
public struct CaptionTranslationStats: Equatable, Sendable {
    public let completed:Int, failed:Int, pending:Int, missingModel:Int
}
public enum CaptionFormat:String,Sendable,CaseIterable{case txt,srt,vtt}
public enum CaptionExport {
    static func stamp(_ v:Double,sep:String)->String{let ms=Int(min(359_999_999,max(0,v.isFinite ? v:0)*1000).rounded());return String(format:"%02d:%02d:%02d",ms/3_600_000,(ms/60_000)%60,(ms/1000)%60)+sep+String(format:"%03d",ms%1000)}
    public static func text(_ cues:[CaptionCue],format:CaptionFormat)->String{
        let rows=cues.filter{$0.final && $0.start.isFinite && $0.end.isFinite && $0.end>$0.start}.sorted{$0.start<$1.start}
        let sanitize:(String)->String={s in s.replacingOccurrences(of:"\r",with:"").replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"-->",with:"→")}
        return (format == .vtt ? "WEBVTT\n\n":"")+rows.enumerated().map{i,c in
            let body=[c.corrected ?? c.original,c.translated].compactMap{$0}.map(sanitize).joined(separator:"\n")
            switch format{case .txt:return body;case .srt:return "\(i+1)\n\(stamp(c.start,sep:",")) --> \(stamp(c.end,sep:","))\n"+body;case .vtt:return "\(stamp(c.start,sep:".")) --> \(stamp(c.end,sep:"."))\n"+body}
        }.joined(separator:format == .txt ? "\n":"\n\n")+"\n"
    }
}
public protocol CaptionTranslator:Sendable {func translate(_ text:String,source:String,target:String) async throws -> String}
public protocol CaptionRefiner:Sendable {func refine(_ text:String) async throws -> String}
public actor CaptionPipeline {
    private(set) public var generation:UInt64=0
    private var cues:[CaptionCue]=[]
    private var draft:CaptionCue?
    private var jobs:[UUID:Task<Void,Never>]=[:]
    private var translatedCount=0,translationFailureCount=0,missingModelCount=0
    private let maxCues:Int,maxPending:Int
    public init(maxCues:Int=1500,maxPending:Int=4){self.maxCues=max(1,maxCues);self.maxPending=max(1,maxPending)}
    @discardableResult public func switchChannel()->UInt64{generation &+= 1;for job in jobs.values{job.cancel()};jobs.removeAll();cues.removeAll();draft=nil;translatedCount=0;translationFailureCount=0;missingModelCount=0;return generation}
    public func snapshot()->[CaptionCue]{cues+(draft.map{[$0]} ?? [])}
    public func translationStats()->CaptionTranslationStats{.init(completed:translatedCount,failed:translationFailureCount,pending:jobs.count,missingModel:missingModelCount)}
    public func submit(_ cue:CaptionCue,generation token:UInt64,source:String,target:String,translator:(any CaptionTranslator)?=nil,refiner:(any CaptionRefiner)?=nil){
        guard token==generation,cue.start.isFinite,cue.end.isFinite,cue.end>=cue.start,!cue.original.isEmpty else{return}
        if !cue.final {draft=cue;return}
        draft=nil;var bounded=cue;bounded.original=String(cue.original.prefix(1500));if let i=cues.firstIndex(where:{$0.id==cue.id}){cues[i]=bounded}else{cues.append(bounded)}
        if cues.count>maxCues{cues.removeFirst(cues.count-maxCues)}
        guard jobs[cue.id]==nil,jobs.count<maxPending,translator != nil || refiner != nil else{return}
        let key=cue.id,original=bounded.original
        jobs[key]=Task{
            if let translator, source != target, !Task.isCancelled {
                do{let text=try await translator.translate(original,source:source,target:target);if !Task.isCancelled && token==generation && !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{apply(key,token:token,translated:text,corrected:nil);translatedCount+=1}}
                catch{if !Task.isCancelled && token==generation{translationFailureCount+=1;if case CaptionTranslationError.modelNotInstalled=error{missingModelCount+=1}}}
            }
            if let refiner,!Task.isCancelled,let text=try? await refiner.refine(original){apply(key,token:token,translated:nil,corrected:text)}
            finish(key,token:token)
        }
    }
    private func apply(_ id:UUID,token:UInt64,translated:String?,corrected:String?){
        guard !Task.isCancelled,token==generation,let i=cues.firstIndex(where:{$0.id==id}) else{return}
        if let translated{cues[i].translated=String(translated.prefix(2000))};if let corrected{cues[i].corrected=String(corrected.prefix(2000))}
    }
    private func finish(_ id:UUID,token:UInt64){if token==generation{jobs[id]=nil}}
}
