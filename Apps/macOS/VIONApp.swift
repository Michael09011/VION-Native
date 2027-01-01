// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import AppKit
@preconcurrency import Translation
import UniformTypeIdentifiers
import VIONCore
import VIONEPGKit
import VIONCaptionKit
import VIONPlayerKit
import VIONDesignSystem
import VIONMacPlayback
@MainActor final class VIONModel:ObservableObject {
    @Published var library=Library()
    @Published var guide=Guide(){didSet{guideIndex=GuideIndex(guide)}}
    var guideIndex=GuideIndex(Guide())
    @Published var clock=Date()
    @Published var preferences=AppPreferences()
    @Published var captionPreferences=CaptionDisplayPreferences()
    var preferencesReadable=true
    var preferencesStore:AppPreferencesStore{.init(url:root.appendingPathComponent("preferences.json"))}
    var playerPrefs:PlayerPreferences{preferences.player}
    var colorScheme:ColorScheme? {switch preferences.appearance{case .system:nil;case .dark:.dark;case .light:.light}}
    @Published var epgLibrary=EPGSourceLibrary()
    @Published var epgRefreshingID:UUID?
    @Published var epgMessage:String?
    var epgCaches:[UUID:Guide]=[:]
    var epgManaged=false
    var epgReadable=true
    var epgStore:EPGSourceLibraryStore { .init(directory:root.appendingPathComponent("EPG",isDirectory:true)) }
    private var schedulerTask:Task<Void,Never>?
    @Published var route="home"
    @Published var sourceID:String?
    @Published var search=""
    @Published var country="";@Published var category=""
    @Published var error:String?
    @Published var working=false
    @Published var refreshingPlaylistID:String?
    @Published var refreshMessage:String?
    @Published var captionEnabled=false
    @Published var captionInstalling=false
    @Published var sourceLanguage="ja-JP";@Published var targetLanguage="ko-KR";@Published var refine=false
    @Published var groupedTranslation=UserDefaults.standard.object(forKey:"vion.groupedTranslation") as? Bool ?? true
    @Published var summary:String?
    let engine=MPVEngine();let captions=AppleCaptionController()
    let root:URL;let profile:LocalProfileStore
    var captionTask:Task<Void,Never>?
    var profileReadable=true
    var guideReadable=true
    var language:String{preferences.language(manual:library.language)}
    var l:L10n{.init(language)}
    init(){
        // A developer/QA bundle uses an isolated profile; only the canonical installed bundle opens the real user library.
        let profileFolder=Bundle.main.bundleIdentifier=="com.michael.vion.native" ? "VIONNative":"VIONNativeQA"
        root=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent(profileFolder,isDirectory:true)
        profile=LocalProfileStore(url:root.appendingPathComponent("library-local.json"),legacyURL:root.appendingPathComponent("library.json"))
        do{library=try profile.load()}catch{profileReadable=false;self.error=l.t("errorProfileRead")}
        do{
            preferences=try preferencesStore.load()
            if let data=preferences.captionDisplayData{captionPreferences=try JSONDecoder().decode(CaptionDisplayPreferences.self,from:data)}
            if let src=preferences.sourceLanguage{sourceLanguage=src}
            if let tgt=preferences.targetLanguage{targetLanguage=tgt}
            if let group=preferences.groupedTranslation{groupedTranslation=group}
            if let correction=preferences.refine{refine=correction}
        }catch{preferencesReadable=false;self.error=l.t("errorProfileRead")}
        do{let guideURL=root.appendingPathComponent("guide.json");if FileManager.default.fileExists(atPath:guideURL.path){guide=try JSONDecoder().decode(Guide.self,from:BoundedData.read(guideURL,limit:128*1024*1024))}}catch{guideReadable=false;self.error=l.t("errorGuideRead")}
        do {
            epgManaged=FileManager.default.fileExists(atPath:epgStore.directory.appendingPathComponent("epg-sources.json").path)
            epgLibrary=try epgStore.load()
            if epgManaged {
                for entry in epgLibrary.sources{if let cache=try epgStore.loadGuide(for:entry){epgCaches[entry.id]=cache}}
                guide=try epgLibrary.combine(caches:epgCaches)
            }
        }catch{epgReadable=false;self.error=l.t("epgSourceReadFailed")}
        engine.setVolume(library.volume);engine.setDecoder(library.decoder);engine.reconnect=library.reconnect;applyPlayerPreferences()
        engine.onPlaying={[weak self] ch in guard let self else{return};self.library.changeChannel(ch.id){$0.watched=Date()};self.applyChannelTracks(ch.id);self.save();if self.captionEnabled && !self.captions.running{self.startCaptions()}}
        if profileReadable && library.channels.contains(where:{$0.needsCredentials && $0.url.isEmpty}) {
            Task { await recoverEndpoints() }
        }
        schedulerTask=Task{[weak self] in
            try? await Task.sleep(for:.seconds(3))
            var launch=true
            while !Task.isCancelled {
                if let self {
                    self.clock=Date()
                    if !self.working{
                        let eligible=self.library.playlists.filter{PlaylistRefresh.canRefresh($0)}.map(\.id)
                        let due=self.preferences.playlistRefresh.dueIDs(eligible,at:self.clock,onLaunch:launch)
                        launch=false
                        if self.preferencesReadable && self.profileReadable && !due.isEmpty{self.refreshPlaylists(onlyIDs:due)}
                        else if self.epgReadable,let entry=self.epgLibrary.sources.first(where:{$0.configuration.isDue(at:self.clock)}){self.refreshEPG(ids:[entry.id])}
                    }
                }
                try? await Task.sleep(for:.seconds(45))
            }
        }
    }
    func recoverEndpoints() async {
        guard !working else{return};working=true;defer{working=false}
        let sources=library.playlists.filter{$0.channels.contains(where:{$0.needsCredentials && $0.url.isEmpty})}
        for source in sources {
            do {
                let incoming:Playlist
                if source.kind=="remote",let url=URL(string:source.location),!PlaylistParser.address(source.location,webOnly:true).isEmpty {
                    let (bytes,base)=try await LimitedDownload(limit:PlaylistParser.limit).fetch(url)
                    incoming=try await Task.detached{try PlaylistParser.parse(bytes,name:source.name,base:base)}.value
                } else if source.kind=="local",!source.location.isEmpty {
                    let file=URL(fileURLWithPath:source.location)
                    incoming=try await Task.detached{try PlaylistParser.parse(BoundedData.read(file,limit:PlaylistParser.limit),name:source.name)}.value
                } else {continue}
                library.restoreMissingEndpoints(from:incoming,id:source.id)
            } catch {continue}
        }
        save()
        if library.channels.contains(where:{$0.needsCredentials && $0.url.isEmpty}){error=l.t("oldEndpointMissing")}
    }
    func save(){guard profileReadable else{return};do{try profile.save(library)}catch{self.error=l.t("errorProfileSave")}}
    func saveGuide(){guard guideReadable else{return};do{try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]);let u=root.appendingPathComponent("guide.json");try JSONEncoder().encode(guide).write(to:u,options:.atomic);try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:u.path)}catch{self.error=l.t("errorGuideSave")}}
    func add(_ playlist:Playlist){
        if !playlist.location.isEmpty,let existing=library.playlists.first(where:{$0.kind==playlist.kind && $0.location==playlist.location}){
            sourceID=existing.id;route="all";refreshMessage=l.t("playlistDuplicate");return
        }
        library.playlists.append(playlist);sourceID=playlist.id;route="all";save()
    }
    func importFile(_ url:URL,epg:Bool,epgID:UUID?=nil){
        guard !working else{return}
        if epg{do{let source=try EPGSource.file(url);registerEPG(source,name:url.deletingPathExtension().lastPathComponent,id:epgID)}catch{self.error=l.t("errorFileImport")};return}
        let scope=url.startAccessingSecurityScopedResource()
        working=true
        Task {
            defer{if scope{url.stopAccessingSecurityScopedResource()};working=false}
            do {
                let name=url.deletingPathExtension().lastPathComponent
                var p=try await Task.detached{try PlaylistParser.parse(BoundedData.read(url,limit:PlaylistParser.limit),name:name)}.value;p.location=url.path;add(p)
            }catch{self.error=l.t("errorFileImport")}
        }
    }
    func importURL(_ value:String,name:String,epg:Bool,direct:Bool,epgID:UUID?=nil){
        guard !working else{return}
        if epg{do{let source=try EPGSource.remote(value);registerEPG(source,name:name.isEmpty ? (URL(string:value)?.host ?? "EPG"):name,id:epgID)}catch{self.error=l.t("errorInvalidURL")};return}
        if direct{do{add(try PlaylistParser.direct(name:name.isEmpty ? l.t("stream"):name,url:value))}catch{self.error=l.t("errorInvalidStream")};return}
        guard let u=URL(string:value),!PlaylistParser.address(value,webOnly:true).isEmpty else{error=l.t("errorInvalidURL");return}
        working=true;Task{defer{working=false};do{
            let (data,base)=try await LimitedDownload(limit:epg ? 30_000_000:PlaylistParser.limit).fetch(u)
            let title=name.isEmpty ? (u.host ?? "Playlist"):name;var p=try await Task.detached{try PlaylistParser.parse(data,name:title,base:base)}.value;p.location=value;add(p)
        }catch{self.error=l.t("errorSourceLoad")}}
    }
    func registerEPG(_ source:EPGSource,name:String,id:UUID?=nil){
        guard !working,epgReadable else{return}
        if id==nil,let existing=epgLibrary.sources.first(where:{$0.configuration.source==source}){refreshEPG(ids:[existing.id]);return}
        if id==nil && epgLibrary.sources.count>=EPGSourceLibrary.maxSources{error=l.t("epgSourceSaveFailed");return}
        working=true;epgMessage=nil
        Task {
            defer{working=false;epgRefreshingID=nil}
            do{
                let latest=try await Task.detached{try await EPGRefresh.fetch(source)}.value
                var proposed=epgLibrary
                if !epgManaged{proposed.mapping.merge(guide.mapping){old,_ in old}}
                let entryID:UUID
                if let id,let index=proposed.sources.firstIndex(where:{$0.id==id}){
                    proposed.sources[index].configuration.setSource(source)
                    proposed.sources[index].name=name
                    proposed.sources[index].configuration.recordSuccess()
                    entryID=id
                }else{
                    var config=EPGRefreshConfiguration(source:source,autoEnabled:true)
                    config.recordSuccess()
                    let entry=EPGSourceEntry(name:name,configuration:config)
                    proposed.sources.append(entry);entryID=entry.id
                }
                var caches=epgCaches
                caches[entryID]=latest
                let merged=try await Task.detached{[proposed,caches] in try proposed.combine(caches:caches)}.value
                proposed=try epgStore.commitRefresh(latest,for:entryID,updating:proposed)
                epgLibrary=proposed;epgCaches=caches;guide=merged;epgManaged=true;epgMessage=l.t("epgRefreshDone")
            }catch{epgMessage=l.t("epgRefreshFailed")}
        }
    }
    func refreshEPG(ids:[UUID]?=nil){
        guard !working,epgReadable else{return}
        let selected=epgLibrary.sources.filter{ids==nil || ids!.contains($0.id)}
        guard !selected.isEmpty else{return}
        working=true;epgMessage=nil
        Task{
            defer{working=false;epgRefreshingID=nil}
            var failed=0,success=0
            for entry in selected {
                guard let source=entry.configuration.source else{continue}
                epgRefreshingID=entry.id
                do{
                    let raw=try await Task.detached{try await EPGRefresh.fetch(source)}.value
                    guard let index=epgLibrary.sources.firstIndex(where:{$0.id==entry.id && $0.configuration.source==source}) else{continue}
                    var proposed=epgLibrary;var caches=epgCaches;caches[entry.id]=raw;proposed.sources[index].configuration.recordSuccess()
                    let merged=try await Task.detached{[proposed,caches] in try proposed.combine(caches:caches)}.value
                    proposed=try epgStore.commitRefresh(raw,for:entry.id,updating:proposed)
                    epgLibrary=proposed;epgCaches=caches;guide=merged;success+=1
                }catch{
                    failed+=1
                    if let i=epgLibrary.sources.firstIndex(where:{$0.id==entry.id}){var proposed=epgLibrary;proposed.sources[i].configuration.recordFailure();do{try epgStore.save(proposed);epgLibrary=proposed}catch{epgReadable=false}}
                }
            }
            epgMessage=l.t("epgRefreshDone")+" "+String(success)+"/"+String(selected.count)+(failed>0 ? " · "+l.t("epgRefreshFailed"):"")
        }
    }
    func changeEPG(_ id:UUID,change:(inout EPGSourceEntry)->Void){
        guard !working,epgReadable,let i=epgLibrary.sources.firstIndex(where:{$0.id==id}) else{return}
        var proposed=epgLibrary;change(&proposed.sources[i])
        do{let merged=try proposed.combine(caches:epgCaches);try epgStore.save(proposed);epgLibrary=proposed;guide=merged}catch{self.error=l.t("epgSourceSaveFailed")}
    }
    func deleteEPG(_ id:UUID){
        guard !working,epgReadable else{return}
        var proposed=epgLibrary;proposed.sources.removeAll{$0.id==id}
        do{let merged=try proposed.combine(caches:epgCaches);try epgStore.save(proposed);epgLibrary=proposed;epgCaches[id]=nil;guide=merged;epgManaged=true}catch{self.error=l.t("epgSourceSaveFailed")}
    }
    func mapEPG(channelID:String,station:String){
        if epgManaged{
            guard !working,epgReadable else{return}
            var proposed=epgLibrary
            if station.isEmpty{proposed.mapping.removeValue(forKey:channelID)}else{proposed.mapping[channelID]=station}
            do{try epgStore.save(proposed);epgLibrary=proposed;guide.mapping=proposed.mapping}catch{self.error=l.t("epgSourceSaveFailed")}
        }else{if station.isEmpty{guide.mapping.removeValue(forKey:channelID)}else{guide.mapping[channelID]=station};saveGuide()}
    }
    func refreshPlaylists(id:String?=nil,replacementURL:String?=nil,onlyIDs:[String]?=nil){
        guard !working,profileReadable else{return}
        let selected=library.playlists.filter{p in (id==nil || p.id==id) && (onlyIDs==nil || onlyIDs!.contains(p.id)) && (PlaylistRefresh.canRefresh(p) || (replacementURL != nil && p.kind=="remote"))}
        guard !selected.isEmpty else{return}
        working=true;refreshMessage=nil
        Task {
            defer{working=false;refreshingPlaylistID=nil}
            var success=0,failed=0,added=0,removed=0,skipped=0,changed=0,duplicates=0,backedUp=false
            for original in selected {
                refreshingPlaylistID=original.id
                preferences.playlistRefresh.recordAttempt(id:original.id);savePreferences()
                do {
                    var request=original
                    if let replacementURL{
                        guard selected.count==1,original.kind=="remote",!PlaylistParser.address(replacementURL,webOnly:true).isEmpty else{throw VIONError.denied}
                        guard !library.playlists.contains(where:{$0.id != original.id && $0.kind=="remote" && PlaylistParser.address($0.location,webOnly:true)==PlaylistParser.address(replacementURL,webOnly:true)}) else{throw VIONError.invalid("Duplicate source")}
                        request.location=replacementURL
                    }
                    let source=request
                    let incoming=try await Task.detached{try await PlaylistRefresh.fetch(source)}.value
                    guard let current=library.playlists.first(where:{$0.id==original.id}),current.location==original.location,current.kind==original.kind else{throw VIONError.unavailable}
                    var candidate=library
                    let result=try candidate.replacePlaylist(incoming,id:original.id)
                    if replacementURL != nil,let i=candidate.playlists.firstIndex(where:{$0.id==original.id}){candidate.playlists[i].location=request.location}
                    if !backedUp{
                        let existing=profile.url
                        if FileManager.default.fileExists(atPath:existing.path){
                            let backup=root.appendingPathComponent("library-before-refresh-"+UUID().uuidString+".json")
                            try FileManager.default.copyItem(at:existing,to:backup)
                            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:backup.path)
                        }
                        backedUp=true
                    }
                    try profile.save(candidate)
                    library=candidate;success+=1;added+=result.added;removed+=result.removed;skipped+=result.skipped;changed+=result.changed;duplicates+=result.duplicates
                    preferences.playlistRefresh.recordSuccess(id:original.id,added:result.added,removed:result.removed,retained:result.retained,skipped:result.skipped,changed:result.changed,duplicates:result.duplicates);savePreferences()
                }catch{
                    failed+=1;preferences.playlistRefresh.recordFailure(id:original.id);savePreferences()
                    // Do not log source/stream URLs or credentials; existing library is retained.
                }
            }
            refreshMessage=l.t("playlistRefreshResult")+" "+String(success)+"/"+String(selected.count)+" · +"+String(added)+" −"+String(removed)+" · "+l.t("playlistChanged")+" "+String(changed)+(duplicates>0 ? " · "+l.t("playlistDuplicates")+" "+String(duplicates):"")+(skipped>0 ? " · "+l.t("playlistSkipped")+" "+String(skipped):"")+(failed>0 ? " · "+l.t("playlistRefreshFailure")+" "+String(failed):"")
        }
    }
    func importLegacy(){
        guard !working else{return}
        let u=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("VION/VION/library.sqlite3")
        working=true;Task{defer{working=false};do{
            let snapshot=try await Task.detached{try LegacyImport.read(u)}.value
            guard library.playlists.isEmpty else{self.error=l.t("errorLegacyNotEmpty");return}
            library=snapshot.library;guide=Guide(legacy:snapshot);save();saveGuide()
        }catch{self.error=l.t("errorLegacyUnsupported")}}
    }
    func play(_ channel:Channel){
        guard !channel.url.isEmpty else{error=l.t("errorNoPlayableURL");return}
        let selection=library.channels.first(where:{$0.id==channel.id})?.playbackSelection
        engine.setAspectRatio(PlaybackAspectRatio(rawValue:selection?.aspect ?? preferences.player.aspectRatio) ?? .original)
        engine.setVideoZoom(selection?.zoom ?? preferences.player.zoom)
        let active=captions.running || captionEnabled
        captionTask?.cancel()
        if active{captionTask=Task{await captions.stop();guard !Task.isCancelled else{return};engine.load(channel);route="live"}}
        else {engine.load(channel);route="live"}
    }
    func startCaptions(){captionTask?.cancel();captionTask=Task{await captions.start(source:sourceLanguage,target:targetLanguage,correct:refine,grouped:groupedTranslation)}}
    func installCaptionModel(){
        guard !captionInstalling else{return};captionInstalling=true
        let locale=sourceLanguage
        Task{defer{captionInstalling=false};do{try await AppleCaptionController.installSpeech(locale:locale);if captionEnabled && sourceLanguage==locale && engine.channel != nil{startCaptions()}}catch{self.error=l.t("errorSpeechAssets")}}
    }
    func toggleCaptions(){captionEnabled.toggle();if captionEnabled,engine.channel != nil{startCaptions()}else{captionTask?.cancel();Task{await captions.stop()}}}
    func favorite(_ c:Channel){library.changeChannel(c.id){$0.favorite.toggle()};save()}
    var filtered:[Channel]{library.filtered(search:search,country:country.isEmpty ? nil:country,category:category.isEmpty ? nil:category,playlistID:route=="all" ? sourceID:nil,favoritesOnly:route=="favorites",recentOnly:route=="recent")}
    func now(_ c:Channel)->Programme?{guideIndex.current(c,at:clock)}
    func next(_ c:Channel)->Programme?{guideIndex.next(c,at:clock)}
    func schedule(_ c:Channel,from:Date,to:Date)->[Programme]{guideIndex.schedule(c,from:from,to:to)}
    func savePreferences(){
        guard preferencesReadable else{return}
        do{
            var copy=preferences;copy.captionDisplayData=try JSONEncoder().encode(captionPreferences.normalized)
            copy.sourceLanguage=sourceLanguage;copy.targetLanguage=targetLanguage;copy.groupedTranslation=groupedTranslation;copy.refine=refine
            if copy != preferences{preferences=copy}
            try preferencesStore.save(copy)
        }catch{self.error=l.t("errorProfileSave")}
    }
    func applyPlayerPreferences(){
        let p=preferences.player
        let channelSelection=engine.channel.flatMap{channel in library.channels.first(where:{$0.id==channel.id})?.playbackSelection}
        engine.setAspectRatio(PlaybackAspectRatio(rawValue:channelSelection?.aspect ?? p.aspectRatio) ?? .original)
        engine.setVideoZoom(channelSelection?.zoom ?? p.zoom);engine.setAudioDelay(p.audioDelay);engine.setSubtitleDelay(p.subtitleDelay)
        engine.setDeinterlace(PlaybackDeinterlace(rawValue:p.deinterlace) ?? .off);engine.setMute(p.muted)
        engine.setRetryLimit(p.maxReconnectAttempts);engine.setNetworkTimeout(p.networkTimeout);engine.setStallTimeout(p.stallTimeout)
    }
    func nextChannel(_ direction:Int){
        let rows=filtered
        guard !rows.isEmpty else{return}
        let current=engine.channel.flatMap{c in rows.firstIndex(where:{$0.id==c.id})} ?? (direction>0 ? -1:0)
        let index=(current+direction+rows.count)%rows.count
        play(rows[index])
    }
    func applyChannelTracks(_ id:String){
        guard let selection=library.channels.first(where:{$0.id==id})?.playbackSelection else{return}
        if let mode=selection.audio{applyTrack(mode,subtitle:false)}
        if let mode=selection.subtitle{applyTrack(mode,subtitle:true)}
    }
    private func applyTrack(_ mode:String,subtitle:Bool){
        if mode=="auto"{if subtitle{engine.selectSubtitleAutomatic()}else{engine.selectAudioAutomatic()}}
        else if mode=="off"{if subtitle{engine.selectSubtitleTrack(nil)}else{engine.selectAudioTrack(nil)}}
        else if mode.hasPrefix("id:"),let id=Int64(mode.dropFirst(3)){if subtitle{engine.selectSubtitleTrack(id)}else{engine.selectAudioTrack(id)}}
    }
    func selectTrack(_ mode:String,subtitle:Bool){
        applyTrack(mode,subtitle:subtitle)
        if let id=engine.channel?.id{library.changeChannel(id){c in var v=c.playbackSelection ?? .init();if subtitle{v.subtitle=mode}else{v.audio=mode};c.playbackSelection=v};save()}
    }
    func setChannelAspect(_ value:PlaybackAspectRatio){
        engine.setAspectRatio(value)
        if let id=engine.channel?.id{library.changeChannel(id){c in var v=c.playbackSelection ?? .init();v.aspect=value.rawValue;c.playbackSelection=v};save()}else{preferences.player.aspectRatio=value.rawValue;savePreferences()}
    }
    func setChannelZoom(_ value:Double){
        engine.setVideoZoom(value)
        if let id=engine.channel?.id{library.changeChannel(id){c in var v=c.playbackSelection ?? .init();v.zoom=value;c.playbackSelection=v};save()}else{preferences.player.zoom=value;savePreferences()}
    }
    func toggleMute(){engine.toggleMute();preferences.player.muted=engine.muted;savePreferences()}
    func addExternalSubtitle(){
        let panel=NSOpenPanel();panel.canChooseDirectories=false;panel.canChooseFiles=true;panel.allowsMultipleSelection=false
        panel.allowedContentTypes=["srt","vtt","ass","ssa","ttml"].compactMap{UTType(filenameExtension:$0)}
        if panel.runModal() == .OK,let url=panel.url,!engine.addExternalSubtitle(url){error=l.t("externalSubtitleFailed")}
    }
    func playbackFailure(_ reason:String)->String{
        if reason.hasPrefix("HTTP "){return reason}
        switch reason{
        case "No playable source":return l.t("errorNoPlayableURL")
        case "Unable to load stream","libmpv initialization failed":return l.t("errorSourceLoad")
        case "Live stream ended":return l.t("reasonEndOfStream")
        case "Stream stalled","Video frames stalled":return l.t("stalled")
        case "Network restored":return l.t("networkRestored")
        case "Playback interrupted":return l.t("recoveryReason")
        default:return l.t("recoveryFailed")
        }
    }
    func shutdown()async{
        schedulerTask?.cancel();captionTask?.cancel();await captions.stop();engine.shutdown()
    }
}
@MainActor final class VIONApplicationDelegate:NSObject,NSApplicationDelegate {
    weak var model:VIONModel?
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        guard let model else{return .terminateNow}
        Task{await model.shutdown();sender.reply(toApplicationShouldTerminate:true)}
        return .terminateLater
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        if let url=Bundle.main.url(forResource:"VION",withExtension:"icns"),let icon=NSImage(contentsOf:url){NSApplication.shared.applicationIconImage=icon}
    }
}
@main struct VIONApp:App {
    @NSApplicationDelegateAdaptor(VIONApplicationDelegate.self) private var appDelegate
    @StateObject private var model=VIONModel()
    var body:some Scene{
        Window("VION · Watch beyond.",id:"main"){RootView(m:model,engine:model.engine,captions:model.captions).frame(minWidth:980,minHeight:650).preferredColorScheme(model.colorScheme).onAppear{appDelegate.model=model}}
        .defaultSize(width:1440,height:850)
    }
}
@MainActor private final class RootViewState: ObservableObject {
    @Published var left: Bool = true
    @Published var right: Bool = true
    @Published var showGuide: Bool = false
    @Published var importFile: Bool = false
    @Published var importEPG: Bool = false
    @Published var urlSheet: Bool = false
    @Published var direct: Bool = false
    @Published var url: String = ""
    @Published var name: String = ""
    @Published var renameID: String? = nil
    @Published var renameName: String = ""
    @Published var deleteID: String? = nil
    @Published var epgEditID:UUID?
    @Published var epgDeleteID:UUID?
    @Published var epgChannelID:String?
    @Published var epgDayOffset=0
    @Published var editSourceID: String? = nil
    @Published var editSourceURL: String = ""
    @Published var renameChannelID:String?
    @Published var renameChannelValue=""
    @Published var headerChannelID: String? = nil
    @Published var headerUA = ""
    @Published var headerReferer = ""
    @Published var headerOrigin = ""
    @Published var translationConfig:TranslationSession.Configuration?
    @Published var preparingTranslation=false
    @Published var translationSetupStatus="setup_idle"
    @Published var translationElapsed=0
    var translationSetupToken=UUID()
    var translationSetupTask:Task<Void,Never>?
    var translationSetupTimer:Task<Void,Never>?
    func beginTranslationSetup()->UUID{
        translationSetupTask?.cancel();translationSetupTimer?.cancel()
        let token=UUID();translationSetupToken=token;preparingTranslation=true;translationSetupStatus="setup_checking";translationElapsed=0
        translationSetupTimer=Task{[weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for:.seconds(1));guard !Task.isCancelled,let self,self.translationSetupToken==token else{return};self.translationElapsed+=1
                if self.translationElapsed>=90 && self.translationSetupStatus=="setup_system"{self.translationSetupStatus="setup_wait_long"}
            }
        };return token
    }
    func finishTranslationSetup(_ token:UUID,status:String){
        guard token==translationSetupToken else{return};translationSetupTimer?.cancel();translationSetupTimer=nil;preparingTranslation=false;translationConfig=nil;translationSetupStatus=status
    }
    func cancelTranslationSetup(){translationSetupToken=UUID();translationSetupTask?.cancel();translationSetupTimer?.cancel();translationSetupTimer=nil;preparingTranslation=false;translationConfig=nil;translationSetupStatus="setup_cancelled"}

    @Published var playerFullscreen=false
    @Published var fullscreenControls=false
    var enteredNativeFullscreen=false
    var hideTask:Task<Void,Never>?
    weak var playerWindow:NSWindow?
    func revealFullscreenControls(){
        guard playerFullscreen else{return};fullscreenControls=true;hideTask?.cancel()
        hideTask=Task{[weak self] in try? await Task.sleep(for:.seconds(3));guard !Task.isCancelled else{return};self?.fullscreenControls=false}
    }
    func clearFullscreen(){hideTask?.cancel();hideTask=nil;fullscreenControls=false;playerFullscreen=false;enteredNativeFullscreen=false;playerWindow=nil}

}
struct RootView:View {
    @ObservedObject var m:VIONModel;@ObservedObject var engine:MPVEngine;@ObservedObject var captions:AppleCaptionController
    @StateObject private var ui = RootViewState()
    @StateObject private var updater = UpdateSettingsModel()
    private var left: Bool { get { ui.left } nonmutating set { ui.left = newValue } }
    private var right: Bool { get { ui.right } nonmutating set { ui.right = newValue } }
    private var showGuide: Bool { get { ui.showGuide } nonmutating set { ui.showGuide = newValue } }
    private var importFile: Bool { get { ui.importFile } nonmutating set { ui.importFile = newValue } }
    private var importEPG: Bool { get { ui.importEPG } nonmutating set { ui.importEPG = newValue } }
    private var urlSheet: Bool { get { ui.urlSheet } nonmutating set { ui.urlSheet = newValue } }
    private var direct: Bool { get { ui.direct } nonmutating set { ui.direct = newValue } }
    private var url: String { get { ui.url } nonmutating set { ui.url = newValue } }
    private var name: String { get { ui.name } nonmutating set { ui.name = newValue } }
    private var renameID: String? { get { ui.renameID } nonmutating set { ui.renameID = newValue } }
    private var renameName: String { get { ui.renameName } nonmutating set { ui.renameName = newValue } }
    private var deleteID: String? { get { ui.deleteID } nonmutating set { ui.deleteID = newValue } }
    private func editHeaders(_ c: Channel) {
        let current=c.manualHeaders ?? c.headers;ui.headerUA=current["User-Agent"] ?? "";ui.headerReferer=current["Referer"] ?? "";ui.headerOrigin=current["Origin"] ?? "";ui.headerChannelID=c.id
    }
    private func saveHeaders() {
        guard let id=ui.headerChannelID else{return}
        let entered=["User-Agent":ui.headerUA,"Referer":ui.headerReferer,"Origin":ui.headerOrigin].filter{ !$0.value.isEmpty }
        let safe=PlaylistParser.safeHeaders(entered)
        guard safe.count==entered.count else{m.error=l.t("headerInvalid");return}
        m.library.changeChannel(id){$0.headers=safe;$0.manualHeaders=safe;$0.manualHeadersPendingApproval=nil};m.save();ui.headerChannelID=nil
    }
    private func togglePlayerFullscreen(){
        if ui.playerFullscreen {
            let window=ui.playerWindow,entered=ui.enteredNativeFullscreen
            ui.clearFullscreen();if entered,let window,window.styleMask.contains(.fullScreen){window.toggleFullScreen(nil)}
        } else {
            guard engine.channel != nil,let window=NSApp.keyWindow else{return}
            m.route="live";ui.playerWindow=window;ui.enteredNativeFullscreen = !window.styleMask.contains(.fullScreen)
            ui.playerFullscreen=true;ui.revealFullscreenControls()
            if ui.enteredNativeFullscreen {window.toggleFullScreen(nil)}
        }
    }
    private var captionIconColor:Color{
        if !m.captionEnabled{return VIONTheme.text}
        return captions.runtimeState == .recognized ? VIONTheme.normal : .orange
    }
    private var captionStatusBadge:some View{
        HStack(spacing:8){
            if m.captionInstalling{ProgressView().controlSize(.small);Text(l.t("assetDownloading"))}
            else{
                Image(systemName:captions.runtimeState == .recognized ? "checkmark.circle.fill":"captions.bubble")
                Text(l.t("cap_"+captions.runtimeState.rawValue)).font(.caption)
                if captions.runtimeState == .missingSpeechModel{Button(l.t("downloadSpeech")){m.installCaptionModel()}.buttonStyle(.borderedProminent).controlSize(.small)}
            }
        }.padding(8).background(.black.opacity(0.8),in:RoundedRectangle(cornerRadius:8))
    }
    private func prepareTranslationModel(){
        guard !ui.preparingTranslation,m.sourceLanguage != m.targetLanguage else{return}
        let token=ui.beginTranslationSetup(),source=m.sourceLanguage,target=m.targetLanguage
        let sample=source.hasPrefix("ja") ? "こんにちは。" : source.hasPrefix("ko") ? "안녕하세요." : "Hello."
        ui.translationSetupTask=Task{
            do{let translated=try await AppleCaptionTranslator().translate(sample,source:source,target:target)
                guard !Task.isCancelled,ui.translationSetupToken==token else{return}
                guard !translated.isEmpty else{throw AppleCaptionError.noTranslation}
                ui.finishTranslationSetup(token,status:"setup_ready");if m.captionEnabled && engine.channel != nil{m.startCaptions()}
            }catch{
                guard !Task.isCancelled,ui.translationSetupToken==token else{return}
                ui.translationSetupStatus="setup_system"
                ui.translationConfig=TranslationSession.Configuration(source:Locale.Language(identifier:source),target:Locale.Language(identifier:target))
            }
        }
    }
    private var translationSetupRow:some View{
        VStack(alignment:.leading,spacing:6){
            HStack(spacing:10){
                if ui.preparingTranslation{ProgressView().controlSize(.small)}
                Text(l.t(ui.translationSetupStatus)).foregroundStyle(ui.translationSetupStatus=="setup_ready" ? VIONTheme.normal:VIONTheme.muted)
                if ui.preparingTranslation{Text("\(ui.translationElapsed)s").monospacedDigit().foregroundStyle(VIONTheme.muted);Button(l.t("cancel")){ui.cancelTranslationSetup()}.controlSize(.small)}
            }
            if ui.preparingTranslation && ui.translationConfig != nil{Text(l.t("setup_system_detail")).font(.caption).foregroundStyle(VIONTheme.muted)}
        }
    }
    private var l:L10n{m.l}
    var body:some View{
        HStack(spacing:0){
            if left && !ui.playerFullscreen {sidebar.frame(width:208)}
            VStack(spacing:0){
                if !ui.playerFullscreen{topbar}
                content.frame(maxWidth:.infinity,maxHeight:.infinity)
                    .overlay(alignment:.bottom){if ui.playerFullscreen && ui.fullscreenControls {controls.padding(12)}}
                if !ui.playerFullscreen{controls.padding(.horizontal,14).padding(.bottom,12)}
            }
            if right && !ui.playerFullscreen {rightPanel.frame(minWidth:245,idealWidth:275,maxWidth:305).padding(.trailing,12).padding(.vertical,12)}
        }.background(VIONTheme.background).foregroundStyle(VIONTheme.text)
        .environment(\.locale,Locale(identifier:m.language))
        .onChange(of:m.language){_,_ in m.refreshMessage=nil;m.epgMessage=nil}
        .task{while !Task.isCancelled{updater.autoCheck();do{try await Task.sleep(for:.seconds(3600))}catch{break}}}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didExitFullScreenNotification)){note in
            if ui.playerFullscreen,let window=note.object as? NSWindow,window === ui.playerWindow {ui.clearFullscreen()}
        }
        .onExitCommand{if ui.playerFullscreen{togglePlayerFullscreen()}}
        .onContinuousHover{phase in if case .active=phase,ui.playerFullscreen{ui.revealFullscreenControls()}}
        .animation(.easeInOut(duration:0.18),value:left).animation(.easeInOut(duration:0.18),value:right)
        .translationTask(ui.translationConfig){session in
            let token=await MainActor.run{ui.translationSetupToken}
            do{
                try await session.prepareTranslation()
                guard !Task.isCancelled else{return}
                await MainActor.run{guard ui.translationSetupToken==token else{return};ui.finishTranslationSetup(token,status:"setup_ready");if m.captionEnabled && engine.channel != nil{m.startCaptions()}}
            }catch{
                guard !Task.isCancelled else{return}
                await MainActor.run{guard ui.translationSetupToken==token else{return};ui.finishTranslationSetup(token,status:"setup_failed");m.error=l.t("translationPreparationFailed")}
            }
        }
        .onChange(of:m.sourceLanguage){_,_ in if ui.preparingTranslation{ui.cancelTranslationSetup()};ui.translationSetupStatus="setup_idle";if m.captionEnabled && engine.channel != nil{m.startCaptions()};m.savePreferences()}
        .onChange(of:m.targetLanguage){_,_ in if ui.preparingTranslation{ui.cancelTranslationSetup()};ui.translationSetupStatus="setup_idle";if m.captionEnabled && engine.channel != nil{m.startCaptions()};m.savePreferences()}
        .onChange(of:m.groupedTranslation){_,v in UserDefaults.standard.set(v,forKey:"vion.groupedTranslation");if m.captionEnabled && engine.channel != nil{m.startCaptions()};m.savePreferences()}
        .onChange(of:m.refine){_,_ in if m.captionEnabled && engine.channel != nil{m.startCaptions()};m.savePreferences()}
        .onChange(of:m.captionPreferences){_,_ in m.savePreferences()}
        .onChange(of:m.preferences){old,new in if old.player != new.player{m.applyPlayerPreferences()};m.savePreferences()}
        .fileImporter(isPresented:$ui.importFile,allowedContentTypes:[.data,.xml,.plainText,.json]){result in if case .success(let url)=result{m.importFile(url,epg:importEPG,epgID:ui.epgEditID);ui.epgEditID=nil}}
        .sheet(isPresented:$ui.urlSheet){VStack(alignment:.leading,spacing:16){Text(importEPG ? l.t("epgURL"):l.t("addURL")).font(.title2.bold());TextField(l.t("name"),text:$ui.name);TextField(l.t("url"),text:$ui.url);if !importEPG{Toggle(l.t("direct"),isOn:$ui.direct)};HStack{Spacer();Button(l.t("cancel")){urlSheet=false;ui.epgEditID=nil};Button(l.t("save")){m.importURL(url,name:name,epg:importEPG,direct:direct,epgID:ui.epgEditID);ui.epgEditID=nil;urlSheet=false;url="";name="";direct=false}.buttonStyle(.borderedProminent)}}.padding(28).frame(width:450)}
        .sheet(isPresented:Binding(get:{ui.headerChannelID != nil},set:{if !$0{ui.headerChannelID=nil}})) {
            VStack(alignment:.leading,spacing:14) {
                Text(l.t("headerSettings")).font(.title2.bold())
                Text(l.t("headerHelp")).foregroundStyle(VIONTheme.muted)
                if m.library.channels.first(where:{$0.id==ui.headerChannelID})?.manualHeadersPendingApproval==true{Text(l.t("headerHostChanged")).foregroundStyle(.orange)}
                TextField("User-Agent",text:$ui.headerUA)
                TextField("Referer",text:$ui.headerReferer)
                TextField("Origin",text:$ui.headerOrigin)
                HStack {
                    Button(l.t("providerHeaders")){if let id=ui.headerChannelID{m.library.changeChannel(id){c in if let provider=c.providerHeaders{c.headers=provider;c.manualHeaders=nil;c.manualHeadersPendingApproval=nil}};m.save()};ui.headerChannelID=nil}.disabled(m.library.channels.first(where:{$0.id==ui.headerChannelID})?.providerHeaders==nil)
                    Spacer(); Button(l.t("cancel")){ui.headerChannelID=nil};Button(l.t("save")){saveHeaders()}.buttonStyle(.borderedProminent)
                }
            }.padding(26).frame(width:480)
        }
        .sheet(isPresented:Binding(get:{ui.editSourceID != nil},set:{if !$0{ui.editSourceID=nil}})){
            VStack(alignment:.leading,spacing:12){
                Text(l.t("editPlaylistURL")).font(.title2.bold())
                Text(l.t("editPlaylistURLHelp")).foregroundStyle(VIONTheme.muted)
                TextField(l.t("url"),text:$ui.editSourceURL)
                HStack{Spacer();Button(l.t("cancel")){ui.editSourceID=nil};Button(l.t("save")){if let id=ui.editSourceID{m.refreshPlaylists(id:id,replacementURL:ui.editSourceURL)};ui.editSourceID=nil}.buttonStyle(.borderedProminent).disabled(PlaylistParser.address(ui.editSourceURL,webOnly:true).isEmpty || m.working)}
            }.padding(24).frame(width:470)
        }
        .alert("VION",isPresented:Binding(get:{m.error != nil},set:{if !$0{m.error=nil}})){Button(l.t("ok")){m.error=nil}} message:{Text(m.error ?? "")}
        .alert(l.t("renameChannel"),isPresented:Binding(get:{ui.renameChannelID != nil},set:{if !$0{ui.renameChannelID=nil}})){
            TextField(l.t("name"),text:$ui.renameChannelValue)
            Button(l.t("save")){if let id=ui.renameChannelID{let name=ui.renameChannelValue.trimmingCharacters(in:.whitespacesAndNewlines);if !name.isEmpty{m.library.changeChannel(id){c in if c.providerName==nil{c.providerName=c.name};c.customName=name;c.name=name};m.save()}};ui.renameChannelID=nil}
            Button(l.t("restoreChannelName")){if let id=ui.renameChannelID{m.library.changeChannel(id){c in if let provider=c.providerName{c.name=provider;c.customName=nil}};m.save()};ui.renameChannelID=nil}
            Button(l.t("cancel"),role:.cancel){ui.renameChannelID=nil}
        }
        .alert(l.t("rename"),isPresented:Binding(get:{renameID != nil},set:{if !$0{renameID=nil}})){TextField(l.t("name"),text:$ui.renameName);Button(l.t("save")){if let id=renameID,let i=m.library.playlists.firstIndex(where:{$0.id==id}),!renameName.isEmpty{m.library.playlists[i].name=renameName;m.save()};renameID=nil};Button(l.t("cancel"),role:.cancel){renameID=nil}}
        .confirmationDialog(l.t("epgDeleteSource"),isPresented:Binding(get:{ui.epgDeleteID != nil},set:{if !$0{ui.epgDeleteID=nil}})){
            Button(l.t("remove"),role:.destructive){if let id=ui.epgDeleteID{m.deleteEPG(id)};ui.epgDeleteID=nil}
            Button(l.t("cancel"),role:.cancel){ui.epgDeleteID=nil}
        }
        .confirmationDialog(l.t("remove"),isPresented:Binding(get:{deleteID != nil},set:{if !$0{deleteID=nil}})){Button(l.t("remove"),role:.destructive){if let id=deleteID{m.library.playlists.removeAll{$0.id==id};if m.sourceID==id{m.sourceID=nil};m.save()};deleteID=nil};Button(l.t("cancel"),role:.cancel){deleteID=nil}}
    }
    private func nav(_ key:String,_ icon:String)->some View{
        Button{m.route=key;m.sourceID=nil}label:{HStack{Image(systemName:icon).frame(width:22);Text(l.t(key));Spacer()}.padding(10).background(m.route==key && m.sourceID==nil ? VIONTheme.accent2.opacity(0.42):Color.clear,in:RoundedRectangle(cornerRadius:9))}.buttonStyle(.plain)
    }
    private var sidebar:some View{
        VStack(alignment:.leading,spacing:10){
            Brand().padding(6)
            nav("home","house");nav("live","tv");nav("all","rectangle.on.rectangle");nav("favorites","star");nav("recent","clock.arrow.circlepath");nav("epg","calendar")
            Divider()
            HStack{Text(l.t("playlists")).font(.caption).foregroundStyle(VIONTheme.muted);Spacer();Button{m.refreshPlaylists()}label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.plain).help(l.t("refreshAllPlaylists")).accessibilityLabel(l.t("refreshAllPlaylists")).disabled(m.working || !m.library.playlists.contains(where:PlaylistRefresh.canRefresh));Menu{Button(l.t("addFile")){importEPG=false;importFile=true};Button(l.t("addURL")){importEPG=false;urlSheet=true}}label:{Image(systemName:"plus")}.menuStyle(.borderlessButton).frame(width:26)}
            ScrollView {VStack(spacing:5){ForEach(m.library.playlists){p in
                HStack(spacing:3){
                    Button{m.sourceID=p.id;m.route="all"}label:{HStack{Image(systemName:p.kind=="remote" ? "wifi":"list.bullet.rectangle");Text(p.name).lineLimit(1);Spacer();Text("\(p.channels.count)").font(.caption).foregroundStyle(VIONTheme.muted)}.padding(8).background(m.sourceID==p.id ? VIONTheme.accent2.opacity(0.25):Color.clear,in:RoundedRectangle(cornerRadius:9))}.buttonStyle(.plain)
                    if m.refreshingPlaylistID==p.id{ProgressView().controlSize(.small)}
                    else if PlaylistRefresh.canRefresh(p){Button{m.refreshPlaylists(id:p.id)}label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.plain).help(l.t("refreshPlaylist")).accessibilityLabel(l.t("refreshPlaylist")+" "+p.name).disabled(m.working)}
                }.contextMenu{
                    Button(l.t("refreshPlaylist")){m.refreshPlaylists(id:p.id)}.disabled(m.working || !PlaylistRefresh.canRefresh(p))
                    if p.kind=="remote"{Button(l.t("editPlaylistURL")){ui.editSourceURL=p.location;ui.editSourceID=p.id}.disabled(m.working)}
                    Button(l.t("rename")){renameName=p.name;renameID=p.id};Button(l.t("remove"),role:.destructive){deleteID=p.id}
                }
            }}}
            if let result=m.refreshMessage{Text(result).font(.caption2).foregroundStyle(VIONTheme.muted).fixedSize(horizontal:false,vertical:true)}
            nav("diagnostics","waveform.path.ecg");nav("settings","gearshape")
            Text("1.0.1 · ARM64").font(.caption2).foregroundStyle(VIONTheme.muted)
        }.padding(13).background(VIONTheme.sidebar)
    }
    private var topbar:some View{
        HStack{Button{left.toggle()}label:{Image(systemName:"sidebar.left")}.buttonStyle(.plain)
            VStack(alignment:.leading){Text(l.t(m.route)).font(.title2.bold());if m.route=="home"{Text(l.t("welcome")).foregroundStyle(VIONTheme.muted).font(.caption)}}
            Spacer();HStack{Image(systemName:"magnifyingglass");TextField(l.t("search"),text:$m.search).textFieldStyle(.plain).onSubmit{m.route="all";m.sourceID=nil}}.padding(10).frame(maxWidth:310).background(VIONTheme.sidebar,in:Capsule()).overlay(Capsule().stroke(VIONTheme.border))
            if m.working{ProgressView().controlSize(.small)}
            Button{right.toggle()}label:{Image(systemName:"sidebar.right")}.buttonStyle(.plain)
        }.padding(16)
    }
    // Keep the same libmpv render surface mounted across navigation. Recreating it while audio plays can leave a black video surface.
    private var content:some View{
        ZStack{
            live.opacity(m.route=="live" ? 1:0).allowsHitTesting(m.route=="live").accessibilityHidden(m.route != "live")
            if m.route != "live"{nonLiveContent.frame(maxWidth:.infinity,maxHeight:.infinity).background(VIONTheme.background)}
        }
    }
    @ViewBuilder private var nonLiveContent:some View{
        switch m.route{
        case "home":home
        case "settings":settings
        case "diagnostics":diagnostics
        case "epg":guideView
        default:channelGrid(m.filtered)
        }
    }
    private var heroChannel:Channel?{m.library.recent.first ?? m.library.channels.first(where:{$0.featured}) ?? m.library.favorites.first ?? m.library.channels.first}
    private var home:some View{
        ScrollView{VStack(alignment:.leading,spacing:24){
            VIONCard{
                if let c=heroChannel{
                    HStack{
                        VStack(alignment:.leading,spacing:12){HStack{Text(c.name).font(.title3.bold());if let p=m.now(c){Text("EPG").font(.caption.bold()).padding(5).background(VIONTheme.error,in:Capsule());Text(p.start,style:.time).foregroundStyle(VIONTheme.muted)}}
                            Text(m.now(c)?.title(language:m.language) ?? l.t("noEPG")).font(.system(size:30,weight:.bold)).lineLimit(2)
                            if let p=m.now(c){Text(p.detail(language:m.language)).lineLimit(2).foregroundStyle(VIONTheme.muted);ProgressView(value:p.progress(at:Date())).tint(VIONTheme.accent).frame(maxWidth:270)}
                            Button{m.play(c)}label:{Label(l.t("watch"),systemImage:"play.fill").padding(.horizontal,14).padding(.vertical,5)}.buttonStyle(.borderedProminent).tint(VIONTheme.accent)
                        };Spacer();Logo(ch:c,size:125)
                    }.frame(maxWidth:.infinity,minHeight:180,alignment:.leading).padding(12).background(LinearGradient(colors:[VIONTheme.card,VIONTheme.accent2.opacity(0.25)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:14))
                }else{VStack(alignment:.leading,spacing:15){Text("Watch beyond.").font(.largeTitle.bold());Text(l.t("empty")).foregroundStyle(VIONTheme.muted);Menu(l.t("add")) {
                                Button(l.t("addURL")) { importEPG=false; direct=false; urlSheet=true }
                                Button(l.t("addFile")) { importEPG=false; importFile=true }
                            }.menuStyle(.borderedButton).tint(VIONTheme.accent)}.frame(maxWidth:.infinity,minHeight:180,alignment:.leading).padding(22)}
            }
            section(l.t("recent"),rows:Array(m.library.recent.prefix(8)))
            section(l.t("favorites"),rows:Array(m.library.favorites.prefix(12)))
            section(l.t("recommend"),rows:Array(m.library.channels.filter(\.featured).prefix(12)))
        }.padding(.horizontal,16).padding(.bottom,18)}
    }
    private func section(_ title:String,rows:[Channel])->some View{VStack(alignment:.leading,spacing:10){Text(title).font(.title3.bold());if rows.isEmpty{Text("—").foregroundStyle(VIONTheme.muted)}else{LazyVGrid(columns:[GridItem(.adaptive(minimum:125),spacing:10)],spacing:10){ForEach(rows){card($0)}}}}}
    private func channelGrid(_ rows:[Channel])->some View{ScrollView{if rows.isEmpty{Text(l.t("empty")).foregroundStyle(VIONTheme.muted).padding(40)}else{LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:12)],spacing:12){ForEach(rows){card($0)}}.padding(16)}}}
    private func card(_ c:Channel)->some View{
        Button{m.play(c)}label:{VIONCard{VStack(alignment:.leading,spacing:8){Logo(ch:c,size:72).frame(maxWidth:.infinity);Text(c.name).font(.subheadline.weight(.semibold)).lineLimit(1);if let p=m.now(c){Text(p.title(language:m.language)).font(.caption).foregroundStyle(VIONTheme.muted).lineLimit(1);ProgressView(value:p.progress(at:Date())).tint(VIONTheme.accent)}else{Text(c.category.isEmpty ? l.t("noEPG"):c.category).font(.caption).foregroundStyle(VIONTheme.muted).lineLimit(1)}}.frame(maxWidth:.infinity,alignment:.leading)}}.buttonStyle(.plain).contextMenu{Button(l.t("favorites")){m.favorite(c)};Button(l.t("headerSettings")){editHeaders(c)};Button(l.t("renameChannel")){ui.renameChannelValue=c.name;ui.renameChannelID=c.id}}
    }
    private var live:some View{
        ZStack(alignment:.bottom){Color.black
            if engine.channel != nil{MPVVideoView(engine:engine,isVisible:m.route=="live")}else{Text(l.t("select")).foregroundStyle(VIONTheme.muted)}
            if m.captionEnabled {
                CaptionTimedOverlay(captions:captions,preferences:m.captionPreferences)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:m.captionPreferences.position == .top ? .top : m.captionPreferences.position == .center ? .center : .bottom)
                    .allowsHitTesting(false)
            }
            if let reason=engine.failure{Text(m.playbackFailure(reason)).padding(10).background(VIONTheme.error.opacity(0.8),in:Capsule()).padding()}
        }.clipShape(RoundedRectangle(cornerRadius:ui.playerFullscreen ? 0:14)).padding(ui.playerFullscreen ? 0:16)
        .overlay(alignment:.topTrailing){if m.captionEnabled && captions.runtimeState != .recognized{captionStatusBadge.padding(12)}}
        .onTapGesture(count:2){togglePlayerFullscreen()}
    }
    private var rightPanel:some View{
        VIONCard{VStack(alignment:.leading,spacing:13){
            if let c=engine.channel {HStack{Logo(ch:c,size:42);VStack(alignment:.leading){Text(c.name).font(.headline);Text(l.t(engine.state.rawValue)).font(.caption).foregroundStyle(engine.state == .playing ? VIONTheme.normal:VIONTheme.muted)};Spacer();Button{m.favorite(c)}label:{Image(systemName:m.library.channels.first{$0.id==c.id}?.favorite==true ? "star.fill":"star")}.buttonStyle(.plain)}}
            else{HStack{Image(systemName:"tv");Text(l.t("select")).font(.headline)}}
            if let c=engine.channel{
                if let programme=m.now(c){Text(l.t("epgNow")+" · "+programme.title(language:m.language)).font(.caption).lineLimit(2)}
                if let programme=m.next(c){Text(l.t("epgNext")+" · "+programme.title(language:m.language)).font(.caption).foregroundStyle(VIONTheme.muted).lineLimit(2)}
            }
            Picker("",selection:$ui.showGuide){Text(l.t("channelList")).tag(false);Text("EPG").tag(true)}.pickerStyle(.segmented)
            if showGuide,let channel=engine.channel{schedule(m.schedule(channel,from:Date(),to:Date().addingTimeInterval(86400)))}
            else{HStack{
                Picker(l.t("category"),selection:$m.category){Text(l.t("any")).tag("");ForEach(Array(Set(m.library.channels.map(\.category).filter{ !$0.isEmpty })).sorted(),id:\.self){Text($0).tag($0)}}.labelsHidden()
                Picker(l.t("country"),selection:$m.country){Text(l.t("any")).tag("");ForEach(Array(Set(m.library.channels.map(\.country).filter{ !$0.isEmpty })).sorted(),id:\.self){Text($0).tag($0)}}.labelsHidden()
            }
            ScrollView{LazyVStack(spacing:4){ForEach(m.filtered){c in Button{m.play(c)}label:{HStack(spacing:9){Logo(ch:c,size:37);VStack(alignment:.leading){Text(c.name).lineLimit(1);Text(m.now(c)?.title(language:m.language) ?? c.country).font(.caption2).foregroundStyle(VIONTheme.muted).lineLimit(1)};Spacer();if engine.channel?.id==c.id{Image(systemName:engine.state == .playing ? "play.fill":"circle").foregroundStyle(engine.state == .playing ? VIONTheme.normal:VIONTheme.muted)}}.padding(7).background(engine.channel?.id==c.id ? VIONTheme.accent2.opacity(0.40):Color.clear,in:RoundedRectangle(cornerRadius:8))}.buttonStyle(.plain).contextMenu{Button(l.t("favorites")){m.favorite(c)};Button(l.t("headerSettings")){editHeaders(c)};Button(l.t("renameChannel")){ui.renameChannelValue=c.name;ui.renameChannelID=c.id}}}}}
            Text("\(m.filtered.count) "+l.t("channelList")).font(.caption).foregroundStyle(VIONTheme.muted)
            };Spacer(minLength:0)
        }}.frame(maxHeight:.infinity)
    }
    private func schedule(_ programmes:[Programme])->some View{ScrollView{LazyVStack(alignment:.leading,spacing:9){ForEach(programmes){p in VIONCard{VStack(alignment:.leading,spacing:4){HStack{Text(p.start,style:.time);Text("–");Text(p.stop,style:.time)}.font(.caption).foregroundStyle(VIONTheme.muted);Text(p.title(language:m.language)).font(.headline);Text(p.detail(language:m.language)).font(.caption).lineLimit(3)}}}}}}
    private var guideView:some View{
        VStack(alignment:.leading){
            HStack{
                Button(l.t("epgFile")){ui.epgEditID=nil;importEPG=true;importFile=true}.disabled(m.working)
                Button(l.t("epgURL")){ui.epgEditID=nil;name="";url="";importEPG=true;urlSheet=true}.disabled(m.working)
                Button(l.t("epgRefreshAll")){m.refreshEPG()}.disabled(m.working || m.epgLibrary.sources.isEmpty)
                Spacer();Text("\(m.guide.programmes.count)").foregroundStyle(VIONTheme.muted)
            }.padding(16)
            if let status=m.epgMessage{Text(status).foregroundStyle(VIONTheme.muted).font(.caption).padding(.horizontal,16)}
            let chosen=m.library.channels.first(where:{$0.id==ui.epgChannelID}) ?? engine.channel ?? m.library.channels.first
            if let channel=chosen{
                Picker(l.t("select"),selection:Binding(get:{channel.id},set:{ui.epgChannelID=$0})){
                    ForEach(m.library.channels){c in Text(c.name).tag(c.id)}
                }.padding(.horizontal,16)
                Picker(l.t("mapped"),selection:Binding(get:{m.guide.mapping[channel.id] ?? ""},set:{m.mapEPG(channelID:channel.id,station:$0)})){
                    Text(l.t("epgMappingAutomatic")).tag("")
                    ForEach(m.guide.stations.keys.sorted(),id:\.self){key in Text(m.guide.stations[key]?.first ?? key).tag(key)}
                }.padding(.horizontal,16)
                HStack{Button{ui.epgDayOffset=max(-1,ui.epgDayOffset-1)}label:{Image(systemName:"chevron.left")};let day=Calendar.current.date(byAdding:.day,value:ui.epgDayOffset,to:Date()) ?? Date();Text(day,style:.date);Button{ui.epgDayOffset=min(7,ui.epgDayOffset+1)}label:{Image(systemName:"chevron.right")};Spacer();Button(l.t("today")){ui.epgDayOffset=0}}.padding(.horizontal,16)
                let day=Calendar.current.date(byAdding:.day,value:ui.epgDayOffset,to:Date()) ?? Date()
                let start=Calendar.current.startOfDay(for:day),end=Calendar.current.date(byAdding:.day,value:1,to:start) ?? start.addingTimeInterval(86400)
                let programmes=m.schedule(channel,from:start,to:end)
                EPGProgramTimeline(programmes:programmes,start:start,end:end,language:m.language)
                schedule(programmes)
            }else{channelGrid(m.filtered)}
        }
    }
    private var epgSourceSettings:some View{
        VIONCard{VStack(alignment:.leading,spacing:12){
            Text(l.t("epgSources")).font(.headline)
            HStack{
                Button(l.t("epgFile")){ui.epgEditID=nil;importEPG=true;importFile=true}.disabled(m.working)
                Button(l.t("epgURL")){ui.epgEditID=nil;name="";url="";importEPG=true;urlSheet=true}.disabled(m.working)
                Button(l.t("epgRefreshAll")){m.refreshEPG()}.disabled(m.working || m.epgLibrary.sources.isEmpty)
            }
            if let status=m.epgMessage{Text(status).font(.caption).foregroundStyle(VIONTheme.muted)}
            ForEach(m.epgLibrary.sources){entry in
                VStack(alignment:.leading,spacing:8){
                    HStack{Text(entry.name).font(.subheadline.bold());Spacer();if m.epgRefreshingID==entry.id{ProgressView().controlSize(.small)}
                        Button(l.t("refresh")){m.refreshEPG(ids:[entry.id])}.disabled(m.working)
                        Button(l.t("epgEditSource")){ui.epgEditID=entry.id;name=entry.name;importEPG=true;if entry.configuration.source?.kind == .file{importFile=true}else{url=entry.configuration.source?.location ?? "";urlSheet=true}}.disabled(m.working)
                        Button(l.t("remove")){ui.epgDeleteID=entry.id}.disabled(m.working)
                    }
                    Text(entry.configuration.source?.kind == .remote ? l.t("epgSourceURL"):l.t("epgSourceFile")).font(.caption).foregroundStyle(VIONTheme.muted)
                    if let last=entry.configuration.lastSuccess{HStack{Text(l.t("epgLastUpdated"));Text(last,style:.date);Text(last,style:.time)}.font(.caption)}else{Text(l.t("epgNever")).font(.caption)}
                    if entry.configuration.consecutiveFailures>0{Text(l.t("epgRefreshFailed")).font(.caption).foregroundStyle(VIONTheme.error)}
                    Toggle(l.t("epgAutoRefresh"),isOn:Binding(get:{entry.configuration.autoEnabled},set:{value in m.changeEPG(entry.id){$0.configuration.autoEnabled=value}})).disabled(m.working)
                    Stepper(String(format:l.t("epgIntervalHours"),entry.configuration.intervalHours),value:Binding(get:{entry.configuration.intervalHours},set:{value in m.changeEPG(entry.id){$0.configuration.intervalHours=value}}),in:1...168).disabled(m.working)
                    Stepper(l.t("epgOffset")+" "+String(format:l.t("epgOffsetMinutes"),entry.offsetMinutes),value:Binding(get:{entry.offsetMinutes},set:{value in m.changeEPG(entry.id){$0.offsetMinutes=value}}),in:-1440...1440,step:30).disabled(m.working)
                }.padding(8).background(VIONTheme.sidebar,in:RoundedRectangle(cornerRadius:9))
            }
        }}
    }
    private var controls:some View{VIONCard{HStack(spacing:16){if let c=engine.channel{Button{m.route="live"}label:{HStack(spacing:10){Logo(ch:c,size:42);VStack(alignment:.leading){Text(c.name).font(.headline).lineLimit(1);Text(m.now(c)?.title(language:m.language) ?? l.t(engine.state.rawValue)).font(.caption).foregroundStyle(VIONTheme.muted).lineLimit(1)}}.contentShape(Rectangle())}.buttonStyle(.plain).help(l.t("returnToVideo"))}else{Brand()};Spacer()
        Button{m.nextChannel(-1)}label:{Image(systemName:"backward.end.fill")}.buttonStyle(.plain).help(l.t("previousChannel")).keyboardShortcut(.leftArrow,modifiers:[.command])
        Button{engine.seek(-10)}label:{Image(systemName:"gobackward.10")}.buttonStyle(.plain)
        Button{if m.route != "live"{m.route="live";if engine.state == .paused{engine.togglePause()}}else{engine.togglePause()}}label:{Image(systemName:engine.state == .playing ? "pause.fill":"play.fill").font(.title3).frame(width:37,height:37).background(VIONTheme.gradient,in:Circle())}.buttonStyle(.plain).disabled(engine.channel==nil)
        Button{engine.seek(10)}label:{Image(systemName:"goforward.10")}.buttonStyle(.plain)
        Button{m.nextChannel(1)}label:{Image(systemName:"forward.end.fill")}.buttonStyle(.plain).help(l.t("nextChannel")).keyboardShortcut(.rightArrow,modifiers:[.command])
        Button{m.toggleMute()}label:{Image(systemName:engine.muted ? "speaker.slash.fill":"speaker.wave.2")}.buttonStyle(.plain).help(engine.muted ? l.t("unmute"):l.t("mute"))
        Slider(value:$m.library.volume,in:0...100).frame(width:90).tint(VIONTheme.accent).onChange(of:m.library.volume){_,v in engine.setVolume(v);m.save()}
        PlaybackOptionsMenu(m:m,engine:engine)
        Button{m.toggleCaptions()}label:{Image(systemName:"captions.bubble").foregroundStyle(captionIconColor)}.buttonStyle(.plain).help(l.t("captions"))
        Button{right.toggle()}label:{Image(systemName:"sidebar.right")}.buttonStyle(.plain)
        Button{togglePlayerFullscreen()}label:{Image(systemName:ui.playerFullscreen ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")}.buttonStyle(.plain).help(l.t("videoFullscreen")).keyboardShortcut("f",modifiers:[.command,.shift]).disabled(engine.channel==nil)
    }}}
    private var diagnostics:some View{VStack(alignment:.leading,spacing:12){Text(l.t("diagnostics")).font(.title2.bold());VIONCard{VStack(alignment:.leading,spacing:10){Text("libmpv · FFmpeg · VideoToolbox");Text(l.t("status")+": "+l.t(engine.state.rawValue));Text(l.t("video")+": "+(engine.diagnostics.videoCodec ?? "—")+"   "+l.t("audio")+": "+(engine.diagnostics.audioCodec ?? "—"));Text(l.t("resolution")+": \(engine.diagnostics.width.map(String.init) ?? "—") × \(engine.diagnostics.height.map(String.init) ?? "—")");Text(l.t("fps")+": \(engine.diagnostics.fps.map{String(format:"%.2f",$0)} ?? "—")");Text(l.t("decoder")+": "+(engine.diagnostics.decoder ?? "—"));Text(l.t("bitrate")+": \(engine.diagnostics.bitrate.map{String(format:"%.0f kb/s",$0/1000)} ?? "—")");Text(l.t("cap_"+captions.runtimeState.rawValue)).foregroundStyle(VIONTheme.muted);Text(l.t("trans_"+captions.translationState.rawValue)).foregroundStyle(VIONTheme.muted)}};Spacer()}.padding(16)}
    private var settings:some View{ScrollView{VStack(alignment:.leading,spacing:16){
        VIONCard{VStack(alignment:.leading,spacing:10){
            Text(l.t("settingsGeneral")).font(.headline)
            Picker(l.t("language"),selection:$m.preferences.languageMode){Text(l.t("languageSystem")).tag(AppLanguageMode.system);Text(l.t("languageManual")).tag(AppLanguageMode.manual)}
            Picker(l.t("language"),selection:$m.library.language){Text("한국어").tag("ko");Text("English").tag("en");Text("日本語").tag("ja")}.disabled(m.preferences.languageMode == .system).onChange(of:m.library.language){_,_ in m.save()}
            Picker(l.t("appearance"),selection:$m.preferences.appearance){Text(l.t("themeSystem")).tag(AppAppearance.system);Text(l.t("themeDark")).tag(AppAppearance.dark);Text(l.t("themeLight")).tag(AppAppearance.light)}
            Button(l.t("importLegacy")){m.importLegacy()}.disabled(m.working)
            if m.library.channels.contains(where:{$0.needsCredentials && $0.url.isEmpty}){Button(l.t("recoverEndpoints")){Task{await m.recoverEndpoints()}}.disabled(m.working)}
        }}
        PlaylistRefreshSettings(m:m)
        PlaybackSettingsPanel(m:m,engine:engine)
        epgSourceSettings
        VIONCard{VStack(alignment:.leading,spacing:12){Text(l.t("captions")).font(.headline);Text(l.t("cap_"+captions.runtimeState.rawValue)).foregroundStyle(VIONTheme.muted);Text(l.t("trans_"+captions.translationState.rawValue)).foregroundStyle(VIONTheme.muted)
            Picker(l.t("captionSource"),selection:$m.sourceLanguage){Text("한국어").tag("ko-KR");Text("日本語").tag("ja-JP");Text("English").tag("en-US")}
            Picker(l.t("captionTarget"),selection:$m.targetLanguage){Text("한국어").tag("ko-KR");Text("日本語").tag("ja-JP");Text("English").tag("en-US")}
            Picker(l.t("translationMode"),selection:$m.groupedTranslation){Text(l.t("translationGrouped")).tag(true);Text(l.t("translationFast")).tag(false)}.disabled(m.sourceLanguage==m.targetLanguage)
            Text(l.t("translationModeHelp")).font(.caption).foregroundStyle(VIONTheme.muted)
            Toggle(l.t("correction"),isOn:$m.refine)
            CaptionAppearanceSettings(m:m)
            Button(l.t("downloadSpeech")){m.installCaptionModel()}.disabled(m.captionInstalling)
            Button(l.t("prepareTranslation")){prepareTranslationModel()}.disabled(ui.preparingTranslation || m.sourceLanguage==m.targetLanguage)
            translationSetupRow
            Menu(l.t("export")){ForEach(CaptionFormat.allCases,id:\.self){format in Button(format.rawValue.uppercased()){export(format)}}}
            Button(l.t("summary")){Task{do{m.summary=try await AppleContextRefiner.summarize(captions.current)}catch{m.error=l.t("errorFoundationUnavailable")}}};if let summary=m.summary{Text(summary).textSelection(.enabled)}
        }}
        UpdateSettingsPanel(updater:updater,root:m.root,l:l)
        DataSettingsPanel(m:m)
    }.padding(16)}}
    private func export(_ format:CaptionFormat){let panel=NSSavePanel();panel.nameFieldStringValue="VION-caption."+format.rawValue;if panel.runModal() == .OK,let u=panel.url{do{try CaptionExport.text(captions.current,format:format).write(to:u,atomically:true,encoding:.utf8)}catch{m.error=l.t("errorCaptionSave")}}}
}
struct Logo:View{
    let ch:Channel;let size:CGFloat
    var body:some View{
        ZStack{RoundedRectangle(cornerRadius:9).fill(VIONTheme.background.opacity(0.6));if !ch.logo.isEmpty,!CredentialPolicy.sensitive(ch.logo),let u=URL(string:ch.logo){AsyncImage(url:u){phase in if case .success(let image)=phase{image.resizable().scaledToFit().padding(4)}else{fallback}}}else{fallback}}.frame(width:size,height:size*0.68)
    }
    var fallback:some View{Text(String(ch.name.prefix(4))).font(.system(size:max(11,size*0.19),weight:.heavy)).foregroundStyle(VIONTheme.accent2).lineLimit(1).minimumScaleFactor(0.4)}
}
