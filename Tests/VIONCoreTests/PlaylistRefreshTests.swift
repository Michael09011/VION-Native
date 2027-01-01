import Testing
import Foundation
@testable import VIONCore
struct PlaylistRefreshTests{
    @Test func refreshPreservesStableIDsMetadataAndOriginalSource() throws {
        let a=try PlaylistParser.parse(Data(#"[{"id":"station","name":"Original","url":"https://example.invalid/old","headers":{"User-Agent":"provider-v1"}}]"#.utf8),name:"Named",base:URL(string:"https://example.invalid/list"))
        var l=Library();l.playlists=[a];let id=a.channels[0].id,watched=Date(timeIntervalSince1970:1000)
        l.changeChannel(id){$0.favorite=true;$0.watched=watched;$0.customName="My channel";$0.name="My channel";$0.manualHeaders=["User-Agent":"manual"];$0.headers=["User-Agent":"manual"]}
        let b=try PlaylistParser.parse(Data(#"[{"id":"station","name":"Changed","url":"https://example.invalid/new","headers":{"User-Agent":"provider-v2"}},{"id":"new","name":"New","url":"https://example.invalid/two"}]"#.utf8),name:"Other",base:URL(string:"https://example.invalid/redirect"))
        let stats=try l.replacePlaylist(b,id:a.id)
        #expect(stats.added==1 && stats.retained==1 && stats.changed==1 && stats.removed==0)
        #expect(l.playlists[0].location==a.location && l.playlists[0].name=="Named" && l.playlists[0].id==a.id)
        let c=l.channels[0]
        #expect(c.id==id && c.favorite && c.watched==watched && c.name=="My channel")
        #expect(c.url=="https://example.invalid/new" && c.providerName=="Changed")
        #expect(c.headers==["User-Agent":"manual"] && c.providerHeaders==["User-Agent":"provider-v2"])
    }
    @Test func ambiguousNamesAndConflictingIDsNeverTransfer() throws {
        var l=Library()
        let old=Channel(id:"old",name:"Same",url:"https://example.invalid/a",tvgID:"first",favorite:true)
        l.playlists=[Playlist(id:"p",name:"Original",format:"m3u",channels:[old],inspected:1)]
        let incoming=Playlist(name:"New",format:"m3u",channels:[.init(name:"Same",url:"https://example.invalid/b",tvgID:"different")],inspected:1)
        let stats=try l.replacePlaylist(incoming,id:"p")
        #expect(stats.retained==0 && stats.removed==1 && stats.added==1)
        #expect(l.channels.first?.favorite==false)
        l.playlists=[Playlist(id:"p",name:"Original",format:"m3u",channels:[old],inspected:1)]
        let duplicate=Playlist(name:"Duplicate",format:"m3u",channels:[.init(name:"Same",url:"https://example.invalid/b"),.init(name:"Same",url:"https://example.invalid/c")],inspected:2)
        let r=try l.replacePlaylist(duplicate,id:"p");#expect(r.retained==0)
    }
    @Test func emptyAndUnplayableReplacementDoesNotMutate() throws {
        var l=Library();l.playlists=[Playlist(id:"p",name:"P",format:"m3u",channels:[.init(name:"C",url:"https://example.invalid/a")],inspected:1)]
        let old=l
        #expect(throws: (any Error).self){try l.replacePlaylist(.init(name:"P",format:"m3u",channels:[],inspected:0),id:"p")}
        #expect(l==old)
        #expect(throws: (any Error).self){try l.replacePlaylist(.init(name:"P",format:"json",channels:[.init(name:"Missing",url:"")],inspected:1),id:"p")}
        #expect(l==old)
    }
    @Test func deduplicateExactOnlyAndKeepDistinctVariants() throws {
        let p=try PlaylistParser.parse(Data("#EXTM3U\n#EXTINF:-1,One\nhttps://example.invalid/live\n#EXTINF:-1,One\nhttps://example.invalid/live\n#EXTINF:-1,Two\nhttps://example.invalid/live\n".utf8),name:"Synthetic")
        #expect(p.channels.count==2 && p.duplicateCount==1 && p.inspected==3)
    }
    @Test func localFileRefreshAndFailure() async throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m3u");defer{try? FileManager.default.removeItem(at:file)}
        let before="#EXTM3U\n#EXTINF:-1 tvg-id=\"x\",Old\nhttps://example.invalid/old\n"
        try Data(before.utf8).write(to:file)
        var l=Library();var p=try PlaylistParser.parse(Data(before.utf8),name:"Local")
        p.location=file.path;l.playlists=[p]
        let id=l.channels[0].id;l.changeChannel(id){$0.favorite=true}
        try Data("#EXTM3U\n#EXTINF:-1 tvg-id=\"x\",New\nhttps://example.invalid/new\n".utf8).write(to:file)
        let incoming=try await PlaylistRefresh.fetch(p)
        let r=try l.replacePlaylist(incoming,id:p.id);#expect(r.retained==1)
        #expect(l.channels[0].id==id && l.channels[0].favorite && l.channels[0].url=="https://example.invalid/new")
        try Data("<html>error</html>".utf8).write(to:file);let old=l
        do{_ = try await PlaylistRefresh.fetch(p);Issue.record("Invalid HTML was accepted")}catch{}
        #expect(l==old)
    }
    @Test func retiredChannelMetadataReturnsOnReappearance() throws{
        var l=Library();let old=Channel(id:"old",name:"A",url:"https://example.invalid/a",tvgID:"a",favorite:true,watched:Date(timeIntervalSince1970:10))
        l.playlists=[Playlist(id:"p",name:"P",format:"m3u",channels:[old],inspected:1)]
        let other=Channel(name:"B",url:"https://example.invalid/b",tvgID:"b")
        let removed=try l.replacePlaylist(.init(name:"P",format:"m3u",channels:[other],inspected:1),id:"p")
        #expect(removed.removed==1 && l.playlists[0].retiredChannels?.first?.favorite==true)
        let restored=try l.replacePlaylist(.init(name:"P",format:"m3u",channels:[.init(name:"A",url:"https://example.invalid/a-new",tvgID:"a"),other],inspected:2),id:"p")
        #expect(restored.restored==1 && l.channels[0].id=="old" && l.channels[0].favorite && l.channels[0].watched==old.watched)
    }
    @Test func changedHostRetainsManualHeaderButDoesNotSendWithoutApproval()throws{
        var l=Library();let old=Channel(id:"old",name:"C",url:"https://a.invalid/live",tvgID:"x",headers:["Referer":"https://a.invalid/watch?token=local"],providerHeaders:[:],manualHeaders:["Referer":"https://a.invalid/watch?token=local"])
        l.playlists=[.init(id:"p",name:"P",format:"m3u",channels:[old],inspected:1)]
        let new=Channel(name:"C",url:"https://b.invalid/live",tvgID:"x",headers:["User-Agent":"fresh"],providerHeaders:["User-Agent":"fresh"])
        _=try l.replacePlaylist(.init(name:"P",format:"m3u",channels:[new],inspected:1),id:"p")
        let c=l.channels[0];#expect(c.id=="old" && c.manualHeaders==old.manualHeaders && c.manualHeadersPendingApproval==true)
        #expect(c.headers==["User-Agent":"fresh"])
    }
    @Test func profileOldMissingOptionalFieldsDecode() throws {
        let p=try PlaylistParser.parse(Data("#EXTM3U\n#EXTINF:-1,One\nhttps://example.invalid/live\n".utf8),name:"Old")
        var l=Library();l.playlists=[p]
        let raw=try JSONSerialization.jsonObject(with:JSONEncoder().encode(l)) as! [String:Any]
        var profile=raw,lists=profile["playlists"] as! [[String:Any]],channels=lists[0]["channels"] as! [[String:Any]]
        for k in ["providerID","providerName","providerHeaders","manualHeaders","customName"]{channels[0].removeValue(forKey:k)}
        lists[0]["channels"]=channels;lists[0].removeValue(forKey:"duplicateCount");profile["playlists"]=lists
        let decoded=try JSONDecoder().decode(Library.self,from:JSONSerialization.data(withJSONObject:profile))
        #expect(decoded.channels.count==1 && decoded.channels[0].providerHeaders==nil)
    }
    @Test func bulkRefreshTenThousandStableChannels()throws{
        let count=10_000
        func payload(_ suffix:String)->Data{
            Data(("#EXTM3U\n"+(0..<count).map{"#EXTINF:-1 tvg-id=\"ch\($0)\",Channel \($0)\nhttps://example.invalid/live/\($0)/"+suffix}.joined(separator:"\n")+"\n").utf8)
        }
        let clock=ContinuousClock(),start=clock.now
        let first=try PlaylistParser.parse(payload("old"),name:"Large")
        var l=Library();l.playlists=[first];let favoriteID=first.channels[123].id;l.changeChannel(favoriteID){$0.favorite=true}
        let incoming=try PlaylistParser.parse(payload("new"),name:"Large")
        let result=try l.replacePlaylist(incoming,id:first.id)
        #expect(result.retained==count && result.added==0 && result.removed==0 && result.changed==count)
        #expect(l.channels[123].id==favoriteID && l.channels[123].favorite)
        print("VION_BULK_REFRESH",count,"channels",start.duration(to:clock.now))
    }
    @Test(.enabled(if:ProcessInfo.processInfo.environment["VION_TEST_REFRESH_URL"] != nil))
    func remoteRefreshLoopback()async throws{
        let url=try #require(ProcessInfo.processInfo.environment["VION_TEST_REFRESH_URL"])
        let source=Playlist(name:"Synthetic remote",kind:"remote",location:url+"/playlist",format:"m3u",channels:[],inspected:0)
        var library=Library();let initial=try await PlaylistRefresh.fetch(source);var original=initial;original.location=source.location;library.playlists=[original]
        let id=initial.channels[0].id;library.changeChannel(id){$0.favorite=true}
        let changed=try await PlaylistRefresh.fetch(source)
        let stats=try library.replacePlaylist(changed,id:initial.id)
        #expect(stats.retained==1 && library.channels[0].id==id && library.channels[0].favorite)
        #expect(library.channels[0].url.hasSuffix("/stream-new.m3u8"))
        let before=library
        do{_ = try await PlaylistRefresh.fetch(source);Issue.record("malformed HTTP source accepted")}catch{}
        #expect(library==before)
    }

}
