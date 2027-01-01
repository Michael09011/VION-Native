// SPDX-License-Identifier: GPL-3.0-or-later
#if os(macOS)
import AppKit
import SwiftUI
import OpenGL.GL3
import VIONMPVBridge
import VIONCore
import VIONPlayerKit
@MainActor public final class MPVEngine:ObservableObject {
    @Published public private(set) var state:PlaybackState = .idle
    @Published public private(set) var diagnostics=PlaybackDiagnostics()
    @Published public private(set) var failure:String?
    @Published public private(set) var channel:Channel?
    public var reconnect=true
    public var onPlaying:((Channel)->Void)?
    private var handle:OpaquePointer?
    private var timer:Timer?
    private var retry:Task<Void,Never>?
    private var retryCount=0,status:Int?
    private var generation=0
    private var observerTick=0
    public init(){handle=vion_mpv_create("videotoolbox-copy",0);if handle==nil {failure="libmpv initialization failed";state = .failed}
        timer=Timer.scheduledTimer(withTimeInterval:0.25,repeats:true){[weak self] _ in Task{@MainActor in self?.poll()}}}
    // Explicitly shut down from app lifecycle; renderer is released while its context is current.
    public func shutdown(){retry?.cancel();timer?.invalidate();if let h=handle{vion_mpv_destroy(h)};handle=nil}
    public func initializeRenderer()->Bool {guard let h=handle else{return false};return vion_mpv_renderer(h)>=0}
    public func draw(width:Int,height:Int,force:Bool)->Bool {guard let h=handle else{return false};return vion_mpv_render(h,Int32(width),Int32(height),force ? 1:0)==1}
    public func releaseRenderer(){if let h=handle{vion_mpv_release_renderer(h)}}
    public func load(_ channel:Channel){retry?.cancel();generation+=1;retryCount=0;status=nil;self.channel=channel;loadCurrent()}
    private func loadCurrent(){guard let h=handle,let c=channel,!c.url.isEmpty else{state = .failed;failure="No playable source";return}
        state = .loading;failure=nil;diagnostics=PlaybackDiagnostics()
        let headers=PlaylistParser.safeHeaders(c.headers)
        let agent=headers["User-Agent"] ?? "",ref=headers["Referer"] ?? "",origin=headers["Origin"] ?? ""
        if vion_mpv_load(h,c.url,agent,ref,origin)<0{state = .failed;failure="Unable to load stream"}
    }
    public func togglePause(){guard let h=handle else{return};_ = vion_mpv_command(h,"cycle","pause",nil)}
    public func setVolume(_ x:Double){guard let h=handle else{return};_ = vion_mpv_set(h,"volume",String(Int(max(0,min(100,x)))))}
    public func seek(_ seconds:Int){guard let h=handle else{return};_ = vion_mpv_command(h,"seek",String(seconds),"relative")}
    public func setDecoder(_ decoder:DecoderMode){guard let h=handle else{return};_ = vion_mpv_set(h,"hwdec-software-fallback",decoder == .hardwareOnly ? "no":"3");_ = vion_mpv_set(h,"hwdec",decoder.mpvValue)}
    public func stop(){generation+=1;retry?.cancel();channel=nil;state = .idle;if let h=handle{_ = vion_mpv_command(h,"stop",nil,nil)}}
    private func prop(_ name:String)->String?{guard let h=handle,let c=vion_mpv_property(h,name) else{return nil};defer{vion_mpv_free_string(c)};return String(cString:c)}
    private func poll(){
        guard let h=handle else{return}
        for _ in 0..<64{
            var reason:Int32=0,error:Int32=0,http:Int32=0
            let event=vion_mpv_event(h,&reason,&error,&http)
            if event==0{break}
            if http>=400 {status=Int(http)}
            // Values derived from the public mpv_event_id enum (file-loaded=8, end-file=7, playback-restart=21).
            if event==8 || event==21 {
                if let channel {if state != .playing {onPlaying?(channel)};state = .playing;failure=nil}
            }
            if event==7,reason==4,channel != nil { // MPV_END_FILE_REASON_ERROR
                state = .failed;failure=status.map{"HTTP \($0)"} ?? "Playback failed"
                // A numeric HTTP error is never treated as a decoder problem.
                if reconnect,let status, status != 429,let delay=RetryPolicy.delay(attempt:retryCount,failure:.transport(status:status,retryAfter:nil)){
                    let token=generation;retryCount+=1
                    retry=Task{[weak self] in try? await Task.sleep(for:.seconds(delay));guard !Task.isCancelled,let self,self.generation==token else{return};self.status=nil;self.loadCurrent()}
                }
            }
        }
        if state == .playing || state == .paused || state == .buffering {
            let paused=prop("pause")=="yes",cache=prop("paused-for-cache")=="yes"
            state=paused ? .paused:cache ? .buffering:.playing
        }
        observerTick+=1
        if observerTick%4==0 && channel != nil {
            diagnostics=PlaybackDiagnostics(videoCodec:prop("video-codec"),audioCodec:prop("audio-codec-name"),width:prop("width").flatMap(Int.init),height:prop("height").flatMap(Int.init),fps:prop("estimated-vf-fps").flatMap(Double.init),bitrate:prop("video-bitrate").flatMap(Double.init),decoder:prop("hwdec-current"))
        }
    }
}
@MainActor final class VideoSurface:NSOpenGLView {
    let engine:MPVEngine
    private var clock:Timer?
    private var ready=false
    private var wasVisible=true
    init(engine:MPVEngine){
        self.engine=engine
        let attributes:[NSOpenGLPixelFormatAttribute]=[NSOpenGLPixelFormatAttribute(NSOpenGLPFAOpenGLProfile),NSOpenGLPixelFormatAttribute(NSOpenGLProfileVersion3_2Core),NSOpenGLPixelFormatAttribute(NSOpenGLPFAColorSize),24,NSOpenGLPixelFormatAttribute(NSOpenGLPFADoubleBuffer),NSOpenGLPixelFormatAttribute(NSOpenGLPFAAccelerated),0]
        super.init(frame:.zero,pixelFormat:NSOpenGLPixelFormat(attributes:attributes))!
        wantsBestResolutionOpenGLSurface=true
    }
    required init?(coder:NSCoder){nil}
    override func prepareOpenGL(){
        clock?.invalidate();super.prepareOpenGL();openGLContext?.makeCurrentContext()
        ready=engine.initializeRenderer()
        var swap:GLint=1;openGLContext?.setValues(&swap,for:.swapInterval)
        clock=Timer.scheduledTimer(withTimeInterval:1.0/60,repeats:true){[weak self] _ in Task{@MainActor in self?.render(force:false)}}
    }
    override func draw(_ dirtyRect:NSRect){render(force:true)}
    override func reshape(){super.reshape();render(force:true)}
    private func render(force:Bool){guard ready,window != nil,let ctx=openGLContext else{return};ctx.makeCurrentContext();let b=convertToBacking(bounds)
        if engine.draw(width:Int(b.width),height:Int(b.height),force:force){ctx.flushBuffer()}
    }
    func visibilityChanged(_ visible:Bool){if visible && !wasVisible{render(force:true)};wasVisible=visible}
    func dispose(){clock?.invalidate();clock=nil;openGLContext?.makeCurrentContext();if ready{engine.releaseRenderer()};ready=false}
}
public struct MPVVideoView:NSViewRepresentable {
    public let engine:MPVEngine
    public let isVisible:Bool
    public init(engine:MPVEngine,isVisible:Bool=true){self.engine=engine;self.isVisible=isVisible}
    public func makeNSView(context:Context)->NSView{VideoSurface(engine:engine)}
    public func updateNSView(_ nsView:NSView,context:Context){(nsView as? VideoSurface)?.visibilityChanged(isVisible)}
    public static func dismantleNSView(_ nsView:NSView,coordinator:()){(nsView as? VideoSurface)?.dispose()}
}
#endif
