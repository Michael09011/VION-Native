// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Strict stable semantic version. Prerelease/build suffixes and malformed versions are rejected.
public struct ReleaseVersion:Equatable,Comparable,Hashable,Sendable,CustomStringConvertible {
    public let major:Int,minor:Int,patch:Int
    public init?(_ text:String){
        let value=text.hasPrefix("v") ? String(text.dropFirst()):text
        let components=value.split(separator:".",omittingEmptySubsequences:false)
        guard components.count==3 else{return nil}
        var parsed:[Int]=[]
        for part in components{
            guard !part.isEmpty,part.count<=9,part.utf8.allSatisfy({(48...57).contains($0)}),
                  part=="0" || part.first != "0",let number=Int(part) else{return nil}
            parsed.append(number)
        }
        major=parsed[0];minor=parsed[1];patch=parsed[2]
    }
    public var description:String{"\(major).\(minor).\(patch)"}
    public static func <(lhs:Self,rhs:Self)->Bool{
        if lhs.major != rhs.major{return lhs.major<rhs.major}
        if lhs.minor != rhs.minor{return lhs.minor<rhs.minor}
        return lhs.patch<rhs.patch
    }
}
public enum ReleaseUpdateError:String,Error,LocalizedError,Equatable,Sendable {
    case invalidVersion,invalidRelease,missingAsset,invalidAsset,invalidDigest,invalidManifest,integrityMismatch,unexpectedSize,unsafeURL,tooLarge,networkUnavailable,storageUnavailable,unsupported
    public var errorDescription:String?{ // Stable codes; never include URLs, signed queries, server text or local file paths.
        switch self{
        case .invalidVersion:"Invalid stable version"
        case .invalidRelease:"Invalid or non-stable release"
        case .missingAsset:"Required release asset missing"
        case .invalidAsset:"Invalid release asset"
        case .invalidDigest:"Required SHA-256 digest missing or invalid"
        case .invalidManifest:"Invalid SHA-256 manifest"
        case .integrityMismatch:"Release integrity verification failed"
        case .unexpectedSize:"Release size verification failed"
        case .unsafeURL:"Unapproved release URL or redirect"
        case .tooLarge:"Release response exceeds size limit"
        case .networkUnavailable:"Release request failed"
        case .storageUnavailable:"Update file could not be safely stored"
        case .unsupported:"Update verification is unsupported here"
        }
    }
}
public struct ReleaseAsset:Equatable,Sendable{
    public let name:String
    public let size:Int64
    public let sha256:String
    public let url:URL
}
public struct ReleaseCandidate:Equatable,Sendable{
    public let version:ReleaseVersion
    public let tag:String
    public let releaseURL:URL
    public let installer:ReleaseAsset
    public let manifest:ReleaseAsset
}
public enum ReleaseUpdateResult:Equatable,Sendable{
    case current(latest:ReleaseVersion)
    case available(ReleaseCandidate)
}
public enum ReleaseUpdatePolicy {
    public static let dailyInterval:TimeInterval=24*60*60
    /// Record the attempt (including failures) before the actual network request; never auto-download.
    public static func shouldCheckAutomatically(enabled:Bool,lastAttempt:Date?,now:Date=Date())->Bool{
        guard enabled,now.timeIntervalSinceReferenceDate.isFinite else{return false}
        guard let lastAttempt else{return true}
        let elapsed=now.timeIntervalSince(lastAttempt)
        return elapsed.isFinite && elapsed>=dailyInterval
    }
}
public enum ReleaseDownloadPhase:String,Sendable{case manifest,installer,verifying}
public struct ReleaseDownloadProgress:Equatable,Sendable{
    public let phase:ReleaseDownloadPhase
    public let receivedBytes:Int64
    public let totalBytes:Int64
    public var fractionCompleted:Double?{totalBytes>0 ? min(1,max(0,Double(receivedBytes)/Double(totalBytes))):nil}
}
public struct VerifiedReleaseDownload:Equatable,Sendable{
    public let fileURL:URL
    public let candidate:ReleaseCandidate
}
/// Fixed first-party repository and canonical URLs. No arbitrary endpoint, token, or fallback.
public enum ReleaseUpdateMetadata{
    public static let repository="Michael09011/VION-Native"
    public static let latestURL=URL(string:"https://api.github.com/repos/\(repository)/releases/latest")!
    public static let maxMetadataBytes=1_048_576
    public static let maxManifestBytes=65_536
    public static let maxInstallerBytes:Int64=512*1024*1024
    public static let manifestName="SHA256SUMS.txt"
    private static let assetHosts:Set<String>=["release-assets.githubusercontent.com","objects.githubusercontent.com","github-releases.githubusercontent.com"]
    private struct WireRelease:Decodable{
        let tag_name:String
        let html_url:String
        let draft:Bool
        let prerelease:Bool
        let assets:[WireAsset]
    }
    private struct WireAsset:Decodable{
        let name:String
        let size:Int64
        let digest:String?
        let browser_download_url:String
        let state:String
    }
    public static func installerName(for version:ReleaseVersion)->String{"VION-Native-\(version)-arm64.dmg"}
    private static func assetURL(tag:String,name:String)->URL{URL(string:"https://github.com/\(repository)/releases/download/\(tag)/\(name)")!}
    private static func releaseURL(tag:String)->URL{URL(string:"https://github.com/\(repository)/releases/tag/\(tag)")!}
    private static func safeHTTPS(_ url:URL)->URLComponents?{
        guard let c=URLComponents(url:url,resolvingAgainstBaseURL:false),
              c.scheme?.lowercased()=="https",c.host != nil,c.user==nil,c.password==nil,
              c.fragment==nil,c.port==nil else{return nil}
        return c
    }
    /// Metadata cannot redirect into assets, alternate repositories, HTTP, or third-party hosts.
    public static func isAllowedMetadataURL(_ url:URL)->Bool{
        safeHTTPS(url) != nil && url.absoluteString==latestURL.absoluteString
    }
    /// The unsigned initial URL must be the exact release path. Only GitHub-owned, exact
    /// CDN hosts may serve its redirect (query may carry GitHub's short-lived signed URL).
    public static func isAllowedAssetURL(_ url:URL,asset:ReleaseAsset)->Bool{
        guard let c=safeHTTPS(url),let host=c.host?.lowercased() else{return false}
        if host=="github.com"{return url.absoluteString==asset.url.absoluteString}
        guard assetHosts.contains(host),!c.path.isEmpty,c.path.hasPrefix("/") else{return false}
        return true
    }
    private static func digestString(_ value:String?)->String?{
        guard let value,value.hasPrefix("sha256:") else{return nil}
        let hash=String(value.dropFirst(7))
        return validHex(hash) ? hash.lowercased():nil
    }
    static func validHex(_ text:String)->Bool{
        text.utf8.count==64 && text.utf8.allSatisfy({(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)})
    }
    private static func parseAsset(_ asset:WireAsset,tag:String,expectedName:String,maxSize:Int64)throws->ReleaseAsset{
        guard asset.name==expectedName,asset.state=="uploaded",asset.size>0,asset.size<=maxSize else{throw ReleaseUpdateError.invalidAsset}
        let canonical=assetURL(tag:tag,name:expectedName)
        guard asset.browser_download_url==canonical.absoluteString else{throw ReleaseUpdateError.unsafeURL}
        guard let digest=digestString(asset.digest) else{throw ReleaseUpdateError.invalidDigest}
        return .init(name:expectedName,size:asset.size,sha256:digest,url:canonical)
    }
    public static func parseLatest(_ data:Data)throws->ReleaseCandidate{
        guard data.count<=maxMetadataBytes else{throw ReleaseUpdateError.tooLarge}
        guard let wire=try? JSONDecoder().decode(WireRelease.self,from:data),!wire.draft,!wire.prerelease,wire.assets.count<=128 else{throw ReleaseUpdateError.invalidRelease}
        guard let version=ReleaseVersion(wire.tag_name),wire.tag_name==version.description || wire.tag_name=="v"+version.description else{throw ReleaseUpdateError.invalidVersion}
        let canonical=releaseURL(tag:wire.tag_name)
        guard wire.html_url==canonical.absoluteString else{throw ReleaseUpdateError.unsafeURL}
        let installer=wire.assets.filter{$0.name==installerName(for:version)}
        let manifest=wire.assets.filter{$0.name==manifestName}
        guard installer.count==1,manifest.count==1 else{throw ReleaseUpdateError.missingAsset}
        return try .init(version:version,tag:wire.tag_name,releaseURL:canonical,
                         installer:parseAsset(installer[0],tag:wire.tag_name,expectedName:installerName(for:version),maxSize:maxInstallerBytes),
                         manifest:parseAsset(manifest[0],tag:wire.tag_name,expectedName:manifestName,maxSize:Int64(maxManifestBytes)))
    }
    public static func compare(currentVersion:String,candidate:ReleaseCandidate)throws->ReleaseUpdateResult{
        guard let current=ReleaseVersion(currentVersion) else{throw ReleaseUpdateError.invalidVersion}
        return candidate.version>current ? .available(candidate):.current(latest:candidate.version)
    }
    /// GNU/BSD shasum format: exactly 64 hexadecimal digits, whitespace, optional '*', and a safe
    /// plain filename. Reject malformed/duplicate rows, paths, and missing or mismatching DMG hashes.
    public static func verifyManifest(_ data:Data,for candidate:ReleaseCandidate)throws{
        guard !data.isEmpty,data.count<=maxManifestBytes,let text=String(data:data,encoding:.utf8) else{throw ReleaseUpdateError.invalidManifest}
        // Split ASCII LF bytes so CRLF is identical across Darwin and Linux Foundation.
        let lines=text.utf8.split(separator:0x0A,omittingEmptySubsequences:false)
        guard lines.count<=256 else{throw ReleaseUpdateError.invalidManifest}
        var rows:[String:String]=[:]
        for raw in lines{
            let trimmed=raw.last==0x0D ? raw.dropLast():raw[...]
            let line=String(decoding:trimmed,as:UTF8.self)
            if line.isEmpty{continue}
            guard line.count>=66 else{throw ReleaseUpdateError.invalidManifest}
            let hash=String(line.prefix(64))
            guard validHex(hash) else{throw ReleaseUpdateError.invalidManifest}
            let tail=line.dropFirst(64)
            guard let first=tail.first,first==" " || first=="\t" else{throw ReleaseUpdateError.invalidManifest}
            var name=tail.drop(while:{$0==" " || $0=="\t"})
            if name.first=="*"{name=name.dropFirst()}
            guard !name.isEmpty,name.utf8.count<=255,name.utf8.allSatisfy({(48...57).contains($0)||(65...90).contains($0)||(97...122).contains($0)||[45,46,95].contains($0)}),
                  name.first != ".",!name.contains(".."),rows[String(name)]==nil else{throw ReleaseUpdateError.invalidManifest}
            rows[String(name)] = hash.lowercased()
        }
        guard let hash=rows[candidate.installer.name] else{throw ReleaseUpdateError.invalidManifest}
        guard hash==candidate.installer.sha256 else{throw ReleaseUpdateError.integrityMismatch}
    }
}
#if canImport(CryptoKit)
/// Bounded, cancellation-aware HTTPS streaming with a single use per request.
/// File payloads are written and hashed incrementally; no DMG-sized allocation in memory.
private final class UpdaterTransfer:NSObject,URLSessionDataDelegate,@unchecked Sendable {
    struct Result:Sendable{let data:Data;let bytes:Int64;let sha256:String}
    private let lock=NSLock()
    private let maxBytes:Int64,exactBytes:Int64?
    private let metadata:Bool
    private let policy:@Sendable(URL)->Bool
    private let progress:@Sendable(Int64)->Void
    private var file:FileHandle?
    private var buffered=Data(),hasher=SHA256(),received:Int64=0,redirects=0
    private var responseOK=false,closed=false,wasCancelled=false
    private var failure:ReleaseUpdateError?
    private var continuation:CheckedContinuation<Result,Error>?
    private var session:URLSession?,task:URLSessionDataTask?
    init(maxBytes:Int64,exactBytes:Int64?=nil,metadata:Bool=false,file:FileHandle?=nil,policy:@escaping @Sendable(URL)->Bool,progress:@escaping @Sendable(Int64)->Void={_ in}){
        self.maxBytes=maxBytes;self.exactBytes=exactBytes;self.metadata=metadata;self.file=file;self.policy=policy;self.progress=progress
    }
    func fetch(_ url:URL)async throws->Result{
        guard policy(url) else{throw ReleaseUpdateError.unsafeURL}
        return try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation{ c in
                lock.lock()
                if Task.isCancelled || wasCancelled{lock.unlock();try? file?.close();c.resume(throwing:CancellationError());return}
                guard continuation==nil,!closed else{lock.unlock();c.resume(throwing:ReleaseUpdateError.networkUnavailable);return}
                continuation=c
                let cfg=URLSessionConfiguration.ephemeral
                cfg.timeoutIntervalForRequest=20
                cfg.timeoutIntervalForResource=maxBytes<=Int64(ReleaseUpdateMetadata.maxMetadataBytes) ? 45:900
                cfg.httpShouldSetCookies=false;cfg.httpCookieStorage=nil;cfg.urlCredentialStorage=nil
                cfg.urlCache=nil;cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
                let s=URLSession(configuration:cfg,delegate:self,delegateQueue:nil)
                session=s
                var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
                request.httpMethod="GET";request.setValue("identity",forHTTPHeaderField:"Accept-Encoding")
                request.setValue("VION-Native-Updater",forHTTPHeaderField:"User-Agent")
                if metadata{request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")}
                let t=s.dataTask(with:request);task=t;t.resume()
                lock.unlock()
            }
        },onCancel:{
            self.lock.lock();self.wasCancelled=true;let t=self.task;self.lock.unlock();t?.cancel()
        })
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping @Sendable(URLSession.ResponseDisposition)->Void){
        lock.lock()
        guard !wasCancelled,let http=response as? HTTPURLResponse,http.statusCode==200,
              let url=response.url,policy(url) else{
            failure = .networkUnavailable;lock.unlock();completionHandler(.cancel);return
        }
        if let encoding=http.value(forHTTPHeaderField:"Content-Encoding"),encoding.lowercased() != "identity" {
            failure = .unexpectedSize;lock.unlock();completionHandler(.cancel);return
        }
        let length=response.expectedContentLength
        guard length<0 || length<=maxBytes else{failure = .tooLarge;lock.unlock();completionHandler(.cancel);return}
        if let exactBytes,length>=0,length != exactBytes{failure = .unexpectedSize;lock.unlock();completionHandler(.cancel);return}
        responseOK=true;lock.unlock();completionHandler(.allow)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data){
        lock.lock()
        let count=Int64(data.count)
        guard responseOK,!wasCancelled,failure==nil,count<=maxBytes-received,
              exactBytes.map({count<=$0-received}) ?? true else{
            if !wasCancelled{failure = .tooLarge};lock.unlock();dataTask.cancel();return
        }
        do {
            if let file{try file.write(contentsOf:data)}else{buffered.append(data)}
            hasher.update(data:data);received+=count
            let value=received;lock.unlock();progress(value)
        }catch{failure = .storageUnavailable;lock.unlock();dataTask.cancel()}
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable(URLRequest?)->Void){
        lock.lock();redirects+=1
        guard !wasCancelled,redirects<=4,let url=request.url,policy(url) else{failure = .unsafeURL;lock.unlock();completionHandler(nil);return}
        var safe=request
        safe.httpMethod="GET";safe.httpBody=nil
        safe.setValue(nil,forHTTPHeaderField:"Authorization");safe.setValue(nil,forHTTPHeaderField:"Cookie");safe.setValue(nil,forHTTPHeaderField:"Referer")
        safe.setValue("identity",forHTTPHeaderField:"Accept-Encoding");safe.httpShouldHandleCookies=false
        lock.unlock();completionHandler(safe)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
        lock.lock()
        guard !closed else{lock.unlock();return};closed=true
        if let file{do{try file.close()}catch{failure = .storageUnavailable}};file=nil
        let c=continuation;continuation=nil
        let result:Swift.Result<Result,Error>
        if wasCancelled{result = .failure(CancellationError())}
        else if let failure{result = .failure(failure)}
        else if error != nil || !responseOK{result = .failure(ReleaseUpdateError.networkUnavailable)}
        else if received<=0 || (exactBytes != nil && received != exactBytes!){result = .failure(ReleaseUpdateError.unexpectedSize)}
        else{result = .success(.init(data:buffered,bytes:received,sha256:hasher.finalize().map{String(format:"%02x",$0)}.joined()))}
        self.session=nil;self.task=nil
        lock.unlock();c?.resume(with:result);session.finishTasksAndInvalidate()
    }
}
public enum ReleaseUpdater{
    public static func check(currentVersion:String)async throws->ReleaseUpdateResult{
        guard ReleaseVersion(currentVersion) != nil else{throw ReleaseUpdateError.invalidVersion}
        let response=try await UpdaterTransfer(maxBytes:Int64(ReleaseUpdateMetadata.maxMetadataBytes),metadata:true,policy:ReleaseUpdateMetadata.isAllowedMetadataURL).fetch(ReleaseUpdateMetadata.latestURL)
        return try ReleaseUpdateMetadata.compare(currentVersion:currentVersion,candidate:ReleaseUpdateMetadata.parseLatest(response.data))
    }
    public static func download(_ candidate:ReleaseCandidate,to directory:URL,progress:@escaping @Sendable(ReleaseDownloadProgress)->Void={_ in})async throws->VerifiedReleaseDownload{
        // Candidate can only be made by fixed-repository strict metadata parser.
        guard candidate.installer.name==ReleaseUpdateMetadata.installerName(for:candidate.version),
              candidate.manifest.name==ReleaseUpdateMetadata.manifestName else{throw ReleaseUpdateError.invalidAsset}
        try Task.checkCancellation()
        let m=candidate.manifest,i=candidate.installer
        progress(.init(phase:.manifest,receivedBytes:0,totalBytes:m.size))
        let manifest=try await UpdaterTransfer(maxBytes:Int64(ReleaseUpdateMetadata.maxManifestBytes),exactBytes:m.size,policy:{ReleaseUpdateMetadata.isAllowedAssetURL($0,asset:m)},progress:{progress(.init(phase:.manifest,receivedBytes:$0,totalBytes:m.size))}).fetch(m.url)
        guard manifest.sha256==m.sha256 else{throw ReleaseUpdateError.integrityMismatch}
        try ReleaseUpdateMetadata.verifyManifest(manifest.data,for:candidate)
        try Task.checkCancellation()
        // A fresh private owned directory prevents overwriting any existing installer.
        guard directory.isFileURL,directory.path.hasPrefix("/"),directory.lastPathComponent=="Updates" else{throw ReleaseUpdateError.storageUnavailable}
        let fm=FileManager.default
        let child=directory.appendingPathComponent("VION-Update-"+UUID().uuidString,isDirectory:true)
        do{
            let parent=directory.deletingLastPathComponent()
            if let kind=try LocalFileSafety.type(at:parent){guard kind == .typeDirectory else{throw ReleaseUpdateError.storageUnavailable}}
            if let kind=try LocalFileSafety.type(at:directory){guard kind == .typeDirectory else{throw ReleaseUpdateError.storageUnavailable}}
            else{try fm.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])}
            let info=try directory.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard info.isDirectory==true,info.isSymbolicLink != true else{throw ReleaseUpdateError.storageUnavailable}
            try fm.createDirectory(at:child,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        }catch{throw ReleaseUpdateError.storageUnavailable}
        var keep=false;defer{if !keep{try? fm.removeItem(at:child)}}
        let partial=child.appendingPathComponent("installer.partial")
        guard fm.createFile(atPath:partial.path,contents:nil,attributes:[.posixPermissions:0o600]),
              let handle=try? FileHandle(forWritingTo:partial) else{throw ReleaseUpdateError.storageUnavailable}
        defer{try? handle.close()}
        progress(.init(phase:.installer,receivedBytes:0,totalBytes:i.size))
        let installer=try await UpdaterTransfer(maxBytes:ReleaseUpdateMetadata.maxInstallerBytes,exactBytes:i.size,file:handle,policy:{ReleaseUpdateMetadata.isAllowedAssetURL($0,asset:i)},progress:{progress(.init(phase:.installer,receivedBytes:$0,totalBytes:i.size))}).fetch(i.url)
        try Task.checkCancellation()
        progress(.init(phase:.verifying,receivedBytes:installer.bytes,totalBytes:i.size))
        guard installer.sha256==i.sha256,installer.bytes==i.size else{throw ReleaseUpdateError.integrityMismatch}
        let final=child.appendingPathComponent(i.name)
        do{try fm.moveItem(at:partial,to:final)}catch{throw ReleaseUpdateError.storageUnavailable}
        // Verify the actual file on disk before a verified path is returned.
        let verified=VerifiedReleaseDownload(fileURL:final,candidate:candidate)
        _ = try await reverify(verified)
        try Task.checkCancellation()
        keep=true;return verified
    }
    /// Rehash the local regular, non-symlink file before explicit user-controlled opening.
    /// Returns a URL only; does not launch, mount or install anything.
    public static func reverify(_ download:VerifiedReleaseDownload)async throws->URL{
        let worker=Task.detached{()throws->URL in
            let url=download.fileURL,asset=download.candidate.installer
            do {
                guard url.isFileURL,url.lastPathComponent==asset.name,
                      let kind=try LocalFileSafety.type(at:url),kind == .typeRegular else{throw ReleaseUpdateError.storageUnavailable}
                let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                guard info.isRegularFile==true,info.isSymbolicLink != true,
                      let size=info.fileSize,Int64(size)==asset.size,asset.size<=ReleaseUpdateMetadata.maxInstallerBytes else{throw ReleaseUpdateError.unexpectedSize}
                let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
                var hasher=SHA256(),bytes:Int64=0
                while true{
                    try Task.checkCancellation()
                    guard let chunk=try handle.read(upToCount:1024*1024),!chunk.isEmpty else{break}
                    guard Int64(chunk.count)<=asset.size-bytes else{throw ReleaseUpdateError.tooLarge}
                    bytes+=Int64(chunk.count);hasher.update(data:chunk)
                }
                let hash=hasher.finalize().map{String(format:"%02x",$0)}.joined()
                guard bytes==asset.size,hash==asset.sha256 else{throw ReleaseUpdateError.integrityMismatch}
                return url
            }catch let reason as ReleaseUpdateError{throw reason}
            catch is CancellationError{throw CancellationError()}
            catch{throw ReleaseUpdateError.storageUnavailable}
        }
        return try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
    }
}
#endif
