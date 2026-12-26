import AVFoundation
import Speech
import SwiftUI

enum LocalAudio {
    static func copy(_ source: URL, to root: URL) throws -> Project {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let id = UUID().uuidString
        let target = root.appendingPathComponent(id).appendingPathExtension(source.pathExtension)
        try FileManager.default.copyItem(at:source,to:target)
        do {
            let file = try AVAudioFile(forReading:target)
            guard file.length > 0, file.processingFormat.sampleRate >= 1000 else { throw CocoaError(.fileReadCorruptFile) }
            return Project(id:id,title:source.lastPathComponent,audio:target.lastPathComponent,sample:false,
                           rate:Int(file.processingFormat.sampleRate),frames:Int(file.length),
                           speakers:(0..<3).map { Speaker(id:$0,name:"Speaker \($0+1)",color:$0) })
        } catch {
            try? FileManager.default.removeItem(at:target)
            throw error
        }
    }

    static func chunk(_ p: Project, url: URL, recognize:Bool) async throws -> Project {
        let file = try AVAudioFile(forReading:url)
        file.framePosition = AVAudioFramePosition(p.cursor)
        let capacity = AVAudioFrameCount(min(p.frames-p.cursor,p.rate/50*1000))
        guard let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:capacity) else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into:buffer,frameCount:capacity)
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
        var next = p
        let channelCount = Int(buffer.format.channelCount)
        var mono = Array(UnsafeBufferPointer(start:channels[0],count:Int(buffer.frameLength)))
        // Preserve a voice recorded entirely on either side of a stereo interview.
        if channelCount > 1 {
            for c in 1..<channelCount {
                for i in mono.indices where abs(channels[c][i]) > abs(mono[i]) { mono[i] = channels[c][i] }
            }
        }
        next.consume(mono)
        #if !targetEnvironment(simulator)
        if recognize, let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition, recognizer.isAvailable {
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = false
            request.append(buffer)
            request.endAudio()
            let words = await LocalRecognition().run(recognizer,request)
            for (time,word) in words {
                let ms = p.cursor*1000/p.rate+time
                if let i = next.turns.lastIndex(where:{ $0.startMs <= ms+80 && $0.endMs >= ms-80 }) {
                    let space = next.turns[i].text.isEmpty ? "" : " "
                    next.turns[i].text += space+word
                } else if next.active >= 0 && ms+80 >= next.active {
                    next.pendingWords.append(word)
                }
            }
        }
        #endif
        return next
    }
    static func authorization() async -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        guard SFSpeechRecognizer()?.supportsOnDeviceRecognition == true else { return false }
        return await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { status in c.resume(returning:status == .authorized) }
        }
        #endif
    }
}
#if !targetEnvironment(simulator)
@MainActor private final class LocalRecognition {
    var task: SFSpeechRecognitionTask?
    var completion: CheckedContinuation<[(Int,String)],Never>?
    func finish(_ words:[(Int,String)]) {
        completion?.resume(returning:words)
        completion = nil
        task?.cancel()
        task = nil
    }
    func run(_ recognizer:SFSpeechRecognizer,_ request:SFSpeechAudioBufferRecognitionRequest) async -> [(Int,String)] {
        await withCheckedContinuation { c in
            completion = c
            task = recognizer.recognitionTask(with:request) { result,error in
                guard error != nil || result?.isFinal == true else { return }
                let words = result?.bestTranscription.segments.map { (Int($0.timestamp*1000),$0.substring) } ?? []
                Task { @MainActor in self.finish(words) }
            }
            Task {
                try? await Task.sleep(for:.seconds(35))
                finish([])
            }
        }
    }
}
#endif

#if os(iOS)
@MainActor final class Transport: ObservableObject {
    @Published var position = 0
    @Published var playing = false
    @Published var speed: Float = 1
    @Published var muted = false
    private var player: AVAudioPlayer?
    private var tick: Task<Void,Never>?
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
            player?.pause()
            tick?.cancel()
            playing = false
            return
        }
        if player == nil {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            player = try AVAudioPlayer(contentsOf:url)
            player?.enableRate = true
        }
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
            if !Task.isCancelled { self?.stop() }
        }
    }
}
#endif
