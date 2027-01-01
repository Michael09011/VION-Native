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
    @Published var guide=Guide()
    @Published var route="home"
    @Published var sourceID:String?
    @Published var search=""
    @Published var country="";@Published var category=""
    @Published var error:String?
    @Published var working=false
    @Published var captionEnabled=false
    @Published var captionInstalling=false
    @Published var sourceLanguage="ja-JP";@Published var targetLanguage="ko-KR";@Published var refine=false
    @Published var groupedTranslation=UserDefaults.standard.object(forKey:"vion.groupedTranslation") as? Bool ?? true
    @Published var fontSize=20.0;@Published var captionOpacity=0.75
    @Published var summary:String?
    let engine=MPVEngine();let captions=AppleCaptionController()
    let root:URL;let profile:LocalProfileStore
    var captionTask:Task<Void,Never>?
    private var profileReadable=true
    private var guideReadable=true
    var l:L10n{.init(library.language)}
    init(){
        root=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("VIONNative",isDirectory:true)
        profile=LocalProfileStore(url:root.appendingPathComponent("library-local.json"),legacyURL:root.appendingPathComponent("library.json"))
        do{library=try profile.load()}catch{profileReadable=false;self.error="Profile could not be read. Saving disabled to preserve existing data."}
        do{let guideURL=root.appendingPathComponent("guide.json");if FileManager.default.fileExists(atPath:guideURL.path){guide=try JSONDecoder().decode(Guide.self,from:BoundedData.read(guideURL,limit:128*1024*1024))}}catch{guideReadable=false;self.error="Guide could not be read. Saving disabled."}
        engine.setVolume(library.volume);engine.setDecoder(library.decoder);engine.reconnect=library.reconnect
        engine.onPlaying={[weak self] ch in guard let self else{return};self.library.changeChannel(ch.id){$0.watched=Date()};self.save();if self.captionEnabled && !self.captions.running{self.startCaptions()}}
        if profileReadable && library.channels.contains(where:{$0.needsCredentials && $0.url.isEmpty}) {
            Task { await recoverEndpoints() }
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
    func save(){guard profileReadable else{return};do{try profile.save(library)}catch{self.error="Unable to save profile. Existing file preserved; check local storage permissions."}}
    func saveGuide(){guard guideReadable else{return};do{try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]);let u=root.appendingPathComponent("guide.json");try JSONEncoder().encode(guide).write(to:u,options:.atomic);try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:u.path)}catch{self.error="Unable to save guide"}}
    func add(_ playlist:Playlist){library.playlists.append(playlist);sourceID=playlist.id;route="all";save()}
    func importFile(_ url:URL,epg:Bool){
        let scope=url.startAccessingSecurityScopedResource()
        working=true
        Task {
            defer{if scope{url.stopAccessingSecurityScopedResource()};working=false}
            do {
                let name=url.deletingPathExtension().lastPathComponent
                if epg {let g=try await Task.detached{try XMLTV.parse(BoundedData.read(url,limit:30_000_000))}.value;guide=g;saveGuide()}
                else {var p=try await Task.detached{try PlaylistParser.parse(BoundedData.read(url,limit:PlaylistParser.limit),name:name)}.value;p.location=url.path;add(p)}
            }catch{self.error="Could not import the selected file."}
        }
    }
    func importURL(_ value:String,name:String,epg:Bool,direct:Bool){
        guard !working else{return}
        if direct{do{add(try PlaylistParser.direct(name:name.isEmpty ? "Stream":name,url:value))}catch{self.error="Invalid stream URL"};return}
        guard let u=URL(string:value),!PlaylistParser.address(value,webOnly:true).isEmpty else{error="Invalid HTTP(S) URL";return}
        working=true;Task{defer{working=false};do{
            let (data,base)=try await LimitedDownload(limit:epg ? 30_000_000:PlaylistParser.limit).fetch(u)
            if epg {guide=try await Task.detached{try XMLTV.parse(data)}.value;saveGuide()}
            else {let title=name.isEmpty ? (u.host ?? "Playlist"):name;var p=try await Task.detached{try PlaylistParser.parse(data,name:title,base:base)}.value;p.location=value;add(p)}
        }catch{self.error="Source could not be loaded; verify URL and network."}}
    }
    func importLegacy(){
        let u=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("VION/VION/library.sqlite3")
        working=true;Task{defer{working=false};do{
            let snapshot=try await Task.detached{try LegacyImport.read(u)}.value
            guard library.playlists.isEmpty else{self.error="Native library is not empty; migration will not replace it.";return}
            library=snapshot.library;guide=Guide(legacy:snapshot);save();saveGuide()
        }catch{self.error="Legacy library not found or unsupported. Stable VION remains unchanged."}}
    }
    func play(_ channel:Channel){
        guard !channel.url.isEmpty else{error="Channel has no playable URL";return}
        let active=captions.running || captionEnabled
        captionTask?.cancel()
        if active{captionTask=Task{await captions.stop();guard !Task.isCancelled else{return};engine.load(channel);route="live"}}
        else {engine.load(channel);route="live"}
    }
    func startCaptions(){captionTask?.cancel();captionTask=Task{await captions.start(source:sourceLanguage,target:targetLanguage,correct:refine,grouped:groupedTranslation)}}
    func installCaptionModel(){
        guard !captionInstalling else{return};captionInstalling=true
        let locale=sourceLanguage
        Task{defer{captionInstalling=false};do{try await AppleCaptionController.installSpeech(locale:locale);if captionEnabled && sourceLanguage==locale && engine.channel != nil{startCaptions()}}catch{self.error="Speech assets not installed: \(error.localizedDescription)"}}
    }
    func toggleCaptions(){captionEnabled.toggle();if captionEnabled,engine.channel != nil{startCaptions()}else{captionTask?.cancel();Task{await captions.stop()}}}
    func favorite(_ c:Channel){library.changeChannel(c.id){$0.favorite.toggle()};save()}
    var filtered:[Channel]{library.filtered(search:search,country:country.isEmpty ? nil:country,category:category.isEmpty ? nil:category,playlistID:route=="all" ? sourceID:nil,favoritesOnly:route=="favorites",recentOnly:route=="recent")}
    func now(_ c:Channel)->Programme?{guide.current(c)}
}
@MainActor final class VIONApplicationDelegate:NSObject,NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification:Notification){
        if let url=Bundle.main.url(forResource:"VION",withExtension:"icns"),let icon=NSImage(contentsOf:url){NSApplication.shared.applicationIconImage=icon}
    }
}
@main struct VIONApp:App {
    @NSApplicationDelegateAdaptor(VIONApplicationDelegate.self) private var appDelegate
    @StateObject private var model=VIONModel()
    var body:some Scene{
        Window("VION · Watch beyond.",id:"main"){RootView(m:model,engine:model.engine,captions:model.captions).frame(minWidth:980,minHeight:650).preferredColorScheme(.dark)}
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
        ui.headerUA=c.headers["User-Agent"] ?? "";ui.headerReferer=c.headers["Referer"] ?? "";ui.headerOrigin=c.headers["Origin"] ?? "";ui.headerChannelID=c.id
    }
    private func saveHeaders() {
        guard let id=ui.headerChannelID else{return}
        let entered=["User-Agent":ui.headerUA,"Referer":ui.headerReferer,"Origin":ui.headerOrigin].filter{ !$0.value.isEmpty }
        let safe=PlaylistParser.safeHeaders(entered)
        guard safe.count==entered.count else{m.error=l.t("headerInvalid");return}
        m.library.changeChannel(id){$0.headers=safe};m.save();ui.headerChannelID=nil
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
        .onChange(of:m.sourceLanguage){_,_ in if ui.preparingTranslation{ui.cancelTranslationSetup()};ui.translationSetupStatus="setup_idle";if m.captionEnabled && engine.channel != nil{m.startCaptions()}}
        .onChange(of:m.targetLanguage){_,_ in if ui.preparingTranslation{ui.cancelTranslationSetup()};ui.translationSetupStatus="setup_idle";if m.captionEnabled && engine.channel != nil{m.startCaptions()}}
        .onChange(of:m.groupedTranslation){_,v in UserDefaults.standard.set(v,forKey:"vion.groupedTranslation");if m.captionEnabled && engine.channel != nil{m.startCaptions()}}
        .fileImporter(isPresented:$ui.importFile,allowedContentTypes:[.data,.xml,.plainText,.json]){result in if case .success(let url)=result{m.importFile(url,epg:importEPG)}}
        .sheet(isPresented:$ui.urlSheet){VStack(alignment:.leading,spacing:16){Text(importEPG ? l.t("epgURL"):l.t("addURL")).font(.title2.bold());TextField(l.t("name"),text:$ui.name);TextField(l.t("url"),text:$ui.url);if !importEPG{Toggle(l.t("direct"),isOn:$ui.direct)};HStack{Spacer();Button(l.t("cancel")){urlSheet=false};Button(l.t("save")){m.importURL(url,name:name,epg:importEPG,direct:direct);urlSheet=false;url="";name="";direct=false}.buttonStyle(.borderedProminent)}}.padding(28).frame(width:450)}
        .sheet(isPresented:Binding(get:{ui.headerChannelID != nil},set:{if !$0{ui.headerChannelID=nil}})) {
            VStack(alignment:.leading,spacing:14) {
                Text(l.t("headerSettings")).font(.title2.bold())
                Text(l.t("headerHelp")).foregroundStyle(VIONTheme.muted)
                TextField("User-Agent",text:$ui.headerUA)
                TextField("Referer",text:$ui.headerReferer)
                TextField("Origin",text:$ui.headerOrigin)
                HStack { Spacer(); Button(l.t("cancel")){ui.headerChannelID=nil};Button(l.t("save")){saveHeaders()}.buttonStyle(.borderedProminent) }
            }.padding(26).frame(width:480)
        }
        .alert("VION",isPresented:Binding(get:{m.error != nil},set:{if !$0{m.error=nil}})){Button("OK"){m.error=nil}} message:{Text(m.error ?? "")}
        .alert(l.t("rename"),isPresented:Binding(get:{renameID != nil},set:{if !$0{renameID=nil}})){TextField(l.t("name"),text:$ui.renameName);Button(l.t("save")){if let id=renameID,let i=m.library.playlists.firstIndex(where:{$0.id==id}),!renameName.isEmpty{m.library.playlists[i].name=renameName;m.save()};renameID=nil};Button(l.t("cancel"),role:.cancel){renameID=nil}}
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
            HStack{Text(l.t("playlists")).font(.caption).foregroundStyle(VIONTheme.muted);Spacer();Menu{Button(l.t("addFile")){importEPG=false;importFile=true};Button(l.t("addURL")){importEPG=false;urlSheet=true}}label:{Image(systemName:"plus")}.menuStyle(.borderlessButton).frame(width:26)}
            ScrollView {VStack(spacing:5){ForEach(m.library.playlists){p in
                Button{m.sourceID=p.id;m.route="all"}label:{HStack{Image(systemName:p.kind=="remote" ? "wifi":"list.bullet.rectangle");Text(p.name).lineLimit(1);Spacer();Text("\(p.channels.count)").font(.caption).foregroundStyle(VIONTheme.muted)}.padding(9).background(m.sourceID==p.id ? VIONTheme.accent2.opacity(0.25):Color.clear,in:RoundedRectangle(cornerRadius:9))}.buttonStyle(.plain)
                    .contextMenu{Button(l.t("rename")){renameName=p.name;renameID=p.id};Button(l.t("remove"),role:.destructive){deleteID=p.id}}
            }}}
            nav("diagnostics","waveform.path.ecg");nav("settings","gearshape")
            Text("1.0.0-alpha.8 · ARM64").font(.caption2).foregroundStyle(VIONTheme.muted)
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
                            Text(m.now(c)?.title(language:m.library.language) ?? l.t("noEPG")).font(.system(size:30,weight:.bold)).lineLimit(2)
                            if let p=m.now(c){Text(p.detail(language:m.library.language)).lineLimit(2).foregroundStyle(VIONTheme.muted);ProgressView(value:p.progress(at:Date())).tint(VIONTheme.accent).frame(maxWidth:270)}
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
        Button{m.play(c)}label:{VIONCard{VStack(alignment:.leading,spacing:8){Logo(ch:c,size:72).frame(maxWidth:.infinity);Text(c.name).font(.subheadline.weight(.semibold)).lineLimit(1);if let p=m.now(c){Text(p.title(language:m.library.language)).font(.caption).foregroundStyle(VIONTheme.muted).lineLimit(1);ProgressView(value:p.progress(at:Date())).tint(VIONTheme.accent)}else{Text(c.category.isEmpty ? l.t("noEPG"):c.category).font(.caption).foregroundStyle(VIONTheme.muted).lineLimit(1)}}.frame(maxWidth:.infinity,alignment:.leading)}}.buttonStyle(.plain).contextMenu{Button(l.t("favorites")){m.favorite(c)};Button(l.t("headerSettings")){editHeaders(c)}}
    }
    private var live:some View{
        ZStack(alignment:.bottom){Color.black
            if engine.channel != nil{MPVVideoView(engine:engine,isVisible:m.route=="live")}else{Text(l.t("select")).foregroundStyle(VIONTheme.muted)}
            if m.captionEnabled,!captions.current.isEmpty {
                let presentation=CaptionPresentation(cues:captions.current)
                VStack(spacing:5){
                    if let paired=presentation.paired {
                        Text(paired.corrected ?? paired.original).font(.system(size:m.fontSize*0.85,weight:.medium)).foregroundStyle(.white)
                        if let translated=paired.translated{Text(translated).font(.system(size:m.fontSize,weight:.semibold)).foregroundStyle(.cyan)}
                    }
                    if let fresh=presentation.live {
                        Text(fresh.corrected ?? fresh.original).font(.system(size:presentation.paired==nil ? m.fontSize:m.fontSize*0.72,weight:.medium)).foregroundStyle(presentation.paired==nil ? .white:.white.opacity(0.75))
                    }
                    if presentation.paired==nil && captions.translationState != .off {
                        Text(l.t("trans_"+captions.translationState.rawValue)).font(.caption).foregroundStyle(.yellow)
                        if captions.translationState == .unavailable || captions.translationState == .failed {Button(l.t("prepareTranslation")){prepareTranslationModel()}.buttonStyle(.borderedProminent).controlSize(.small).disabled(ui.preparingTranslation)}
                    }
                }.multilineTextAlignment(.center).padding(12).background(.black.opacity(m.captionOpacity),in:RoundedRectangle(cornerRadius:8)).padding(.bottom,23).padding(.horizontal,12)
            }
            if let reason=engine.failure{Text(reason).padding(10).background(VIONTheme.error.opacity(0.8),in:Capsule()).padding()}
        }.clipShape(RoundedRectangle(cornerRadius:ui.playerFullscreen ? 0:14)).padding(ui.playerFullscreen ? 0:16)
        .overlay(alignment:.topTrailing){if m.captionEnabled && captions.runtimeState != .recognized{captionStatusBadge.padding(12)}}
        .onTapGesture(count:2){togglePlayerFullscreen()}
    }
    private var rightPanel:some View{
        VIONCard{VStack(alignment:.leading,spacing:13){
            if let c=engine.channel {HStack{Logo(ch:c,size:42);VStack(alignment:.leading){Text(c.name).font(.headline);Text(l.t(engine.state.rawValue)).font(.caption).foregroundStyle(engine.state == .playing ? VIONTheme.normal:VIONTheme.muted)};Spacer();Button{m.favorite(c)}label:{Image(systemName:m.library.channels.first{$0.id==c.id}?.favorite==true ? "star.fill":"star")}.buttonStyle(.plain)}}
            else{HStack{Image(systemName:"tv");Text(l.t("select")).font(.headline)}}
            Picker("",selection:$ui.showGuide){Text(l.t("channelList")).tag(false);Text("EPG").tag(true)}.pickerStyle(.segmented)
            if showGuide,let channel=engine.channel{schedule(m.guide.schedule(channel,from:Date(),to:Date().addingTimeInterval(86400)))}
            else{HStack{
                Picker(l.t("category"),selection:$m.category){Text(l.t("any")).tag("");ForEach(Array(Set(m.library.channels.map(\.category).filter{ !$0.isEmpty })).sorted(),id:\.self){Text($0).tag($0)}}.labelsHidden()
                Picker(l.t("country"),selection:$m.country){Text(l.t("any")).tag("");ForEach(Array(Set(m.library.channels.map(\.country).filter{ !$0.isEmpty })).sorted(),id:\.self){Text($0).tag($0)}}.labelsHidden()
            }
            ScrollView{LazyVStack(spacing:4){ForEach(m.filtered){c in Button{m.play(c)}label:{HStack(spacing:9){Logo(ch:c,size:37);VStack(alignment:.leading){Text(c.name).lineLimit(1);Text(m.now(c)?.title(language:m.library.language) ?? c.country).font(.caption2).foregroundStyle(VIONTheme.muted).lineLimit(1)};Spacer();if engine.channel?.id==c.id{Image(systemName:engine.state == .playing ? "play.fill":"circle").foregroundStyle(engine.state == .playing ? VIONTheme.normal:VIONTheme.muted)}}.padding(7).background(engine.channel?.id==c.id ? VIONTheme.accent2.opacity(0.40):Color.clear,in:RoundedRectangle(cornerRadius:8))}.buttonStyle(.plain).contextMenu{Button(l.t("favorites")){m.favorite(c)};Button(l.t("headerSettings")){editHeaders(c)}}}}}
            Text("\(m.filtered.count) "+l.t("channelList")).font(.caption).foregroundStyle(VIONTheme.muted)
            };Spacer(minLength:0)
        }}.frame(maxHeight:.infinity)
    }
    private func schedule(_ programmes:[Programme])->some View{ScrollView{LazyVStack(alignment:.leading,spacing:9){ForEach(programmes){p in VIONCard{VStack(alignment:.leading,spacing:4){HStack{Text(p.start,style:.time);Text("–");Text(p.stop,style:.time)}.font(.caption).foregroundStyle(VIONTheme.muted);Text(p.title(language:m.library.language)).font(.headline);Text(p.detail(language:m.library.language)).font(.caption).lineLimit(3)}}}}}}
    private var guideView:some View{VStack(alignment:.leading){HStack{Button(l.t("epgFile")){importEPG=true;importFile=true};Button(l.t("epgURL")){importEPG=true;urlSheet=true};Spacer();Text("\(m.guide.programmes.count)").foregroundStyle(VIONTheme.muted)}.padding(16);if let channel=engine.channel{Picker(l.t("mapped"),selection:Binding(get:{m.guide.mapping[channel.id] ?? ""},set:{value in if value.isEmpty{m.guide.mapping.removeValue(forKey:channel.id)}else{m.guide.mapping[channel.id]=value};m.saveGuide()})){Text(l.t("any")).tag("");ForEach(m.guide.stations.keys.sorted(),id:\.self){key in Text(m.guide.stations[key]?.first ?? key).tag(key)}}.padding(.horizontal,16);schedule(m.guide.schedule(channel,from:Date(),to:Date().addingTimeInterval(86400)))}else{channelGrid(m.filtered)}}}
    private var controls:some View{VIONCard{HStack(spacing:16){if let c=engine.channel{Button{m.route="live"}label:{HStack(spacing:10){Logo(ch:c,size:42);VStack(alignment:.leading){Text(c.name).font(.headline).lineLimit(1);Text(m.now(c)?.title(language:m.library.language) ?? l.t(engine.state.rawValue)).font(.caption).foregroundStyle(VIONTheme.muted).lineLimit(1)}}.contentShape(Rectangle())}.buttonStyle(.plain).help(l.t("returnToVideo"))}else{Brand()};Spacer()
        Button{engine.seek(-10)}label:{Image(systemName:"gobackward.10")}.buttonStyle(.plain)
        Button{if m.route != "live"{m.route="live";if engine.state == .paused{engine.togglePause()}}else{engine.togglePause()}}label:{Image(systemName:engine.state == .playing ? "pause.fill":"play.fill").font(.title3).frame(width:37,height:37).background(VIONTheme.gradient,in:Circle())}.buttonStyle(.plain).disabled(engine.channel==nil)
        Button{engine.seek(10)}label:{Image(systemName:"goforward.10")}.buttonStyle(.plain)
        Image(systemName:"speaker.wave.2");Slider(value:$m.library.volume,in:0...100).frame(width:90).tint(VIONTheme.accent).onChange(of:m.library.volume){_,v in engine.setVolume(v);m.save()}
        Button{m.toggleCaptions()}label:{Image(systemName:"captions.bubble").foregroundStyle(captionIconColor)}.buttonStyle(.plain).help(l.t("captions"))
        Button{right.toggle()}label:{Image(systemName:"sidebar.right")}.buttonStyle(.plain)
        Button{togglePlayerFullscreen()}label:{Image(systemName:ui.playerFullscreen ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")}.buttonStyle(.plain).help(l.t("videoFullscreen")).disabled(engine.channel==nil)
    }}}
    private var diagnostics:some View{VStack(alignment:.leading,spacing:12){Text(l.t("diagnostics")).font(.title2.bold());VIONCard{VStack(alignment:.leading,spacing:10){Text("libmpv · FFmpeg · VideoToolbox");Text("Status: "+l.t(engine.state.rawValue));Text("Video: "+(engine.diagnostics.videoCodec ?? "—")+"   Audio: "+(engine.diagnostics.audioCodec ?? "—"));Text("Resolution: \(engine.diagnostics.width.map(String.init) ?? "—") × \(engine.diagnostics.height.map(String.init) ?? "—")");Text("FPS: \(engine.diagnostics.fps.map{String(format:"%.2f",$0)} ?? "—")");Text("Decoder: "+(engine.diagnostics.decoder ?? "—"));Text("Bitrate: \(engine.diagnostics.bitrate.map{String(format:"%.0f kb/s",$0/1000)} ?? "—")");Text(l.t("cap_"+captions.runtimeState.rawValue)).foregroundStyle(VIONTheme.muted);Text(l.t("trans_"+captions.translationState.rawValue)).foregroundStyle(VIONTheme.muted)}};Spacer()}.padding(16)}
    private var settings:some View{ScrollView{VStack(alignment:.leading,spacing:16){
        VIONCard{VStack(alignment:.leading){Picker("Language",selection:$m.library.language){Text("한국어").tag("ko");Text("English").tag("en");Text("日本語").tag("ja")}.onChange(of:m.library.language){_,_ in m.save()};Picker("Decoder",selection:$m.library.decoder){Text("Auto · VideoToolbox").tag(DecoderMode.automatic);Text("Hardware only").tag(DecoderMode.hardwareOnly);Text("Software").tag(DecoderMode.software)}.onChange(of:m.library.decoder){_,v in engine.setDecoder(v);m.save()};Toggle("Reconnect",isOn:$m.library.reconnect).onChange(of:m.library.reconnect){_,v in engine.reconnect=v;m.save()};Button(l.t("importLegacy")){m.importLegacy()};if m.library.channels.contains(where:{$0.needsCredentials && $0.url.isEmpty}){Button(l.t("recoverEndpoints")){Task{await m.recoverEndpoints()}}.disabled(m.working)}}}
        VIONCard{VStack(alignment:.leading,spacing:12){Text(l.t("captions")).font(.headline);Text(l.t("cap_"+captions.runtimeState.rawValue)).foregroundStyle(VIONTheme.muted);Text(l.t("trans_"+captions.translationState.rawValue)).foregroundStyle(VIONTheme.muted)
            Picker(l.t("captionSource"),selection:$m.sourceLanguage){Text("한국어").tag("ko-KR");Text("日本語").tag("ja-JP");Text("English").tag("en-US")}
            Picker(l.t("captionTarget"),selection:$m.targetLanguage){Text("한국어").tag("ko-KR");Text("日本語").tag("ja-JP");Text("English").tag("en-US")}
            Picker(l.t("translationMode"),selection:$m.groupedTranslation){Text(l.t("translationGrouped")).tag(true);Text(l.t("translationFast")).tag(false)}.disabled(m.sourceLanguage==m.targetLanguage)
            Text(l.t("translationModeHelp")).font(.caption).foregroundStyle(VIONTheme.muted)
            Toggle(l.t("correction"),isOn:$m.refine)
            Slider(value:$m.fontSize,in:14...44).help("Caption size")
            Slider(value:$m.captionOpacity,in:0.2...0.95).help("Caption background opacity")
            Button(l.t("downloadSpeech")){m.installCaptionModel()}.disabled(m.captionInstalling)
            Button(l.t("prepareTranslation")){prepareTranslationModel()}.disabled(ui.preparingTranslation || m.sourceLanguage==m.targetLanguage)
            translationSetupRow
            Menu(l.t("export")){ForEach(CaptionFormat.allCases,id:\.self){format in Button(format.rawValue.uppercased()){export(format)}}}
            Button(l.t("summary")){Task{do{m.summary=try await AppleContextRefiner.summarize(captions.current)}catch{m.error="On-device Foundation Models unavailable"}}};if let summary=m.summary{Text(summary).textSelection(.enabled)}
        }}
    }.padding(16)}}
    private func export(_ format:CaptionFormat){let panel=NSSavePanel();panel.nameFieldStringValue="VION-caption."+format.rawValue;if panel.runModal() == .OK,let u=panel.url{do{try CaptionExport.text(captions.current,format:format).write(to:u,atomically:true,encoding:.utf8)}catch{m.error="Could not save captions"}}}
}
struct Logo:View{
    let ch:Channel;let size:CGFloat
    var body:some View{
        ZStack{RoundedRectangle(cornerRadius:9).fill(VIONTheme.background.opacity(0.6));if !ch.logo.isEmpty,!CredentialPolicy.sensitive(ch.logo),let u=URL(string:ch.logo){AsyncImage(url:u){phase in if case .success(let image)=phase{image.resizable().scaledToFit().padding(4)}else{fallback}}}else{fallback}}.frame(width:size,height:size*0.68)
    }
    var fallback:some View{Text(String(ch.name.prefix(4))).font(.system(size:max(11,size*0.19),weight:.heavy)).foregroundStyle(VIONTheme.accent2).lineLimit(1).minimumScaleFactor(0.4)}
}
