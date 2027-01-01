// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import AppKit
import VIONCore
import VIONCaptionKit
import VIONEPGKit
import VIONPlayerKit
import VIONDesignSystem
import VIONMacPlayback

private extension PlaybackAspectRatio {
    var localizationKey:String{switch self{case .original:"aspectDefault";case .fill:"aspectFill";case .stretch:"aspectStretch";case .ratio16x9:"aspect16x9";case .ratio4x3:"aspect4x3"}}
}
private extension CaptionRGBColor{
    var color:Color{Color(red:red,green:green,blue:blue)}
    init(_ color:Color){
        let rgb=NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(red:rgb.redComponent,green:rgb.greenComponent,blue:rgb.blueComponent)
    }
}
private extension CaptionFontFamily {
    var design:Font.Design{switch self{case .system:.default;case .rounded:.rounded;case .serif:.serif;case .monospaced:.monospaced}}
}
struct CaptionTimedOverlay:View{
    @ObservedObject var captions:AppleCaptionController
    let preferences:CaptionDisplayPreferences
    var body:some View {
        let p=preferences.normalized
        let content=captions.displaySnapshot.presentation(preferences:p)
        if content.hasText{
            VStack(spacing:4){
                if let original=content.original{Text(original).font(.system(size:p.fontSize*0.88,weight:.medium,design:p.fontFamily.design)).foregroundStyle(p.originalColor.color)}
                if let translated=content.translated{Text(translated).font(.system(size:p.fontSize,weight:.semibold,design:p.fontFamily.design)).foregroundStyle(p.translationColor.color)}
                if let fresh=content.liveDraft{Text(fresh).font(.system(size:p.fontSize*0.72,weight:.medium,design:p.fontFamily.design)).foregroundStyle(p.originalColor.color.opacity(0.85))}
            }.multilineTextAlignment(.center).padding(10).background(p.backgroundColor.color.opacity(p.backgroundOpacity),in:RoundedRectangle(cornerRadius:8)).padding(.vertical,23).padding(.horizontal,14)
        }
    }
}
struct CaptionAppearanceSettings:View{
    @ObservedObject var m:VIONModel
    private var l:L10n{m.l}
    private func color(_ path:WritableKeyPath<CaptionDisplayPreferences,CaptionRGBColor>)->Binding<Color>{
        Binding(get:{m.captionPreferences[keyPath:path].color},set:{m.captionPreferences[keyPath:path]=CaptionRGBColor($0)})
    }
    private func fontLabel(_ f:CaptionFontFamily)->String{switch f{case .system:l.t("captionFontSystem");case .rounded:l.t("fontRounded");case .serif:l.t("fontSerif");case .monospaced:l.t("fontMonospaced")}}
    private func positionLabel(_ p:CaptionPosition)->String{switch p{case .bottom:l.t("captionBottom");case .center:l.t("captionCenter");case .top:l.t("captionTop")}}
    private func modeLabel(_ p:CaptionDisplayMode)->String{switch p{case .both:l.t("captionBoth");case .original:l.t("captionOriginalOnly");case .translation:l.t("captionTranslationOnly")}}
    var body:some View{
        VStack(alignment:.leading,spacing:9){
            Picker(l.t("captionFont"),selection:$m.captionPreferences.fontFamily){ForEach(CaptionFontFamily.allCases,id:\.self){Text(fontLabel($0)).tag($0)}}
            HStack{Text(l.t("captionSize"));Slider(value:$m.captionPreferences.fontSize,in:12...48,step:1);Text(String(Int(m.captionPreferences.fontSize)))}
            ColorPicker(l.t("captionOriginalColor"),selection:color(\.originalColor),supportsOpacity:false)
            ColorPicker(l.t("captionTranslationColor"),selection:color(\.translationColor),supportsOpacity:false)
            ColorPicker(l.t("captionBackgroundColor"),selection:color(\.backgroundColor),supportsOpacity:false)
            HStack{Text(l.t("captionBackgroundOpacity"));Slider(value:$m.captionPreferences.backgroundOpacity,in:0...1);Text(String(Int(m.captionPreferences.backgroundOpacity*100))+"%")}
            Picker(l.t("captionPosition"),selection:$m.captionPreferences.position){ForEach(CaptionPosition.allCases,id:\.self){Text(positionLabel($0)).tag($0)}}
            Picker(l.t("captionDisplayMode"),selection:$m.captionPreferences.mode){ForEach(CaptionDisplayMode.allCases,id:\.self){Text(modeLabel($0)).tag($0)}}
            HStack{Text(l.t("captionDisplayDuration"));Slider(value:$m.captionPreferences.displayDuration,in:1...15,step:1);Text(String(Int(m.captionPreferences.displayDuration))+"s")}
            HStack{Text(l.t("captionSyncOffset"));Slider(value:$m.captionPreferences.syncOffset,in:-5...5,step:0.1);Text(String(format:"%+.1fs",m.captionPreferences.syncOffset))}
            Text(l.t("captionSyncHelp")).font(.caption).foregroundStyle(VIONTheme.muted)
        }
    }
}
struct PlaybackOptionsMenu:View{
    @ObservedObject var m:VIONModel
    @ObservedObject var engine:MPVEngine
    private var l:L10n{m.l}
    var body:some View{
        Menu{
            Menu(l.t("aspectRatio")){
                ForEach(PlaybackAspectRatio.allCases){mode in Button{m.setChannelAspect(mode)}label:{if engine.aspectRatio==mode{Label(l.t(mode.localizationKey),systemImage:"checkmark")}else{Text(l.t(mode.localizationKey))}}}
            }
            Button(l.t("videoZoomIn")){m.setChannelZoom(min(3,engine.zoom+0.25))}
            Button(l.t("videoZoomOut")){m.setChannelZoom(max(0.5,engine.zoom-0.25))}
            Button(l.t("videoZoomReset")){m.setChannelZoom(1)}
            Menu(l.t("audioTrack")){
                Button(l.t("trackAuto")){m.selectTrack("auto",subtitle:false)}
                Button(l.t("trackOff")){m.selectTrack("off",subtitle:false)}
                ForEach(engine.audioTracks){track in Button{m.selectTrack("id:"+String(track.id),subtitle:false)}label:{if track.selected{Label(track.label,systemImage:"checkmark")}else{Text(track.label)}}}
            }.disabled(engine.channel==nil)
            Menu(l.t("subtitleTrack")){
                Button(l.t("trackAuto")){m.selectTrack("auto",subtitle:true)}
                Button(l.t("trackOff")){m.selectTrack("off",subtitle:true)}
                ForEach(engine.subtitleTracks){track in Button{m.selectTrack("id:"+String(track.id),subtitle:true)}label:{if track.selected{Label(track.label,systemImage:"checkmark")}else{Text(track.label)}}}
                Button(l.t("addExternalSubtitle")){m.addExternalSubtitle()}
            }.disabled(engine.channel==nil)
            Button(l.t("retry")){engine.retryNow()}.disabled(engine.channel==nil)
        }label:{Image(systemName:"slider.horizontal.3").help(l.t("settingsPlayback"))}
        .menuStyle(.borderlessButton).frame(width:36).accessibilityLabel(l.t("settingsPlayback"))
    }
}
struct PlaybackSettingsPanel:View{
    @ObservedObject var m:VIONModel
    @ObservedObject var engine:MPVEngine
    private var l:L10n{m.l}
    var body:some View{
        VIONCard{VStack(alignment:.leading,spacing:10){
            Text(l.t("settingsPlayback")).font(.headline)
            Picker(l.t("decoder"),selection:$m.library.decoder){Text(l.t("decoderAuto")).tag(DecoderMode.automatic);Text(l.t("decoderHardware")).tag(DecoderMode.hardwareOnly);Text(l.t("decoderSoftware")).tag(DecoderMode.software)}.onChange(of:m.library.decoder){_,v in engine.setDecoder(v);m.save()}
            Picker(l.t("aspectRatio"),selection:Binding(get:{PlaybackAspectRatio(rawValue:m.preferences.player.aspectRatio) ?? .original},set:{m.preferences.player.aspectRatio=$0.rawValue})){ForEach(PlaybackAspectRatio.allCases){Text(l.t($0.localizationKey)).tag($0)}}
            HStack{Text(l.t("videoZoom"));Slider(value:$m.preferences.player.zoom,in:0.5...3,step:0.1);Text(String(format:"%.1fx",m.preferences.player.zoom))}
            HStack{Text(l.t("audioDelay"));Slider(value:$m.preferences.player.audioDelay,in:-10...10,step:0.1);Text(String(format:"%+.1fs",m.preferences.player.audioDelay))}
            HStack{Text(l.t("subtitleDelay"));Slider(value:$m.preferences.player.subtitleDelay,in:-10...10,step:0.1);Text(String(format:"%+.1fs",m.preferences.player.subtitleDelay))}
            Button(l.t("delayReset")){m.preferences.player.audioDelay=0;m.preferences.player.subtitleDelay=0}
            Picker(l.t("deinterlace"),selection:$m.preferences.player.deinterlace){Text(l.t("trackAuto")).tag("automatic");Text(l.t("trackOff")).tag("off");Text(l.t("deinterlaceOn")).tag("on")}
            Toggle(l.t("mute"),isOn:$m.preferences.player.muted)
            Text(l.t("settingsConnection")).font(.headline)
            Toggle(l.t("reconnect"),isOn:$m.library.reconnect).onChange(of:m.library.reconnect){_,v in engine.reconnect=v;m.save()}
            Stepper(l.t("reconnectAttempts")+" "+String(m.preferences.player.maxReconnectAttempts),value:$m.preferences.player.maxReconnectAttempts,in:0...10)
            Stepper(l.t("networkTimeout")+" "+String(Int(m.preferences.player.networkTimeout))+"s",value:$m.preferences.player.networkTimeout,in:5...60,step:5)
            Stepper(l.t("stallTimeout")+" "+String(Int(m.preferences.player.stallTimeout))+"s",value:$m.preferences.player.stallTimeout,in:5...60,step:5)
            Text(engine.networkAvailable ? l.t("networkRestored"):l.t("networkUnavailable")).font(.caption).foregroundStyle(VIONTheme.muted)
            if let retry=engine.retryDelay{Text(l.t("retryDelay")+" "+String(format:"%.0fs",retry)+" · "+String(engine.retryAttempt)).font(.caption)}
            Button(l.t("retry")){engine.retryNow()}.disabled(engine.channel==nil)
        }}
    }
}
struct PlaylistRefreshSettings:View{
    @ObservedObject var m:VIONModel
    private var l:L10n{m.l}
    var body:some View{
        VIONCard{VStack(alignment:.leading,spacing:9){
            Text(l.t("settingsPlaylist")).font(.headline)
            Toggle(l.t("playlistAutoRefresh"),isOn:$m.preferences.playlistRefresh.autoEnabled)
            Toggle(l.t("playlistRefreshOnLaunch"),isOn:$m.preferences.playlistRefresh.refreshOnLaunch)
            Stepper(String(format:l.t("playlistIntervalHours"),m.preferences.playlistRefresh.intervalHours),value:$m.preferences.playlistRefresh.intervalHours,in:1...168)
            Button(l.t("refreshAllPlaylists")){m.refreshPlaylists()}.disabled(m.working || !m.library.playlists.contains(where:PlaylistRefresh.canRefresh))
            ForEach(m.library.playlists){playlist in
                VStack(alignment:.leading,spacing:3){
                    Text(playlist.name).font(.subheadline.bold())
                    if let st=m.preferences.playlistRefresh.statusByPlaylistID[playlist.id]{
                        if let last=st.lastSuccess{HStack{Text(l.t("playlistRefreshLastTime"));Text(last,style:.date);Text(last,style:.time)}.font(.caption)}
                        if let succeeded=st.lastSucceeded{Text(succeeded ? l.t("playlistRefreshDone"):l.t("playlistRefreshFailed")).font(.caption).foregroundStyle(succeeded ? VIONTheme.normal:VIONTheme.error)}
                        Text("+\(st.added) −\(st.removed) · "+l.t("playlistChanged")+" \(st.changed ?? 0)").font(.caption)
                    }else{Text(l.t("playlistRefreshNever")).font(.caption).foregroundStyle(VIONTheme.muted)}
                }
            }
        }}
    }
}

struct EPGProgramTimeline:View{
    let programmes:[VIONEPGKit.Programme]
    let start:Date
    let end:Date
    let language:String
    private let pointsPerHour:Double=140
    private var width:Double{max(0,end.timeIntervalSince(start)/3600*pointsPerHour)}
    var body:some View{
        ScrollView(.horizontal){
            VStack(alignment:.leading,spacing:4){
                HStack(spacing:0){
                    ForEach(0..<max(1,Int(ceil(width/pointsPerHour))),id:\.self){hour in
                        Text(start.addingTimeInterval(Double(hour)*3600),style:.time)
                            .font(.caption2).foregroundStyle(VIONTheme.muted)
                            .frame(width:pointsPerHour,alignment:.leading)
                    }
                }
                ZStack(alignment:.leading){
                    RoundedRectangle(cornerRadius:4).fill(VIONTheme.sidebar).frame(width:width,height:38)
                    ForEach(programmes){p in
                        let x=max(0,p.start.timeIntervalSince(start)/3600*pointsPerHour)
                        let length=max(0,min(end,p.stop).timeIntervalSince(max(start,p.start))/3600*pointsPerHour)
                        if length>0{
                            Text(p.title(language:language)).font(.caption).lineLimit(1).padding(.horizontal,4)
                                .frame(width:max(1,length-2),height:34,alignment:.leading)
                                .background(VIONTheme.accent2.opacity(0.36),in:RoundedRectangle(cornerRadius:5))
                                .offset(x:x)
                        }
                    }
                }.frame(width:width,height:38,alignment:.leading).clipped()
            }.padding(.horizontal,16)
        }.frame(height:72)
    }
}
