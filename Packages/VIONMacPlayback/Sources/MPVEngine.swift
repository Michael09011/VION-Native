// SPDX-License-Identifier: GPL-3.0-or-later
#if os(macOS)
import AppKit
import SwiftUI
import OpenGL.GL3
import Network
import VIONMPVBridge
import VIONCore
import VIONPlayerKit
@MainActor public final class MPVEngine:ObservableObject {
    @Published public private(set) var state:PlaybackState = .idle
    @Published public private(set) var diagnostics=PlaybackDiagnostics()
    @Published public private(set) var failure:String?
    @Published public private(set) var channel:Channel?
    @Published public private(set) var aspectRatio:PlaybackAspectRatio = .original
    @Published public private(set) var audioTracks:[PlaybackTrack] = []
    @Published public private(set) var subtitleTracks:[PlaybackTrack] = []
    @Published public private(set) var selectedAudioTrack:Int64?
    @Published public private(set) var selectedSubtitleTrack:Int64?
    @Published public private(set) var zoom:Double=1
    @Published public private(set) var audioDelay:Double=0
    @Published public private(set) var subtitleDelay:Double=0
    @Published public private(set) var deinterlace:PlaybackDeinterlace = .off
    @Published public private(set) var volume:Double=100
    @Published public private(set) var muted=false
    @Published public private(set) var decoderMode:DecoderMode = .automatic
    @Published public private(set) var retryLimit:Int=RetryPolicy.maximum
    @Published public private(set) var networkTimeout:Double=10
    @Published public private(set) var stallTimeout:Double=12
    @Published public private(set) var retryAttempt:Int=0
    @Published public private(set) var retryDelay:Double?
    @Published public private(set) var networkAvailable=true
    public var reconnect=true {didSet{if !reconnect{cancelRetry()}}}
    public var onPlaying:((Channel)->Void)?
    private var handle:OpaquePointer?
    private var timer:Timer?
    private var cleanupRenderer:(()->Void)?
    private var retry:Task<Void,Never>?
    private var status:Int?,generation=0,observerTick=0
    private var expectedEntries=Set<Int64>(),activeEntry:Int64?
    private var hasPlayed=false,softwareFallback=false
    private var progressWatch=PlaybackProgressWatch(),frameWatch=FrameWatch()
    private var lastFrame:Double?,healthySince:Double?,observingVideo=false
    private var sleeping=false,resumeLive=false,userPaused=false
    private var pathMonitor:NWPathMonitor?
    private var observers:[NSObjectProtocol]=[]
    private var lastTransportFailure:FailureKind?
    private var pendingOffline=false
    public init(){
        handle=vion_mpv_create("videotoolbox-copy",0)
        if handle==nil {failure="libmpv initialization failed";state = .failed}
        timer=Timer.scheduledTimer(withTimeInterval:0.25,repeats:true){[weak self] _ in Task{@MainActor in self?.poll()}}
        let monitor=NWPathMonitor();pathMonitor=monitor
        monitor.pathUpdateHandler={[weak self] path in
            let online=path.status == .satisfied
            Task{@MainActor in self?.networkChanged(online)}
        }
        monitor.start(queue:DispatchQueue(label:"VION.NetworkPath",qos:.utility))
        let center=NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self] _ in Task{@MainActor in self?.prepareToSleep()}})
        observers.append(center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main){[weak self] _ in Task{@MainActor in self?.didWake()}})
    }
    // Explicitly shut down from app lifecycle; renderer is released while its context is current.
    public func shutdown(){
        cancelRetry();timer?.invalidate();timer=nil;pathMonitor?.cancel();pathMonitor=nil
        for observer in observers{NSWorkspace.shared.notificationCenter.removeObserver(observer)};observers=[]
        // The view's callback invalidates its own timer and makes the OpenGL
        // context current before freeing the mpv render context.
        let cleanup=cleanupRenderer;cleanupRenderer=nil;cleanup?()
        if let h=handle{vion_mpv_destroy(h)};handle=nil
    }
    public func initializeRenderer()->Bool {guard let h=handle else{return false};return vion_mpv_renderer(h)>=0}
    func registerRendererCleanup(_ cleanup:@escaping ()->Void){cleanupRenderer=cleanup}
    public func draw(width:Int,height:Int,force:Bool)->Bool {
        guard let h=handle else{return false}
        let drew=vion_mpv_render(h,Int32(width),Int32(height),force ? 1:0)==1
        if drew && !force && observingVideo{lastFrame=ProcessInfo.processInfo.systemUptime}
        return drew
    }
    public func releaseRenderer(){cleanupRenderer=nil;setVideoObservationEnabled(false);if let h=handle{vion_mpv_release_renderer(h)}}
    public func setVideoObservationEnabled(_ enabled:Bool){if observingVideo != enabled{observingVideo=enabled;lastFrame=nil;frameWatch.reset()}}
    private func apply(_ name:String,_ value:String)->Bool{guard let h=handle else{return false};return vion_mpv_set(h,name,value)>=0}
    public func setAspectRatio(_ value:PlaybackAspectRatio){
        let names=["keepaspect","video-aspect-override","panscan"]
        for name in names{
            if let v=value.mpvOptions[name],!apply(name,v){
                for n in names{if let previous=aspectRatio.mpvOptions[n]{_ = apply(n,previous)}}
                return
            }
        }
        aspectRatio=value
    }
    public func setVideoZoom(_ factor:Double){guard factor.isFinite else{return};let value=max(0.5,min(3,factor));if apply("video-zoom",String(log2(value))){zoom=value}}
    public func setAudioDelay(_ seconds:Double){guard seconds.isFinite else{return};let value=max(-10,min(10,seconds));if apply("audio-delay",String(value)){audioDelay=value}}
    public func setSubtitleDelay(_ seconds:Double){guard seconds.isFinite else{return};let value=max(-10,min(10,seconds));if apply("sub-delay",String(value)){subtitleDelay=value}}
    public func setDeinterlace(_ mode:PlaybackDeinterlace){if apply("deinterlace",mode.mpvValue){deinterlace=mode}}
    public func selectAudioTrack(_ id:Int64?){
        guard id==nil || audioTracks.contains(where:{$0.id==id}) else{return}
        if apply("aid",id.map(String.init) ?? "no"){refreshTracks()}
    }
    public func selectSubtitleTrack(_ id:Int64?){
        guard id==nil || subtitleTracks.contains(where:{$0.id==id}) else{return}
        if apply("sid",id.map(String.init) ?? "no"){refreshTracks()}
    }
    public func selectAudioAutomatic(){if apply("aid","auto"){refreshTracks()}}
    public func selectSubtitleAutomatic(){if apply("sid","auto"){refreshTracks()}}
    /// Explicit local subtitle selection; do not fetch external subtitle URLs or autoload neighbouring files.
    @discardableResult public func addExternalSubtitle(_ url:URL)->Bool {
        guard let h=handle,channel != nil,hasPlayed,url.isFileURL,url.host==nil || url.host=="" || url.host=="localhost",
              ["srt","vtt","ass","ssa","ttml"].contains(url.pathExtension.lowercased()) else{return false}
        let scoped=url.startAccessingSecurityScopedResource();defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        guard let values=try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),values.isRegularFile==true,
              let size=values.fileSize,size>0,size<=32*1024*1024 else{return false}
        // Do not disclose selected path or raw mpv diagnostic text in errors.
        guard vion_mpv_add_subtitle(h,url.path)>=0 else{return false}
        refreshTracks();return true
    }
    public func setRetryLimit(_ attempts:Int){retryLimit=max(0,min(10,attempts));if retryAttempt>=retryLimit{cancelRetry()}}
    public func setNetworkTimeout(_ seconds:Double){
        guard seconds.isFinite else{return};let value=max(5,min(60,seconds))
        if apply("network-timeout",String(value)){networkTimeout=value}
    }
    public func setStallTimeout(_ seconds:Double){guard seconds.isFinite else{return};stallTimeout=max(5,min(60,seconds));resetHealth()}
    public func load(_ channel:Channel){
        cancelRetry();generation+=1;retryAttempt=0;status=nil;self.channel=channel;softwareFallback=false;userPaused=false;lastTransportFailure=nil;pendingOffline=false
        setTrackDefaults();loadCurrent()
    }
    public func retryNow(){guard channel != nil else{return}
        cancelRetry();generation+=1;retryAttempt=0;status=nil;lastTransportFailure=nil;pendingOffline=false;softwareFallback=false;userPaused=false;loadCurrent()
    }
    private func cancelRetry(){retry?.cancel();retry=nil;retryDelay=nil}
    private func resetHealth(){progressWatch.reset();frameWatch.reset();lastFrame=nil;healthySince=nil}
    private func setTrackDefaults(){_ = apply("aid","auto");_ = apply("sid","auto");audioTracks=[];subtitleTracks=[];selectedAudioTrack=nil;selectedSubtitleTrack=nil}
    private func loadCurrent(){
        guard let h=handle,let c=channel,!c.url.isEmpty else{state = .failed;failure="No playable source";return}
        state = .loading;failure=nil;diagnostics=PlaybackDiagnostics();status=nil;hasPlayed=false;expectedEntries=[];activeEntry=nil
        audioTracks=[];subtitleTracks=[];selectedAudioTrack=nil;selectedSubtitleTrack=nil
        resetHealth()
        _ = apply("pause","no")
        _ = apply("hwdec",softwareFallback ? "no":decoderMode.mpvValue)
        let headers=PlaylistParser.safeHeaders(c.headers)
        let agent=headers["User-Agent"] ?? "",ref=headers["Referer"] ?? "",origin=headers["Origin"] ?? ""
        var entry:Int64=0
        if vion_mpv_load_entry(h,c.url,agent,ref,origin,&entry)<0 || entry<=0{state = .failed;failure="Unable to load stream";return}
        expectedEntries.insert(entry)
    }
    public func togglePause(){
        guard let h=handle,channel != nil else{return}
        // During scheduled retry, user can explicitly pause/cancel unexpected restart.
        if retry != nil{cancelRetry();userPaused=true;state = .paused;return}
        if state == .paused && activeEntry==nil{userPaused=false;retryNow();return}
        let paused=prop("pause")=="yes"
        if vion_mpv_set(h,"pause",paused ? "no":"yes")>=0{userPaused = !paused;resetHealth()}
    }
    public func setVolume(_ x:Double){guard x.isFinite else{return};let value=max(0,min(100,x));if apply("volume",String(value)){volume=value}}
    public func setMute(_ value:Bool){if apply("mute",value ? "yes":"no"){muted=value}}
    public func toggleMute(){setMute(!muted)}
    public func seek(_ seconds:Int){guard let h=handle else{return};resetHealth();_ = vion_mpv_command(h,"seek",String(seconds),"relative")}
    public func setDecoder(_ decoder:DecoderMode){
        decoderMode=decoder;softwareFallback=false
        _ = apply("hwdec-software-fallback",decoder == .hardwareOnly ? "no":"3");_ = apply("hwdec",decoder.mpvValue)
    }
    public func stop(){
        generation+=1;cancelRetry();channel=nil;state = .idle;failure=nil;retryAttempt=0;activeEntry=nil;expectedEntries=[];hasPlayed=false;pendingOffline=false;userPaused=false;status=nil
        audioTracks=[];subtitleTracks=[];selectedAudioTrack=nil;selectedSubtitleTrack=nil;diagnostics=PlaybackDiagnostics();resetHealth()
        if let h=handle{_ = vion_mpv_command(h,"stop",nil,nil)}
    }
    private func prop(_ name:String)->String?{guard let h=handle,let c=vion_mpv_property(h,name) else{return nil};defer{vion_mpv_free_string(c)};return String(cString:c)}
    private func refreshTracks(){
        guard hasPlayed,let count=prop("track-list/count").flatMap(Int.init),count>=0 else{return}
        var audio:[PlaybackTrack]=[],subs:[PlaybackTrack]=[]
        for i in 0..<min(count,128){
            let base="track-list/\(i)/"
            guard let type=prop(base+"type"),type=="audio" || type=="sub",let id=prop(base+"id").flatMap(Int64.init) else{continue}
            let t=PlaybackTrack(id:id,title:prop(base+"title"),language:prop(base+"lang"),codec:prop(base+"codec"),selected:prop(base+"selected")=="yes")
            if type=="audio"{audio.append(t)}else{subs.append(t)}
        }
        if audioTracks != audio{audioTracks=audio};if subtitleTracks != subs{subtitleTracks=subs}
        selectedAudioTrack=audio.first(where:{$0.selected})?.id;selectedSubtitleTrack=subs.first(where:{$0.selected})?.id
    }
    private func scheduleRecovery(_ kind:FailureKind,message:String){
        guard let c=channel else{return}
        cancelRetry();expectedEntries=[];activeEntry=nil;resetHealth();state = .failed;failure=message
        lastTransportFailure=kind;pendingOffline=false
        guard reconnect,!userPaused,RetryPolicy.isRemote(c.url),!sleeping,
              let delay=RetryPolicy.delay(attempt:retryAttempt,failure:kind,maximumAttempts:retryLimit) else{return}
        guard networkAvailable else{pendingOffline=true;return}
        let token=generation;retryAttempt+=1;retryDelay=delay
        retry=Task{[weak self] in
            try? await Task.sleep(for:.seconds(delay))
            guard !Task.isCancelled,let self,self.generation==token,self.channel != nil else{return}
            self.retry=nil;self.retryDelay=nil
            guard self.reconnect,!self.userPaused,!self.sleeping else{return}
            guard self.networkAvailable else{self.pendingOffline=true;self.retryAttempt=max(0,self.retryAttempt-1);return}
            self.loadCurrent()
        }
    }
    private func networkChanged(_ online:Bool){
        guard networkAvailable != online else{return}
        networkAvailable=online
        if !online{
            if retry != nil{cancelRetry();pendingOffline=true;retryAttempt=max(0,retryAttempt-1)}
            return
        }
        resetHealth()
        if pendingOffline,let kind=lastTransportFailure{pendingOffline=false;scheduleRecovery(kind,message:"Network restored")}
    }
    private func prepareToSleep(){
        sleeping=true
        resumeLive=channel.map{$0.isLive && RetryPolicy.isRemote($0.url)}==true && !userPaused && [.playing,.loading,.buffering,.failed].contains(state)
        if retry != nil{cancelRetry();retryAttempt=max(0,retryAttempt-1)}
        resetHealth()
    }
    private func didWake(){
        sleeping=false;resetHealth()
        guard resumeLive,reconnect,!userPaused else{return}
        resumeLive=false
        // Give buffered/live playback time to resume. The normal watchdog handles an actual stall.
        if state == .failed,let kind=lastTransportFailure{scheduleRecovery(kind,message:"Playback interrupted")}
    }
    private func poll(){
        guard let h=handle,!sleeping else{return}
        for _ in 0..<64{
            var reason:Int32=0,error:Int32=0,http:Int32=0,insertCount:Int32=0
            var entry:Int64=0,insertID:Int64=0
            let event=vion_mpv_event_entry(h,&reason,&error,&http,&entry,&insertID,&insertCount)
            if event==0{break}
            if event==6 { // START_FILE carries a playlist entry identity.
                activeEntry=expectedEntries.contains(entry) ? entry:nil;status=nil
            }
            // Never store raw mpv log strings, URLs, request headers, or tokens.
            if http>=400 && activeEntry != nil {status=Int(http)}
            if event==8 || event==21,activeEntry != nil,let channel{
                if !hasPlayed {hasPlayed=true;refreshTracks();onPlaying?(channel)}
                // Playback-restart also occurs on seek; reset watchdog without replenishing retry budget.
                if state == .loading || state == .buffering {resetHealth()}
                state = .playing;failure=nil
            }
            if event==7,expectedEntries.contains(entry),let channel{
                activeEntry=nil;expectedEntries.remove(entry)
                if reason==5 { // redirect: track newly inserted playlist entries
                    if insertID>0,insertCount>0 {for i in 0..<min(Int(insertCount),128){expectedEntries.insert(insertID+Int64(i))}}
                    continue
                }
                let eof=reason==0
                if reason==4 || eof {
                    // If there are additional redirect entries, let mpv continue before intervention.
                    if !expectedEntries.isEmpty{continue}
                    if reason==4,error == -15,decoderMode == .automatic,!softwareFallback,status==nil{
                        softwareFallback=true;loadCurrent();continue
                    }
                    let kind=RetryPolicy.endFailure(error:Int(error),status:status,eof:eof,remote:RetryPolicy.isRemote(channel.url),isLive:channel.isLive,hasPlayed:hasPlayed)
                    if kind == .stopped{state = .idle;failure=nil;resetHealth();continue}
                    let message=status.map{"HTTP \($0)"} ?? (eof ? "Live stream ended":"Playback failed")
                    scheduleRecovery(kind,message:message)
                }else if reason==2 && expectedEntries.isEmpty {state = .idle;resetHealth()}
            }
        }
        guard let channel else{return}
        observerTick+=1
        if activeEntry != nil && (state == .playing || state == .paused || state == .buffering) {
            let paused=prop("pause")=="yes",cache=prop("paused-for-cache")=="yes"
            userPaused=paused
            state=paused ? .paused:cache ? .buffering:.playing
        }
        let now=ProcessInfo.processInfo.systemUptime
        if retry==nil && reconnect && RetryPolicy.isRemote(channel.url) && channel.isLive && !userPaused {
            let seeking=prop("seeking")=="yes"
            let position=prop("time-pos").flatMap(Double.init)
            if let _=progressWatch.observe(now:now,state:state,timePos:position,seeking:seeking,userPaused:userPaused,stallTimeout:stallTimeout){
                // Stop the active entry before reconnecting; its delayed end event cannot restart playback.
                scheduleRecovery(.transport(status:status,retryAfter:nil),message:"Stream stalled")
                _ = vion_mpv_command(h,"stop",nil,nil)
                return
            }
            let videoExpected=state == .playing && !seeking && diagnostics.videoCodec != nil && (diagnostics.fps ?? 0)>=1 && prop("vid") != "no"
            if frameWatch.observe(now:now,frameAt:lastFrame,expected:videoExpected,observing:observingVideo,stallTimeout:stallTimeout){
                scheduleRecovery(.transport(status:status,retryAfter:nil),message:"Video frames stalled")
                _ = vion_mpv_command(h,"stop",nil,nil);return
            }
            if state == .playing && !seeking {
                if let start=healthySince,now-start>=RetryPolicy.stableRecoverySeconds {retryAttempt=0;status=nil;lastTransportFailure=nil}
                else if healthySince==nil{healthySince=now}
            }else{healthySince=nil}
        }else{resetHealth()}
        if observerTick%4==0 && activeEntry != nil {
            diagnostics=PlaybackDiagnostics(videoCodec:prop("video-codec"),audioCodec:prop("audio-codec-name"),width:prop("width").flatMap(Int.init),height:prop("height").flatMap(Int.init),fps:prop("estimated-vf-fps").flatMap(Double.init),bitrate:prop("video-bitrate").flatMap(Double.init),decoder:prop("hwdec-current"))
            refreshTracks()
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
        if ready{engine.registerRendererCleanup{[weak self] in self?.dispose()}}
        var swap:GLint=1;openGLContext?.setValues(&swap,for:.swapInterval)
        clock=Timer.scheduledTimer(withTimeInterval:1.0/60,repeats:true){[weak self] _ in Task{@MainActor in self?.render(force:false)}}
    }
    override func draw(_ dirtyRect:NSRect){render(force:true)}
    override func reshape(){super.reshape();render(force:true)}
    private func render(force:Bool){
        guard ready,let window,let ctx=openGLContext else{engine.setVideoObservationEnabled(false);return}
        engine.setVideoObservationEnabled(wasVisible && window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible))
        ctx.makeCurrentContext();let b=convertToBacking(bounds)
        if engine.draw(width:Int(b.width),height:Int(b.height),force:force){ctx.flushBuffer()}
    }
    func visibilityChanged(_ visible:Bool){let changed=visible != wasVisible;wasVisible=visible;if changed && visible{render(force:true)};if !visible{engine.setVideoObservationEnabled(false)}}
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
