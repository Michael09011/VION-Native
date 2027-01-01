// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import AppKit
import VIONCore
import VIONDesignSystem

@MainActor final class UpdateSettingsModel: ObservableObject {
    @Published var automatic = UserDefaults.standard.bool(forKey:"vion.update.automatic") {
        didSet { UserDefaults.standard.set(automatic,forKey:"vion.update.automatic") }
    }
    @Published private(set) var status="updateIdle"
    @Published private(set) var candidate:ReleaseCandidate?
    @Published private(set) var verified:VerifiedReleaseDownload?
    @Published private(set) var progress:ReleaseDownloadProgress?
    @Published private(set) var busy=false
    @Published private(set) var latest:String?
    @Published private(set) var lastAttempt=UserDefaults.standard.object(forKey:"vion.update.lastAttempt") as? Date
    let currentVersion=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "unknown"
    private var operation:Task<Void,Never>?
    private var generation=UUID()
    func autoCheck(){
        guard !busy,ReleaseUpdatePolicy.shouldCheckAutomatically(enabled:automatic,lastAttempt:lastAttempt) else{return}
        check()
    }
    func check(){
        guard !busy else{return}
        let token=UUID();generation=token
        busy=true;status="updateChecking";candidate=nil;verified=nil;progress=nil;latest=nil
        lastAttempt=Date();UserDefaults.standard.set(lastAttempt,forKey:"vion.update.lastAttempt")
        operation=Task{
            defer{if generation==token{busy=false;operation=nil}}
            do{
                let result=try await ReleaseUpdater.check(currentVersion:currentVersion)
                guard generation==token,!Task.isCancelled else{return}
                switch result{
                case .current(let v): latest=v.description;status="updateCurrent"
                case .available(let c): candidate=c;latest=c.version.description;status="updateAvailable"
                }
            }catch{if generation==token{status=Task.isCancelled ? "updateCancelled":"updateCheckFailed"}}
        }
    }
    func download(root:URL){
        guard !busy,let candidate else{return}
        let token=UUID();generation=token;busy=true;status="updateDownloading";progress=nil;verified=nil
        operation=Task{
            defer{if generation==token{busy=false;operation=nil}}
            do{
                let result=try await ReleaseUpdater.download(candidate,to:root.appendingPathComponent("Updates",isDirectory:true)){[weak self] value in
                    Task{@MainActor in guard let self,self.generation==token,self.busy else{return};self.progress=value}
                }
                guard generation==token,!Task.isCancelled else{return}
                verified=result;status="updateVerified"
            }catch{if generation==token{status=Task.isCancelled ? "updateCancelled":"updateDownloadFailed"}}
        }
    }
    func openVerified(){
        guard !busy,let verified else{return}
        let token=UUID();generation=token;busy=true;status="updateRechecking"
        operation=Task{
            defer{if generation==token{busy=false;operation=nil}}
            do{
                let file=try await ReleaseUpdater.reverify(verified)
                guard generation==token,!Task.isCancelled else{return}
                status=NSWorkspace.shared.open(file) ? "updateOpened":"updateOpenFailed"
            }catch{if generation==token{status=Task.isCancelled ? "updateCancelled":"updateDownloadFailed";self.verified=nil}}
        }
    }
    func cancel(){operation?.cancel()}
}

struct UpdateSettingsPanel:View{
    @ObservedObject var updater:UpdateSettingsModel
    let root:URL
    let l:L10n
    var body:some View{
        VIONCard{VStack(alignment:.leading,spacing:10){
            Text(l.t("updateTitle")).font(.headline)
            Text(l.t("updateInstalled")+": "+updater.currentVersion)
            Toggle(l.t("updateAutomatic"),isOn:$updater.automatic).onChange(of:updater.automatic){_,enabled in if enabled{updater.autoCheck()}}
            Text(l.t("updatePrivacy")).font(.caption).foregroundStyle(VIONTheme.muted)
            HStack{Text(l.t(updater.status)).foregroundStyle(VIONTheme.muted)
                if let latest=updater.latest{Text("v"+latest).fontWeight(.semibold)}
            }
            if let last=updater.lastAttempt{Text(l.t("updateLastCheck")+": "+last.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(VIONTheme.muted)}
            if let candidate=updater.candidate{
                Link(l.t("updateNotes"),destination:candidate.releaseURL)
                Text(l.t("updateSize")+": "+ByteCountFormatter.string(fromByteCount:candidate.installer.size,countStyle:.file))
                if updater.verified==nil{Button(l.t("updateDownload")){updater.download(root:root)}.disabled(updater.busy)}
            }
            if updater.busy{
                if let p=updater.progress,let fraction=p.fractionCompleted{
                    ProgressView(value:fraction){Text(l.t("updatePhase_"+p.phase.rawValue))}
                }else{ProgressView().controlSize(.small)}
                Button(l.t("cancel")){updater.cancel()}
            }
            if updater.verified != nil{
                Button(l.t("updateOpen")){updater.openVerified()}.disabled(updater.busy)
                Text(l.t("updateInstallHelp")).font(.caption).foregroundStyle(VIONTheme.muted)
            }
            Button(l.t("updateCheck")){updater.check()}.disabled(updater.busy)
        }.frame(maxWidth:.infinity,alignment:.leading)}
    }
}
