import Foundation
import Testing
@testable import VIONCore
#if canImport(CryptoKit)
import CryptoKit
#endif

struct ReleaseUpdaterTests {
    static let installerName="VION-Native-1.2.3-arm64.dmg"
    static let installerData=Data("synthetic disk image contents".utf8)
    static let installerHash="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    static let manifestHash="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    static let base="https://github.com/Michael09011/VION-Native/releases/"
    static func metadata(tag:String="v1.2.3",draft:Bool=false,prerelease:Bool=false,installerDigest:String?="sha256:"+installerHash,manifestDigest:String?="sha256:"+manifestHash,installerSize:Int64=34_238_300,installerURL:String?=nil,installerName:String=installerName,duplicate:Bool=false,includeManifest:Bool=true,releaseURL:String?=nil)throws->Data{
        var asset:[String:Any]=["name":installerName,"size":installerSize,"state":"uploaded","browser_download_url":installerURL ?? base+"download/"+tag+"/"+installerName]
        if let installerDigest{asset["digest"]=installerDigest}
        var manifest:[String:Any]=["name":"SHA256SUMS.txt","size":200,"state":"uploaded","browser_download_url":base+"download/"+tag+"/SHA256SUMS.txt"]
        if let manifestDigest{manifest["digest"]=manifestDigest}
        var assets=[asset]
        if duplicate{assets.append(asset)}
        if includeManifest{assets.append(manifest)}
        return try JSONSerialization.data(withJSONObject:["tag_name":tag,"html_url":releaseURL ?? base+"tag/"+tag,"draft":draft,"prerelease":prerelease,"assets":assets])
    }
    @Test func testStableSemanticVersion(){
        #expect(ReleaseVersion("v1.2.3")?.description=="1.2.3")
        #expect(ReleaseVersion("1.10.0")! > ReleaseVersion("1.2.9")!)
        #expect(ReleaseVersion("v2.0.0")! > ReleaseVersion("1.99.999")!)
        for bad in ["","1","1.0","1.0.0.0","01.2.3","1.02.3","1.2.03","v1.0.0-alpha","1.0.0+meta","1. 0.0","1.-1.0","１.0.0","9999999999999.2.3"]{
            #expect(ReleaseVersion(bad)==nil)
        }
    }
    @Test func testLatestOnlyWhenGreater()throws{
        let release=try ReleaseUpdateMetadata.parseLatest(Self.metadata())
        #expect(release.installer.size==34_238_300)
        #expect(release.installer.name==Self.installerName)
        #expect(try ReleaseUpdateMetadata.compare(currentVersion:"1.2.2",candidate:release) == .available(release))
        #expect(try ReleaseUpdateMetadata.compare(currentVersion:"1.2.3",candidate:release) == .current(latest:release.version))
        #expect(try ReleaseUpdateMetadata.compare(currentVersion:"3.0.0",candidate:release) == .current(latest:release.version))
        #expect(throws:ReleaseUpdateError.invalidVersion){try ReleaseUpdateMetadata.compare(currentVersion:"1.2",candidate:release)}
    }
    @Test func testRejectDraftPrereleaseInvalidOrUnverifiedAssets()throws{
        #expect(throws:ReleaseUpdateError.invalidRelease){try ReleaseUpdateMetadata.parseLatest(Self.metadata(draft:true))}
        #expect(throws:ReleaseUpdateError.invalidRelease){try ReleaseUpdateMetadata.parseLatest(Self.metadata(prerelease:true))}
        #expect(throws:ReleaseUpdateError.invalidVersion){try ReleaseUpdateMetadata.parseLatest(Self.metadata(tag:"v1.2.3-beta"))}
        #expect(throws:ReleaseUpdateError.invalidDigest){try ReleaseUpdateMetadata.parseLatest(Self.metadata(installerDigest:nil))}
        #expect(throws:ReleaseUpdateError.invalidDigest){try ReleaseUpdateMetadata.parseLatest(Self.metadata(manifestDigest:nil))}
        #expect(throws:ReleaseUpdateError.invalidDigest){try ReleaseUpdateMetadata.parseLatest(Self.metadata(installerDigest:"sha256:bad"))}
        #expect(throws:ReleaseUpdateError.missingAsset){try ReleaseUpdateMetadata.parseLatest(Self.metadata(duplicate:true))}
        #expect(throws:ReleaseUpdateError.missingAsset){try ReleaseUpdateMetadata.parseLatest(Self.metadata(includeManifest:false))}
        #expect(throws:ReleaseUpdateError.missingAsset){try ReleaseUpdateMetadata.parseLatest(Self.metadata(installerName:"VION-Native-1.2.3-x86_64.dmg"))}
        #expect(throws:ReleaseUpdateError.invalidAsset){try ReleaseUpdateMetadata.parseLatest(Self.metadata(installerSize:0))}
        #expect(throws:ReleaseUpdateError.invalidAsset){try ReleaseUpdateMetadata.parseLatest(Self.metadata(installerSize:ReleaseUpdateMetadata.maxInstallerBytes+1))}
        #expect(throws:ReleaseUpdateError.tooLarge){try ReleaseUpdateMetadata.parseLatest(Data(repeating:0,count:ReleaseUpdateMetadata.maxMetadataBytes+1))}
    }
    @Test func testRejectUntrustedURLAndRedirect()throws{
        let release=try ReleaseUpdateMetadata.parseLatest(Self.metadata())
        let asset=release.installer
        #expect(ReleaseUpdateMetadata.isAllowedAssetURL(asset.url,asset:asset))
        #expect(ReleaseUpdateMetadata.isAllowedAssetURL(URL(string:"https://release-assets.githubusercontent.com/github-production-release-asset/sample?sig=synthetic")!,asset:asset))
        #expect(ReleaseUpdateMetadata.isAllowedAssetURL(URL(string:"https://objects.githubusercontent.com/example")!,asset:asset))
        for bad in ["http://release-assets.githubusercontent.com/test","https://github.com/other/repo/releases/download/v1.2.3/"+asset.name,
                    "https://github.com.evil.invalid/example","https://release-assets.githubusercontent.com.evil.invalid/asset",
                    "https://evil.invalid/asset","https://user:pass@release-assets.githubusercontent.com/test","https://release-assets.githubusercontent.com:444/test",
                    "https://release-assets.githubusercontent.com/test#section","https://raw.githubusercontent.com/example"]{
            #expect(!ReleaseUpdateMetadata.isAllowedAssetURL(URL(string:bad)!,asset:asset))
        }
        #expect(ReleaseUpdateMetadata.isAllowedMetadataURL(ReleaseUpdateMetadata.latestURL))
        #expect(!ReleaseUpdateMetadata.isAllowedMetadataURL(URL(string:"https://api.github.com/repos/other/repo/releases/latest")!))
        #expect(throws:ReleaseUpdateError.unsafeURL){try ReleaseUpdateMetadata.parseLatest(Self.metadata(installerURL:"https://github.com/other/repo/releases/download/v1.2.3/"+asset.name))}
        #expect(throws:ReleaseUpdateError.unsafeURL){try ReleaseUpdateMetadata.parseLatest(Self.metadata(releaseURL:"https://evil.invalid/"))}
    }
    @Test func testStrictManifestAndNoAmbiguity()throws{
        let release=try ReleaseUpdateMetadata.parseLatest(Self.metadata())
        let name=release.installer.name,hash=release.installer.sha256
        try ReleaseUpdateMetadata.verifyManifest(Data((hash+"  "+name+"\n"+Self.manifestHash+"  native-sources.tar.gz\n").utf8),for:release)
        try ReleaseUpdateMetadata.verifyManifest(Data((hash.uppercased()+" *"+name+"\r\n").utf8),for:release)
        #expect(throws:ReleaseUpdateError.integrityMismatch){try ReleaseUpdateMetadata.verifyManifest(Data((Self.manifestHash+"  "+name+"\n").utf8),for:release)}
        #expect(throws:ReleaseUpdateError.invalidManifest){try ReleaseUpdateMetadata.verifyManifest(Data((hash+"  other.dmg\n").utf8),for:release)}
        #expect(throws:ReleaseUpdateError.invalidManifest){try ReleaseUpdateMetadata.verifyManifest(Data((hash+"  "+name+"\n"+hash+"  "+name+"\n").utf8),for:release)}
        #expect(throws:ReleaseUpdateError.invalidManifest){try ReleaseUpdateMetadata.verifyManifest(Data((hash+"  ../"+name+"\n").utf8),for:release)}
        #expect(throws:ReleaseUpdateError.invalidManifest){try ReleaseUpdateMetadata.verifyManifest(Data((hash+"  folder/"+name+"\n").utf8),for:release)}
        #expect(throws:ReleaseUpdateError.invalidManifest){try ReleaseUpdateMetadata.verifyManifest(Data(repeating:0,count:ReleaseUpdateMetadata.maxManifestBytes+1),for:release)}
    }
    @Test func testOptInDailyPolicy(){
        let now=Date(timeIntervalSince1970:1_800_000_000)
        #expect(!ReleaseUpdatePolicy.shouldCheckAutomatically(enabled:false,lastAttempt:nil,now:now))
        #expect(ReleaseUpdatePolicy.shouldCheckAutomatically(enabled:true,lastAttempt:nil,now:now))
        #expect(!ReleaseUpdatePolicy.shouldCheckAutomatically(enabled:true,lastAttempt:now.addingTimeInterval(-86399),now:now))
        #expect(ReleaseUpdatePolicy.shouldCheckAutomatically(enabled:true,lastAttempt:now.addingTimeInterval(-86400),now:now))
        #expect(!ReleaseUpdatePolicy.shouldCheckAutomatically(enabled:true,lastAttempt:now.addingTimeInterval(10),now:now))
    }
#if canImport(CryptoKit)
    @Test func testVerifiedLocalFileIsRehashedBeforeExposure()async throws{
        let data=Self.installerData
        let digest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
        let candidate=try ReleaseUpdateMetadata.parseLatest(Self.metadata(installerDigest:"sha256:"+digest,installerSize:Int64(data.count)))
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("VION-Synthetic-Updater-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700]);defer{try? FileManager.default.removeItem(at:root)}
        let file=root.appendingPathComponent(candidate.installer.name)
        try data.write(to:file,options:.atomic)
        let verified=VerifiedReleaseDownload(fileURL:file,candidate:candidate)
        #expect(try await ReleaseUpdater.reverify(verified)==file)
        // Same-size alteration must still fail SHA-256.
        try Data(repeating:90,count:data.count).write(to:file,options:.atomic)
        await #expect(throws:ReleaseUpdateError.integrityMismatch){try await ReleaseUpdater.reverify(verified)}
    }
#endif
}
