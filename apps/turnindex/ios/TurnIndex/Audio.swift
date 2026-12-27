import AVFoundation
import Speech
import SwiftUI

enum SpeechStatus: Equatable {
    case authorized, denied, restricted, offlineModelUnavailable
    var notice:String? {
        switch self {
        case .authorized: return nil
        case .denied: return "speech_denied"
        case .restricted: return "speech_restricted"
        case .offlineModelUnavailable: return "speech_offline"
        }
    }
}

private extension AVAudioFile {
    func readPacket(into buffer:AVAudioPCMBuffer, frameCount:AVAudioFrameCount) throws {
        do {
            try read(into:buffer,frameCount:frameCount)
        } catch where buffer.frameLength == 0 && framePosition == length {
            // AVAudioFile can report failure without an NSError on a read at EOF.
            return
        }
    }
}

enum LocalAudio {
    // Compressed reads can stop at a packet boundary. Only a zero read or
    // explicit EOF ends the stream. Keep partial packets in the destination.
    static func readMono(into samples:UnsafeMutableBufferPointer<Float>, scratch:AVAudioPCMBuffer,
                         read:(AVAudioPCMBuffer,AVAudioFrameCount) throws -> Void) throws -> (frames:Int,eof:Bool) {
        let channelCount = Int(scratch.format.channelCount)
        var filled = 0
        var eof = false
        while filled < samples.count && !eof {
            let request = min(Int(scratch.frameCapacity),samples.count-filled)
            scratch.frameLength = 0
            do {
                try read(scratch,AVAudioFrameCount(request))
            } catch let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == Int(kAudioFileEndOfFileError) {
                eof = true
            }
            let count = Int(scratch.frameLength)
            if count == 0 { return (filled,true) }
            guard let channels = scratch.floatChannelData, channelCount > 0 else { throw CocoaError(.fileReadUnknown) }
            for i in 0..<count {
                var sum:Float = 0
                for c in 0..<channelCount { sum += channels[c][i] }
                samples[filled+i] = sum / Float(channelCount)
            }
            filled += count
        }
        return (filled,eof)
    }

    // Sequential decode. The converter drains even if the compressed packet
    // table overestimates the decoded length. Never seek in the original.
    private static func decode(_ url:URL, to target:URL) throws -> Int {
        let input = try AVAudioFile(forReading:url)
        let format = AVAudioFormat(standardFormatWithSampleRate:16000,channels:1)!
        let mono = AVAudioFormat(standardFormatWithSampleRate:input.processingFormat.sampleRate,channels:1)!
        guard let converter = AVAudioConverter(from:mono,to:format),
              let mixed = AVAudioPCMBuffer(pcmFormat:mono,frameCapacity:8192),
              let source = AVAudioPCMBuffer(pcmFormat:input.processingFormat,frameCapacity:8192),
              let output = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:4096) else {
            throw CocoaError(.fileReadUnknown)
        }
        let writer = try AVAudioFile(forWriting:target,settings:format.settings)
        var eof = false
        var failure:Error?
        var frames = 0
        while true {
            var conversionError:NSError?
            let status = converter.convert(to:output,error:&conversionError) { requested, status in
                if !eof {
                    let n = min(requested,source.frameCapacity)
                    do {
                        let samples = UnsafeMutableBufferPointer(start:mixed.floatChannelData![0],count:Int(n))
                        let result = try readMono(into:samples,scratch:source,read:input.readPacket(into:frameCount:))
                        eof = result.eof
                        if result.frames > 0 {
                            mixed.frameLength = AVAudioFrameCount(result.frames)
                            status.pointee = .haveData
                            return mixed
                        }
                    } catch { failure = error }
                }
                status.pointee = .endOfStream
                return nil
            }
            if let failure { throw failure }
            if let conversionError { throw conversionError }
            guard status != .error else { throw CocoaError(.fileReadUnknown) }
            if output.frameLength > 0 {
                try writer.write(from:output)
                frames += Int(output.frameLength)
            }
            if status == .endOfStream { break }
            guard output.frameLength > 0 else { throw CocoaError(.fileReadUnknown) }
        }
        guard frames > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return frames
    }

    static func copy(_ source:URL, to root:URL) throws -> Project {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let id = UUID().uuidString
        let target = root.appendingPathComponent(id).appendingPathExtension(source.pathExtension)
        let pcm = root.appendingPathComponent(id+".mono.caf")
        try FileManager.default.copyItem(at:source,to:target)
        do {
            let frames = try decode(target,to:pcm)
            return Project(id:id,title:source.lastPathComponent,audio:target.lastPathComponent,sample:false,
                           rate:16000,frames:frames,speakers:[Speaker(id:0,name:"Speaker 1",color:0)],
                           workingAudio:pcm.lastPathComponent)
        } catch {
            try? FileManager.default.removeItem(at:target)
            try? FileManager.default.removeItem(at:pcm)
            throw error
        }
    }
    // Resume journals written before the working-copy migration.
    static func migrate(_ project:Project, original:URL) throws -> Project {
        guard project.workingAudio == nil && !project.sample else { return project }
        var item = project
        let target = original.deletingLastPathComponent().appendingPathComponent(item.id+".mono.caf")
        do { item.frames = try decode(original,to:target) }
        catch { try? FileManager.default.removeItem(at:target); throw error }
        item.workingAudio = target.lastPathComponent
        item.cursor = min(item.frames,item.cursor*16000/item.rate)
        item.rate = 16000
        if item.complete { item.consume([],eof:true) }
        return item
    }

    static func locale(_ language:String, supported:Set<Locale> = SFSpeechRecognizer.supportedLocales()) -> Locale {
        let tags = ["en":"en-US","zh-Hant":"zh-TW","zh-Hans":"zh-CN","ja":"ja-JP","ko":"ko-KR",
                    "de":"de-DE","fr":"fr-FR","es":"es-ES","pt-BR":"pt-BR","it":"it-IT"]
        guard let tag = tags[language] else { return .current }
        let wanted = Locale(identifier:tag)
        return supported.first { $0.language.maximalIdentifier == wanted.language.maximalIdentifier } ?? .current
    }

    static func status(_ permission:SFSpeechRecognizerAuthorizationStatus, available:Bool) -> SpeechStatus {
        switch permission {
        case .denied: return .denied
        case .restricted: return .restricted
        case .authorized where available: return .authorized
        default: return .offlineModelUnavailable
        }
    }
    static func authorization(language:String) async -> SpeechStatus {
        #if targetEnvironment(simulator)
        return .offlineModelUnavailable
        #else
        let permission = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning:$0) }
        }
        let recognizer = SFSpeechRecognizer(locale:locale(language))
        return status(permission,available:recognizer?.supportsOnDeviceRecognition == true && recognizer?.isAvailable == true)
        #endif
    }
    static func chunk(_ p:Project,url:URL,recognize:Bool,language:String = "en") async throws -> Project {
        var next = p
        let path = p.workingAudio.map { url.deletingLastPathComponent().appendingPathComponent($0) } ?? url
        let file = try AVAudioFile(forReading:path)
        guard !p.complete else {
            next.consume([],eof:true)
            return next
        }
        file.framePosition = AVAudioFramePosition(p.cursor)
        let count = min(p.frames-p.cursor,p.rate/50*1000)
        guard let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:4096) else {
            throw CocoaError(.fileReadUnknown)
        }
        var mono = [Float](repeating:0,count:count)
        let result = try mono.withUnsafeMutableBufferPointer {
            try readMono(into:$0,scratch:buffer,read:file.readPacket(into:frameCount:))
        }
        mono.removeLast(count-result.frames)
        next.consume(mono,eof:result.eof)
        if mono.isEmpty { return next }
        if recognize {
            guard p.rate == 16000, let recognizer = SFSpeechRecognizer(locale:locale(language)),
                  recognizer.supportsOnDeviceRecognition, recognizer.isAvailable,
                  let words = await LocalRecognition().run(recognizer,mono) else {
                next.speechNotice = SpeechStatus.offlineModelUnavailable.notice
                return next
            }
            for (offset,length,word) in words {
                next.addWord(word,at:p.cursor*1000/p.rate+offset,length:length)
            }
        }
        return next
    }
    static func slices(_ mono:[Float],append:(AVAudioPCMBuffer)->Void) {
        let format = AVAudioFormat(standardFormatWithSampleRate:16000,channels:1)!
        mono.withUnsafeBufferPointer { source in
            for i in stride(from:0,to:source.count,by:4096) {
                let count = min(4096,source.count-i)
                let slice = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(count))!
                slice.frameLength = slice.frameCapacity
                slice.floatChannelData![0].update(from:source.baseAddress!+i,count:count)
                append(slice)
            }
        }
    }
}

@MainActor private final class LocalRecognition {
    typealias Words = [(Int,Int,String)]
    private var task:SFSpeechRecognitionTask?
    private var timeout:Task<Void,Never>?
    private var completion:CheckedContinuation<Words?,Never>?
    private func finish(_ words:Words?) {
        guard let c = completion else { return }
        completion = nil
        timeout?.cancel()
        task?.cancel()
        task = nil
        c.resume(returning:words)
    }
    func run(_ recognizer:SFSpeechRecognizer,_ mono:[Float]) async -> Words? {
        await withCheckedContinuation { c in
            completion = c
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = false
            task = recognizer.recognitionTask(with:request) { result,error in
                guard error != nil || result?.isFinal == true else { return }
                // A silent chunk is not evidence of a missing language pack.
                let silence = (error as NSError?)?.code == 1110
                let words:Words? = silence ? [] : result?.bestTranscription.segments.map { (Int($0.timestamp*1000),Int($0.duration*1000),$0.substring) }
                Task { @MainActor in self.finish(words) }
            }
            LocalAudio.slices(mono) { request.append($0) }
            request.endAudio()
            timeout = Task {
                do { try await Task.sleep(for:.seconds(35)) } catch { return }
                finish(nil)
            }
        }
    }
}
#if os(iOS)
@MainActor final class Transport: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var position = 0
    @Published var playing = false
    @Published var speed: Float = 1
    @Published var muted = false
    private var player: AVAudioPlayer?
    private var tick: Task<Void,Never>?
    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self,selector:#selector(interrupted),name:AVAudioSession.interruptionNotification,object:nil)
        center.addObserver(self,selector:#selector(routeChanged),name:AVAudioSession.routeChangeNotification,object:nil)
    }
    @objc private nonisolated func interrupted(_ note:Notification) {
        guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
        Task { @MainActor in self.pause() }
    }
    @objc private nonisolated func routeChanged(_ note:Notification) {
        guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
        Task { @MainActor in self.pause() }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player:AVAudioPlayer, successfully flag:Bool) {
        Task { @MainActor in
            guard self.player === player else { return }
            self.stop()
        }
    }
    private func pause() {
        tick?.cancel()
        player?.pause()
        playing = false
    }
    func stop() {
        tick?.cancel()
        player?.stop()
        player = nil
        playing = false
        position = 0
    }
    func seek(_ ms:Int, duration:Int) {
        position = max(0,min(duration-1,ms))
        player?.currentTime = Double(position)/1000
    }
    func configure() {
        player?.rate = speed
        player?.volume = muted ? 0 : 1
    }
    func play(_ url:URL, turn:Turn? = nil) throws {
        if playing && (turn == nil || (position >= turn!.startMs && position < turn!.endMs)) {
            pause()
            return
        }
        if player == nil {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            player = try AVAudioPlayer(contentsOf:url)
            player?.delegate = self
            player?.enableRate = true
        }
        try AVAudioSession.sharedInstance().setActive(true)
        guard let player else { return }
        configure()
        let start = turn?.startMs ?? position
        player.currentTime = Double(start)/1000
        guard player.play() else { throw CocoaError(.fileReadUnknown) }
        playing = true
        position = start
        tick?.cancel()
        tick = Task { [weak self] in
            while !Task.isCancelled && player.isPlaying {
                self?.position = Int(player.currentTime*1000)
                try? await Task.sleep(for:.milliseconds(50))
            }
            if !Task.isCancelled { self?.pause() }
        }
    }
}
#endif
