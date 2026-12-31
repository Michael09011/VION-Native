// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import CZlib
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum BoundedData {
    public static func read(_ file: URL, limit:Int) throws -> Data {
        guard file.isFileURL, limit>0 else {throw VIONError.denied}
        let h=try FileHandle(forReadingFrom:file);defer{try? h.close()}
        let bytes=try h.read(upToCount:limit+1) ?? Data()
        guard bytes.count<=limit else {throw VIONError.tooLarge};return bytes
    }
    public static func unpack(_ data:Data, inputLimit:Int, outputLimit:Int) throws -> Data {
        guard data.count<=inputLimit else {throw VIONError.tooLarge}
        guard data.starts(with:[0x1f,0x8b]) else {guard data.count<=outputLimit else {throw VIONError.tooLarge};return data}
        var z=z_stream()
        guard inflateInit2_(&z, 15+16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))==Z_OK else {throw VIONError.invalid("Gzip init")}
        defer{inflateEnd(&z)}
        return try data.withUnsafeBytes { input in
            z.next_in=UnsafeMutablePointer(mutating:input.bindMemory(to:Bytef.self).baseAddress)
            z.avail_in=uInt(data.count)
            var result=Data(), status:Int32=Z_OK
            var buffer=[UInt8](repeating:0,count:65536)
            let capacity=buffer.count
            repeat {
                let count=buffer.withUnsafeMutableBytes { out -> Int in
                    z.next_out=out.bindMemory(to:Bytef.self).baseAddress; z.avail_out=uInt(capacity)
                    status=inflate(&z,Z_NO_FLUSH);return capacity-Int(z.avail_out)
                }
                guard result.count+count<=outputLimit else {throw VIONError.tooLarge}
                result.append(contentsOf:buffer.prefix(count))
                guard status==Z_OK || status==Z_STREAM_END else {throw VIONError.invalid("Damaged gzip")}
                if count==0 && status != Z_STREAM_END {throw VIONError.invalid("Truncated gzip")}
            } while status != Z_STREAM_END
            guard z.avail_in==0 else {throw VIONError.invalid("Trailing gzip data")}
            return result
        }
    }
}
// Per-request URLSession delegate refuses cross-origin redirects and limits response size.
// No cookies, caches, or hidden requests. URLs are never sent to external AI.
public final class LimitedDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock=NSLock()
    private let limit:Int
    private var bytes=Data(), final:URL?, continuation:CheckedContinuation<(Data,URL),Error>?
    private var session:URLSession?, failed:Error?
    private var redirects=0
    public init(limit:Int){self.limit=limit}
    public func fetch(_ url:URL) async throws -> (Data,URL) {
        guard ["http","https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else {throw VIONError.denied}
        return try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation { continuation in
                lock.lock(); defer{lock.unlock()}
                if Task.isCancelled {continuation.resume(throwing:CancellationError());return}
                self.continuation=continuation
                let cfg=URLSessionConfiguration.ephemeral;cfg.timeoutIntervalForRequest=15;cfg.timeoutIntervalForResource=60;cfg.httpShouldSetCookies=false;cfg.urlCache=nil
                let s=URLSession(configuration:cfg,delegate:self,delegateQueue:nil);session=s
                var request=URLRequest(url:url);request.setValue("identity",forHTTPHeaderField:"Accept-Encoding");s.dataTask(with:request).resume()
            }
        },onCancel:{self.lock.lock();self.session?.invalidateAndCancel();self.lock.unlock()})
    }
    public func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping @Sendable (URLSession.ResponseDisposition)->Void) {
        lock.lock();defer{lock.unlock()}
        guard let http=response as? HTTPURLResponse,(200...299).contains(http.statusCode), response.expectedContentLength<=Int64(limit) else {failed=VIONError.invalid("Source returned an invalid response");completionHandler(.cancel);return}
        final=response.url;completionHandler(.allow)
    }
    public func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data){
        lock.lock();defer{lock.unlock()}
        guard bytes.count+data.count<=limit else {failed=VIONError.tooLarge;dataTask.cancel();return};bytes.append(data)
    }
    public func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void){
        lock.lock();defer{lock.unlock()}
        redirects+=1
        let from=response.url,to=request.url
        guard redirects<=4, ["http","https"].contains(to?.scheme?.lowercased() ?? ""), !(from?.scheme=="https" && to?.scheme=="http"), to?.host != nil else {failed=VIONError.denied;completionHandler(nil);return}
        if from?.host != to?.host, from?.user != nil || from?.password != nil || from?.query != nil {failed=VIONError.denied;completionHandler(nil);return}
        completionHandler(request)
    }
    public func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
        lock.lock();let c=continuation;continuation=nil;let err=failed ?? error;let body=bytes;let address=final;lock.unlock()
        if let err {c?.resume(throwing:err)} else if let address {c?.resume(returning:(body,address))} else {c?.resume(throwing:VIONError.empty)}
        session.finishTasksAndInvalidate()
    }
}
