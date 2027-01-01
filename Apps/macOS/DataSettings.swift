// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import VIONCore
import VIONEPGKit
import VIONCaptionKit
import VIONDesignSystem

private enum ArchivePolicy {
    static func cacheName(_ entry:EPGSourceEntry)->String{
        "EPG/epg-cache-"+entry.id.uuidString.lowercased()+(entry.cacheRevision.map{"-"+$0.uuidString.lowercased()} ?? "")+".json"
    }
    static func allowedEPG(_ names:Set<String>) throws ->Set<String>{
        for n in names{
            if n=="guide.json" || n=="EPG/epg-sources.json"{continue}
            guard n.range(of:#"^EPG/epg-cache-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?:-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})?\.json$"#,options:.regularExpression) != nil else{throw VIONError.denied}
        }
        return names
    }
    static func validate(_ name:String,_ bytes:Data)throws{
        if name=="EPG/epg-sources.json"{_ = try JSONDecoder().decode(EPGSourceLibrary.self,from:bytes)}
        else{
            let g=try JSONDecoder().decode(Guide.self,from:bytes)
            guard g.stations.count<=100_000,g.programmes.count<=500_000,g.mapping.count<=100_000,
                  g.programmes.allSatisfy({$0.start.timeIntervalSinceReferenceDate.isFinite && $0.stop.timeIntervalSinceReferenceDate.isFinite && $0.start<$0.stop && g.stations[$0.station] != nil}) else{throw VIONError.denied}
        }
    }
    static func read(_ file:URL)throws->SettingsArchive{
        let bytes=try BoundedData.read(file,limit:SettingsArchive.maxBytes)
        if let archive=try? JSONDecoder().decode(SettingsArchive.self,from:bytes){
            let allowed=try allowedEPG(Set(archive.epgFiles.keys))
            try archive.validate(allowedEPGFiles:allowed,validateEPG:validate)
            if let config=archive.epgFiles["EPG/epg-sources.json"]{
                let library=try JSONDecoder().decode(EPGSourceLibrary.self,from:config)
                let expected=Set(library.sources.map(cacheName))
                guard Set(archive.epgFiles.keys.filter{$0.hasPrefix("EPG/epg-cache-")}).isSubset(of:expected) else{throw VIONError.denied}
            }else if !archive.epgFiles.keys.filter({$0.hasPrefix("EPG/")}).isEmpty{throw VIONError.denied}
            return archive
        }
        return try SettingsArchive.decode(bytes)
    }
}
extension VIONModel{
    func settingsExport(){
        guard !working else{return}
        let panel=NSSavePanel();panel.nameFieldStringValue="VION-settings.json";panel.allowedContentTypes=[.json]
        guard panel.runModal() == .OK,let path=panel.url else{return}
        working=true
        let librarySnapshot:Library=self.library
        let prefs:AppPreferences=self.preferences
        let epg:EPGSourceLibrary=self.epgLibrary
        let caches:[UUID:Guide]=self.epgCaches
        let legacy:Guide=self.guide
        let managed:Bool=self.epgManaged
        Task{
            defer{working=false}
            do{
                try await Task.detached{
                    var included:[String:Data]=[:]
                    if managed{
                        included["EPG/epg-sources.json"]=try JSONEncoder().encode(epg)
                        for entry in epg.sources{if let cache=caches[entry.id]{included[ArchivePolicy.cacheName(entry)]=try JSONEncoder().encode(cache)}}
                    }else{included["guide.json"]=try JSONEncoder().encode(legacy)}
                    let archive=SettingsArchive(library:librarySnapshot,preferences:prefs,epgFiles:included)
                    try archive.write(to:path,replaceExisting:true,allowedEPGFiles:try ArchivePolicy.allowedEPG(Set(included.keys)),validateEPG:ArchivePolicy.validate)
                }.value
                error=l.t("settingsExportDone")
            }catch{self.error=l.t("settingsExportFailed")}
        }
    }
    func settingsImport(_ file:URL){
        guard !working else{return};working=true
        Task{
            defer{working=false}
            do{
                let archive=try await Task.detached{try ArchivePolicy.read(file)}.value
                var prefs=archive.preferences
                // Never start network requests from an imported file until the user enables scheduling.
                prefs.playlistRefresh.autoEnabled=false;prefs.playlistRefresh.refreshOnLaunch=false
                var proposedEPG=epgLibrary,proposedCaches=epgCaches,proposedGuide=guide,managed=epgManaged
                var files:[String:Data]=[:],removing=Set<String>()
                if !archive.epgFiles.isEmpty{
                    let priorNames=Set(epgLibrary.sources.map(ArchivePolicy.cacheName))
                    if let data=archive.epgFiles["EPG/epg-sources.json"]{
                        proposedEPG=try JSONDecoder().decode(EPGSourceLibrary.self,from:data)
                        for i in proposedEPG.sources.indices{proposedEPG.sources[i].configuration.autoEnabled=false}
                        proposedCaches=[:]
                        for entry in proposedEPG.sources{
                            let name=ArchivePolicy.cacheName(entry)
                            if let bytes=archive.epgFiles[name]{proposedCaches[entry.id]=try JSONDecoder().decode(Guide.self,from:bytes);files[name]=bytes}
                        }
                        proposedGuide=try proposedEPG.combine(caches:proposedCaches);managed=true
                        files["EPG/epg-sources.json"]=try JSONEncoder().encode(proposedEPG)
                        removing=priorNames.subtracting(files.keys)
                    }else if let data=archive.epgFiles["guide.json"]{
                        proposedGuide=try JSONDecoder().decode(Guide.self,from:data)
                        proposedEPG=EPGSourceLibrary();proposedCaches=[:];managed=false
                        files["guide.json"]=data;removing=priorNames.union(["EPG/epg-sources.json"])
                    }
                }
                files["library-local.json"]=try JSONEncoder().encode(archive.library)
                files["preferences.json"]=try JSONEncoder().encode(prefs)
                let transaction=LocalSettingsTransaction(root:root,allowedFiles:Set(files.keys).union(removing))
                let writes=files,deletions=removing
                _ = try await Task.detached{try transaction.replace(files:writes,removing:deletions)}.value
                captionTask?.cancel();captionEnabled=false;await captions.stop();engine.stop()
                library=archive.library;preferences=prefs;epgLibrary=proposedEPG;epgCaches=proposedCaches;guide=proposedGuide;epgManaged=managed
                profileReadable=true;preferencesReadable=true;epgReadable=true;guideReadable=true
                captionPreferences=prefs.captionDisplayData.flatMap{try? JSONDecoder().decode(CaptionDisplayPreferences.self,from:$0)} ?? .init()
                if let source=prefs.sourceLanguage{sourceLanguage=source};if let target=prefs.targetLanguage{targetLanguage=target}
                groupedTranslation=prefs.groupedTranslation ?? true;refine=prefs.refine ?? false
                engine.setDecoder(library.decoder);engine.setVolume(library.volume);engine.reconnect=library.reconnect;applyPlayerPreferences()
                route="home";sourceID=nil;error=l.t("settingsImportDone")
            }catch{self.error=l.t("settingsImportFailed")}
        }
    }
    func resetLocalSettings(){
        guard !working else{return};working=true
        Task{
            defer{working=false}
            do{
                let freshLibrary=Library(),freshPrefs=AppPreferences(),freshEPG=EPGSourceLibrary(),freshGuide=Guide()
                let files=["library-local.json":try JSONEncoder().encode(freshLibrary),
                           "preferences.json":try JSONEncoder().encode(freshPrefs),
                           "guide.json":try JSONEncoder().encode(freshGuide),
                           "EPG/epg-sources.json":try JSONEncoder().encode(freshEPG)]
                let removing=Set(epgLibrary.sources.map(ArchivePolicy.cacheName))
                let tx=LocalSettingsTransaction(root:root,allowedFiles:Set(files.keys).union(removing))
                _ = try await Task.detached{try tx.replace(files:files,removing:removing)}.value
                captionTask?.cancel();captionEnabled=false;await captions.stop();engine.stop()
                library=freshLibrary;preferences=freshPrefs;captionPreferences = .init()
                epgLibrary=freshEPG;epgCaches=[:];guide=freshGuide;epgManaged=true
                profileReadable=true;guideReadable=true;preferencesReadable=true;epgReadable=true
                sourceLanguage="ja-JP";targetLanguage="ko-KR";groupedTranslation=true;refine=false
                route="home";sourceID=nil;engine.setVolume(library.volume);engine.setDecoder(library.decoder);engine.reconnect=library.reconnect;applyPlayerPreferences()
                error=l.t("settingsResetDone")
            }catch{self.error=l.t("settingsResetFailed")}
        }
    }
    func clearAppCaches(_ categories:Set<AppCacheCategory>,confirmed:Bool){
        guard confirmed,!working else{return};working=true
        Task{
            defer{working=false}
            do{
                let manager=AppCacheManager(root:root)
                _=try await Task.detached{try manager.clear(categories,confirmed:true)}.value
                if categories.contains(.epg),epgManaged{
                    epgCaches=[:]
                    var state=epgLibrary
                    for i in state.sources.indices{let old=state.sources[i].configuration;state.sources[i].configuration=EPGRefreshConfiguration(source:old.source,autoEnabled:old.autoEnabled,intervalHours:old.intervalHours)}
                    try epgStore.save(state);epgLibrary=state;guide=try state.combine(caches:[:])
                }
                error=l.t("cacheClearDone")
            }catch{self.error=l.t("cacheClearFailed")}
        }
    }
}
@MainActor private final class DataSettingsState:ObservableObject{
    @Published var pendingImport:URL?
    @Published var confirmImport=false
    @Published var confirmReset=false
    @Published var confirmClear=false
    @Published var selected:Set<AppCacheCategory>=[]
    @Published var usage:[AppCacheUsage]=[]
}
struct DataSettingsPanel:View{
    @ObservedObject var m:VIONModel
    @StateObject private var state=DataSettingsState()
    private var l:L10n{m.l}
    private func categoryName(_ c:AppCacheCategory)->String{switch c{case .logos:l.t("cacheLogos");case .thumbnails:l.t("cacheThumbnails");case .epg:l.t("epg")}}
    private func updateUsage(){let manager=AppCacheManager(root:m.root);Task{state.usage=(try? await Task.detached{try manager.usage()}.value) ?? []}}
    var body:some View{
        VIONCard{VStack(alignment:.leading,spacing:10){
            Text(l.t("settingsData")).font(.headline)
            Text(l.t("settingsExportPrivacy")).font(.caption).foregroundStyle(VIONTheme.muted)
            HStack{
                Button(l.t("settingsExport")){m.settingsExport()}.disabled(m.working)
                Button(l.t("settingsImport")){
                    let panel=NSOpenPanel();panel.canChooseFiles=true;panel.canChooseDirectories=false;panel.allowedContentTypes=[.json]
                    if panel.runModal() == .OK,let url=panel.url{state.pendingImport=url;state.confirmImport=true}
                }.disabled(m.working)
                Button(l.t("settingsReset"),role:.destructive){state.confirmReset=true}.disabled(m.working)
            }
            HStack{Text(l.t("cacheSize")).font(.subheadline.bold());Button(l.t("refresh")){updateUsage()}}
            ForEach(state.usage,id:\.category){row in
                Toggle(categoryName(row.category)+" · "+ByteCountFormatter.string(fromByteCount:row.bytes,countStyle:.file),isOn:Binding(get:{state.selected.contains(row.category)},set:{if $0{state.selected.insert(row.category)}else{state.selected.remove(row.category)}}))
            }
            Button(l.t("cacheClear"),role:.destructive){state.confirmClear=true}.disabled(state.selected.isEmpty || m.working)
        }}
        .task{updateUsage()}
        .onChange(of:m.working){_,busy in if !busy{updateUsage()}}
        .confirmationDialog(l.t("settingsImportConfirm"),isPresented:$state.confirmImport,titleVisibility:.visible){Button(l.t("settingsImport"),role:.destructive){if let url=state.pendingImport{m.settingsImport(url)};state.pendingImport=nil};Button(l.t("cancel"),role:.cancel){state.pendingImport=nil}}
        .confirmationDialog(l.t("settingsResetConfirm"),isPresented:$state.confirmReset,titleVisibility:.visible){Button(l.t("settingsReset"),role:.destructive){m.resetLocalSettings()};Button(l.t("cancel"),role:.cancel){}}
        .confirmationDialog(l.t("cacheClearConfirm"),isPresented:$state.confirmClear,titleVisibility:.visible){Button(l.t("cacheClear"),role:.destructive){m.clearAppCaches(state.selected,confirmed:true);state.selected=[]};Button(l.t("cancel"),role:.cancel){}}
    }
}
