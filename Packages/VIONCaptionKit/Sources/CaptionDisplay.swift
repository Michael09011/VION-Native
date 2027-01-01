// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum CaptionFontFamily: String, Codable, CaseIterable, Sendable {case system,rounded,serif,monospaced}
public enum CaptionPosition: String, Codable, CaseIterable, Sendable {case bottom,center,top}
public enum CaptionDisplayMode: String, Codable, CaseIterable, Sendable {case both,original,translation}

/// Portable sRGB values independent of AppKit or SwiftUI. Alpha is controlled by the background opacity setting.
public struct CaptionRGBColor: Codable, Equatable, Sendable {
    public var red:Double
    public var green:Double
    public var blue:Double
    public init(red:Double,green:Double,blue:Double){self.red=red;self.green=green;self.blue=blue}
    public static let white=Self(red:1,green:1,blue:1)
    public static let cyan=Self(red:0,green:1,blue:1)
    public static let black=Self(red:0,green:0,blue:0)
    public var normalized:Self{
        Self(red:Self.component(red),green:Self.component(green),blue:Self.component(blue))
    }
    private static func component(_ x:Double)->Double{x.isFinite ? min(1,max(0,x)):0}
}

public struct CaptionDisplayPreferences: Codable, Equatable, Sendable {
    public var fontFamily:CaptionFontFamily
    public var fontSize:Double
    public var originalColor:CaptionRGBColor
    public var translationColor:CaptionRGBColor
    public var backgroundColor:CaptionRGBColor
    public var backgroundOpacity:Double
    public var position:CaptionPosition
    public var displayDuration:Double
    public var mode:CaptionDisplayMode
    public var syncOffset:Double
    public init(fontFamily:CaptionFontFamily = .system,fontSize:Double=20,
                originalColor:CaptionRGBColor = .white,translationColor:CaptionRGBColor = .cyan,
                backgroundColor:CaptionRGBColor = .black,backgroundOpacity:Double=0.75,
                position:CaptionPosition = .bottom,displayDuration:Double=8,
                mode:CaptionDisplayMode = .both,syncOffset:Double=0){
        self.fontFamily=fontFamily;self.fontSize=fontSize;self.originalColor=originalColor
        self.translationColor=translationColor;self.backgroundColor=backgroundColor
        self.backgroundOpacity=backgroundOpacity;self.position=position;self.displayDuration=displayDuration
        self.mode=mode;self.syncOffset=syncOffset
    }
    private enum CodingKeys:String,CodingKey {case fontFamily,fontSize,originalColor,translationColor,backgroundColor,backgroundOpacity,position,displayDuration,mode,syncOffset}
    /// Older/partial preference JSON is accepted. Invalid individual fields use defaults.
    public init(from decoder:any Decoder)throws{
        let c=try decoder.container(keyedBy:CodingKeys.self)
        self.init(fontFamily:(try? c.decode(CaptionFontFamily.self,forKey:.fontFamily)) ?? .system,
                  fontSize:(try? c.decode(Double.self,forKey:.fontSize)) ?? 20,
                  originalColor:(try? c.decode(CaptionRGBColor.self,forKey:.originalColor)) ?? .white,
                  translationColor:(try? c.decode(CaptionRGBColor.self,forKey:.translationColor)) ?? .cyan,
                  backgroundColor:(try? c.decode(CaptionRGBColor.self,forKey:.backgroundColor)) ?? .black,
                  backgroundOpacity:(try? c.decode(Double.self,forKey:.backgroundOpacity)) ?? 0.75,
                  position:(try? c.decode(CaptionPosition.self,forKey:.position)) ?? .bottom,
                  displayDuration:(try? c.decode(Double.self,forKey:.displayDuration)) ?? 8,
                  mode:(try? c.decode(CaptionDisplayMode.self,forKey:.mode)) ?? .both,
                  syncOffset:(try? c.decode(Double.self,forKey:.syncOffset)) ?? 0)
        self=normalized
    }
    public var normalized:Self{
        var p=self
        func bound(_ n:Double,_ lower:Double,_ upper:Double,_ fallback:Double)->Double{n.isFinite ? min(upper,max(lower,n)):fallback}
        p.fontSize=bound(fontSize,12,48,20)
        p.originalColor=originalColor.normalized;p.translationColor=translationColor.normalized;p.backgroundColor=backgroundColor.normalized
        p.backgroundOpacity=bound(backgroundOpacity,0,1,0.75)
        p.displayDuration=bound(displayDuration,1,15,8)
        p.syncOffset=bound(syncOffset,-5,5,0)
        return p
    }
}

/// Render-ready text. Paired source and target text always belong to the same finalized utterance.
/// A newer draft can be rendered separately only in bilingual mode.
public struct CaptionDisplayContent: Equatable, Sendable {
    public let original:String?
    public let translated:String?
    public let liveDraft:String?
    public var hasText:Bool{original != nil || translated != nil || liveDraft != nil}
    public static let empty=Self(original:nil,translated:nil,liveDraft:nil)
}

/// Immutable render snapshot, published on the UI refresh timer. Its clock is elapsed audio tap time,
/// not a video PTS or Date; the time rolls forward even when no new transcript arrives.
public struct CaptionDisplaySnapshot: Equatable, Sendable {
    fileprivate struct Entry:Equatable,Sendable {
        var cue:CaptionCue
        var originalReadyAt:Double
        var translationReadyAt:Double?
        var originalText:String{cue.corrected ?? cue.original}
    }
    fileprivate let entries:[Entry]
    public let audioTime:Double
    public static let empty=Self(entries:[],audioTime:0)
    fileprivate init(entries:[Entry],audioTime:Double){self.entries=entries;self.audioTime=audioTime}

    public func presentation(preferences:CaptionDisplayPreferences)->CaptionDisplayContent{
        let p=preferences.normalized
        func begins(_ cue:CaptionCue,readyAt:Double)->Double{
            // Positive offset waits an additional interval after a result becomes available.
            // Negative offset can remove timestamp waiting, but may never predict unrecognized speech.
            p.syncOffset>=0
                ? max(readyAt,cue.end)+p.syncOffset
                : max(readyAt,cue.end+p.syncOffset)
        }
        func visible(_ cue:CaptionCue,readyAt:Double)->Bool{
            let start=begins(cue,readyAt:readyAt)
            return audioTime>=start && audioTime<start+p.displayDuration
        }
        // First choose the newest already-eligible result, then expire it. Searching for the newest
        // *unexpired* result could resurrect older text after the newest one timed out.
        let readyOriginal=entries.last(where:{!$0.originalText.isEmpty && audioTime>=begins($0.cue,readyAt:$0.originalReadyAt)})
        let original=readyOriginal.flatMap{visible($0.cue,readyAt:$0.originalReadyAt) ? $0:nil}
        let latestEnd=entries.last?.cue.end ?? 0
        let readyTranslation=entries.last(where:{
            guard let ready=$0.translationReadyAt,$0.cue.final,!($0.cue.translated ?? "").isEmpty else{return false}
            return latestEnd-$0.cue.end<=max(12,p.displayDuration+max(0,p.syncOffset)) && audioTime>=begins($0.cue,readyAt:ready)
        })
        let translated=readyTranslation.flatMap{entry in
            entry.translationReadyAt.flatMap{visible(entry.cue,readyAt:$0) ? entry:nil}
        }
        switch p.mode{
        case .original:return .init(original:original?.originalText,translated:nil,liveDraft:nil)
        case .translation:return .init(original:nil,translated:translated?.cue.translated,liveDraft:nil)
        case .both:
            guard let pair=translated else{return .init(original:original?.originalText,translated:nil,liveDraft:nil)}
            let fresh=original.flatMap{$0.cue.id != pair.cue.id && $0.cue.end>=pair.cue.end ? $0.originalText:nil}
            return .init(original:pair.originalText,translated:pair.cue.translated,liveDraft:fresh)
        }
    }
}

/// Track original and translated result arrival separately, retaining only a bounded display working
/// set. Full caption history is retained independently by CaptionPipeline for export and summary.
public struct CaptionDisplayTimeline: Sendable {
    private var observed:[UUID:CaptionDisplaySnapshot.Entry]=[:]
    private var lastAudioTime:Double=0
    private let capacity:Int
    public init(capacity:Int=64){self.capacity=min(256,max(1,capacity))}
    public mutating func reset(){observed.removeAll();lastAudioTime=0}
    public mutating func update(cues:[CaptionCue],audioTime:Double)->CaptionDisplaySnapshot{
        guard audioTime.isFinite,audioTime>=0 else{return .empty}
        if audioTime<lastAudioTime{reset()}
        lastAudioTime=audioTime
        let latest=cues.suffix(capacity).filter{$0.start.isFinite && $0.end.isFinite && $0.end >= $0.start}
        var next:[UUID:CaptionDisplaySnapshot.Entry]=[:]
        var order:[UUID]=[]
        for cue in latest {
            let old=observed[cue.id],text=cue.corrected ?? cue.original
            let sameOriginal=old?.originalText==text && old?.cue.start==cue.start && old?.cue.end==cue.end
            let sameTranslation=old?.cue.translated==cue.translated
            let hasTranslation=cue.final && !(cue.translated ?? "").isEmpty
            next[cue.id] = .init(cue:cue,originalReadyAt:sameOriginal ? (old?.originalReadyAt ?? audioTime):audioTime,
                               translationReadyAt:hasTranslation ? (sameTranslation ? (old?.translationReadyAt ?? audioTime):audioTime):nil)
            if !order.contains(cue.id){order.append(cue.id)}
        }
        observed=next
        return .init(entries:order.compactMap{next[$0]},audioTime:audioTime)
    }
}
