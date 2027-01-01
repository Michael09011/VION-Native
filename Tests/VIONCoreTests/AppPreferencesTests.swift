// SPDX-License-Identifier: GPL-3.0-or-later
import Testing
import Foundation
@testable import VIONCore

struct AppPreferencesTests {
    private func temporary()throws->URL{
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("vion-prefs-test-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        return root
    }
    @Test func refreshScheduleAndLaunch()throws{
        let t=Date(timeIntervalSince1970:10_000)
        var prefs=PlaylistRefreshPreferences(autoEnabled:true,intervalHours:2,refreshOnLaunch:true)
        #expect(prefs.dueIDs(["a","a","b"],at:t)==["a","b"])
        prefs.recordAttempt(id:"a",at:t)
        #expect(!prefs.dueIDs(["a"],at:t.addingTimeInterval(30)).contains("a"))
        prefs.recordSuccess(id:"a",at:t.addingTimeInterval(1),added:1,removed:0,retained:2,skipped:0,changed:1,duplicates:2)
        #expect(prefs.statusByPlaylistID["a"]?.lastSucceeded==true)
        #expect(prefs.dueIDs(["a"],at:t.addingTimeInterval(300)).isEmpty)
        #expect(prefs.dueIDs(["a"],at:t.addingTimeInterval(300),onLaunch:true)==["a"])
        #expect(prefs.dueIDs(["a"],at:t.addingTimeInterval(7201))==["a"])
        prefs.autoEnabled=false
        #expect(prefs.dueIDs(["a"],at:t.addingTimeInterval(7201)).isEmpty)
        #expect(prefs.dueIDs(["a"],at:t.addingTimeInterval(7201),onLaunch:true)==["a"])
        prefs.prune(validIDs:[])
        #expect(prefs.statusByPlaylistID.isEmpty)
    }
    @Test func backoffBoundedAndResets(){
        let t=Date(timeIntervalSince1970:1000)
        var prefs=PlaylistRefreshPreferences(autoEnabled:true,intervalHours:1,refreshOnLaunch:true)
        prefs.recordAttempt(id:"s",at:t);prefs.recordFailure(id:"s",at:t.addingTimeInterval(1))
        #expect(prefs.statusByPlaylistID["s"]?.lastSucceeded==false)
        #expect(prefs.nextRefresh(id:"s",at:t)==t.addingTimeInterval(61))
        #expect(prefs.dueIDs(["s"],at:t.addingTimeInterval(30),onLaunch:true).isEmpty)
        for i in 1...8 {
            let now=t.addingTimeInterval(Double(i*3600))
            prefs.recordAttempt(id:"s",at:now);prefs.recordFailure(id:"s",at:now)
        }
        #expect(prefs.retryDelay(failures:9)==3600)
        let now=t.addingTimeInterval(40_000)
        prefs.recordAttempt(id:"s",at:now);prefs.recordSuccess(id:"s",at:now,added:0,removed:0,retained:1,skipped:0)
        #expect(prefs.statusByPlaylistID["s"]?.consecutiveFailures==0)
        #expect(prefs.nextRefresh(id:"s",at:now)==now.addingTimeInterval(3600))
    }
    @Test func refreshGate()async throws{
        let gate=PlaylistRefreshGate()
        let token=try #require(await gate.claim())
        #expect(await gate.claim()==nil)
        await gate.release(UUID())
        #expect(await gate.isBusy)
        await gate.release(token)
        #expect(await gate.claim() != nil)
    }
    @Test func preferencesBackwardCompatibilityAndPermissions()throws{
        let root=try temporary();defer{try? FileManager.default.removeItem(at:root)}
        let url=root.appendingPathComponent("preferences.json"),store=AppPreferencesStore(url:url)
        #expect(try store.load()==AppPreferences())
        try Data("{}".utf8).write(to:url)
        #expect(try store.load()==AppPreferences())
        var p=AppPreferences(languageMode:.system,appearance:.light)
        p.playlistRefresh.autoEnabled=true;p.player.zoom=1.4;p.sourceLanguage="ja-JP";p.captionDisplayData=Data("{\"test\":true}".utf8)
        try store.save(p)
        #expect(try store.load()==p)
        #expect(p.language(manual:"ko",preferred:["fr-FR","ja-JP"])=="ja")
        #expect(p.language(manual:"ko",preferred:["fr-FR"])=="ko")
        let a=try FileManager.default.attributesOfItem(atPath:url.path)
        #expect((a[.posixPermissions] as? NSNumber)?.intValue==0o600)
        p.player.zoom = .infinity
        #expect(throws:(any Error).self){try store.save(p)}
    }
    @Test func archiveValidationAndLegacy()throws{
        var library=Library();library.playlists=[try PlaylistParser.direct(name:"Synthetic",url:"https://example.invalid/stream")]
        let archive=SettingsArchive(library:library,preferences:.init(),epgFiles:["EPG/epg-sources.json":Data("{}".utf8)],createdAt:Date(timeIntervalSince1970:1))
        let allow:Set<String>=["EPG/epg-sources.json"]
        let data=try archive.encoded(allowedEPGFiles:allow)
        #expect(try SettingsArchive.decode(data,allowedEPGFiles:allow)==archive)
        #expect(throws:(any Error).self){_ = try SettingsArchive.decode(data)}
        let legacy=try SettingsArchive.decode(JSONEncoder().encode(library))
        #expect(legacy.library==library);#expect(legacy.preferences==AppPreferences())
        var bad=library;bad.playlists.append(bad.playlists[0])
        #expect(throws:(any Error).self){try SettingsArchive.validateLibrary(bad)}
        bad=library;bad.playlists[0].channels[0].url="file:///etc/passwd"
        #expect(throws:(any Error).self){try SettingsArchive.validateLibrary(bad)}
        #expect(throws:(any Error).self){_ = try SettingsArchive.decode(Data("{\"version\":9,\"playlists\":[]}".utf8))}
    }
    @Test func settingsBackupRestoreAndReset()throws{
        let root=try temporary();defer{try? FileManager.default.removeItem(at:root)}
        let profile=root.appendingPathComponent("library.json"),other=root.appendingPathComponent("untouched.txt")
        let original=Data("before".utf8),new=Data("after".utf8)
        try original.write(to:profile);try Data("untouched".utf8).write(to:other)
        let tx=LocalSettingsTransaction(root:root,allowedFiles:["library.json","EPG/epg-sources.json"])
        let backup=try tx.replace(files:["library.json":new,"EPG/epg-sources.json":Data("test".utf8)])
        #expect(try Data(contentsOf:profile)==new)
        #expect(Set(try tx.resetPlan())==["library.json","EPG/epg-sources.json"])
        try tx.restore(backup)
        #expect(try Data(contentsOf:profile)==original)
        #expect(try tx.resetPlan()==["library.json"])
        #expect(throws:(any Error).self){_ = try tx.reset(confirmed:false)}
        #expect(FileManager.default.fileExists(atPath:profile.path))
        let resetValue=try tx.reset(confirmed:true);let reset=try #require(resetValue)
        #expect(!FileManager.default.fileExists(atPath:profile.path))
        #expect(try Data(contentsOf:other)==Data("untouched".utf8))
        try tx.restore(reset)
        #expect(try Data(contentsOf:profile)==original)
        #expect(throws:(any Error).self){_ = try tx.replace(files:["../escape.json":new])}
        #expect(throws:(any Error).self){_ = try tx.replace(files:["untouched.txt":new])}
    }
    @Test func cacheDeletionAndSymlinkRefusal()throws{
        let root=try temporary();defer{try? FileManager.default.removeItem(at:root)}
        let logo=root.appendingPathComponent("Cache/logos",isDirectory:true),epg=root.appendingPathComponent("EPG",isDirectory:true)
        try FileManager.default.createDirectory(at:logo,withIntermediateDirectories:true)
        try FileManager.default.createDirectory(at:epg,withIntermediateDirectories:true)
        let icon=logo.appendingPathComponent("test.bin"),cfg=epg.appendingPathComponent("epg-sources.json")
        let cache=epg.appendingPathComponent("epg-cache-"+UUID().uuidString+"-"+UUID().uuidString+".json")
        let other=root.appendingPathComponent("library.json")
        try Data(repeating:1,count:9).write(to:icon);try Data(repeating:0,count:4).write(to:cache)
        try Data("source".utf8).write(to:cfg);try Data("library".utf8).write(to:other)
        let m=AppCacheManager(root:root)
        let usage=try m.usage()
        #expect(usage.first{$0.category == .logos}?.bytes==9)
        #expect(usage.first{$0.category == .epg}?.bytes==4)
        #expect(throws:(any Error).self){_ = try m.clear([.logos],confirmed:false)}
        let link=logo.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:other)
        #expect(throws:(any Error).self){_ = try m.clear([.logos,.epg],confirmed:true)}
        #expect(FileManager.default.fileExists(atPath:cache.path))
        try FileManager.default.removeItem(at:link)
        let cleared=try m.clear([.logos,.epg],confirmed:true)
        #expect(cleared.reduce(0){$0+$1.bytes}==13)
        #expect(!FileManager.default.fileExists(atPath:cache.path))
        #expect(try Data(contentsOf:cfg)==Data("source".utf8))
        #expect(try Data(contentsOf:other)==Data("library".utf8))
    }
}
