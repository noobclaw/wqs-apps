import AVFoundation
import Foundation

enum Failure: Error { case invalid, empty, damaged, tooLarge }
enum Kind: String, Codable, CaseIterable { case mp3, m4a, wav }
struct Track: Codable {
    let index:Int, codec:String, rate:Int, channels:Int
    let seconds:Double, bits:Double
    var technical:String { "\(codec) · \(Double(rate)/1000) kHz · \(channels) ch" }
}
struct Format: Codable {
    var kind:Kind = .m4a
    var kbps=192
    var direct=true
    func copy(_ t:Track)->Bool { kind == .m4a && direct && t.codec=="AAC" }
    func estimate(_ t:Track)->Double {
        switch kind {
        case .wav:
            // The reader downmixes to at most two interleaved 16-bit channels.
            return 44 + (t.seconds * Double(t.rate)).rounded() * Double(min(2,t.channels)*2)
        case .mp3:
            // Mirror LayerIII.finish, including the filterbank tail, CBR padding and ID3.
            let hz = Double([32000,44100,48000].contains(t.rate) ? t.rate : 44100)
            let frames = ceil(((t.seconds * hz).rounded() + 1056) / 1152)
            return 31 + floor(frames * 144000 * Double(kbps) / hz)
        case .m4a:
            let bps = copy(t) && t.bits>0 ? t.bits : Double(kbps*1000)
            // Budget fixed boxes and muxer padding between AVAssetWriter and MediaMuxer,
            // then one 32-bit stsz entry per 1024-sample AAC access unit.
            let packets = ceil(t.seconds * Double(copy(t) ? t.rate : Engine.encodingRate(t.rate)) / 1024)
            return (t.seconds * bps / 8).rounded() + 2304 + 4 * packets
        }
    }
}
struct Report: Codable {
    let kind:Kind, passthrough:Bool, seconds:Double, rms:Double, bytes:Int64, peaks:[Double]
}
extension URL {
    var size:Int64 { Int64((try? resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0) }
}
extension Data {
    mutating func le<T:FixedWidthInteger>(_ value:T) {
        var n=value.littleEndian
        Swift.withUnsafeBytes(of:&n){append(contentsOf:$0)}
    }
    mutating func word(_ n:Int){ le(UInt16(truncatingIfNeeded:n)) }
    mutating func long(_ n:Int64){ le(UInt32(truncatingIfNeeded:n)) }
}

enum Engine {
    // AVAssetReader requires bit depth and float representation as a pair.
    static var pcm16Settings:[String:Any] {
        [AVFormatIDKey:kAudioFormatLinearPCM,
         AVLinearPCMBitDepthKey:16, AVLinearPCMIsFloatKey:false,
         AVLinearPCMIsBigEndianKey:false, AVLinearPCMIsNonInterleaved:false]
    }

    static func encodingRate(_ rate:Int)->Int {
        [32000,44100,48000].contains(rate) ? rate : 44100
    }

    static func inspect(_ url:URL) throws -> [Track] {
        guard url.isFileURL else {throw Failure.invalid}
        let asset=AVURLAsset(url:url)
        guard !asset.hasProtectedContent, !asset.tracks(withMediaType:.video).isEmpty else {throw Failure.invalid}
        let tracks=try asset.tracks(withMediaType:.audio).enumerated().map { index,t -> Track in
            guard let desc=t.formatDescriptions.first,
                  let a=CMAudioFormatDescriptionGetStreamBasicDescription(desc as! CMFormatDescription)?.pointee,
                  a.mSampleRate>0, a.mChannelsPerFrame>0, t.timeRange.duration.seconds.isFinite else {throw Failure.invalid}
            let id=a.mFormatID
            let codec=id==kAudioFormatMPEG4AAC ? "AAC" : String(bytes:[24,16,8,0].map{UInt8(truncatingIfNeeded:id >> $0)},encoding:.ascii)?.uppercased() ?? "PCM"
            return Track(index:index,codec:codec,rate:Int(a.mSampleRate),channels:Int(a.mChannelsPerFrame),seconds:t.timeRange.duration.seconds,bits:Double(t.estimatedDataRate))
        }
        guard !tracks.isEmpty else {throw Failure.empty}
        return tracks
    }

    static func extract(_ source:URL,_ target:URL,_ index:Int,_ format:Format) throws -> Report {
        let tracks=try inspect(source)
        guard tracks.indices.contains(index),source != target else {throw Failure.invalid}
        let t=tracks[index], copy=format.copy(t)
        let asset=AVURLAsset(url:source)
        let track=asset.tracks(withMediaType:.audio)[index]
        let reader=try AVAssetReader(asset:asset)
        let rate = copy || format.kind == .wav ? t.rate : encodingRate(t.rate)
        let channels = format.kind == .m4a && format.kbps>128 ? 2 : min(2,t.channels)
        var settings=pcm16Settings
        settings[AVSampleRateKey]=rate
        settings[AVNumberOfChannelsKey]=channels
        let output=AVAssetReaderTrackOutput(track:track,outputSettings:copy ? nil : settings)
        guard reader.canAdd(output) else {throw Failure.invalid}
        reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.damaged}
        defer {reader.cancelReading()}
        let temp=target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+"."+format.kind.rawValue)
        defer {try? FileManager.default.removeItem(at:temp)}
        if format.kind == .m4a {
            try writeM4A(output,to:temp,copy:copy,rate:rate,channels:channels,kbps:format.kbps)
        } else {
            try Data(count:format.kind == .wav ? 44 : 0).write(to:temp)
            let file=try FileHandle(forWritingTo:temp)
            defer {try? file.close()}
            try file.seekToEnd()
            let encoder = format.kind == .mp3 ? try LayerIII(rate:rate,kbps:format.kbps,channels:channels) {try file.write(contentsOf:$0)} : nil
            while let sample=output.copyNextSampleBuffer() {
                if CMSampleBufferGetNumSamples(sample)==0 {continue}
                try autoreleasepool {
                    guard let block=CMSampleBufferGetDataBuffer(sample) else {throw Failure.damaged}
                    let count=CMBlockBufferGetDataLength(block)
                    var bytes=Data(count:count)
                    try bytes.withUnsafeMutableBytes { raw in
                        guard let address=raw.baseAddress,CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:count,destination:address)==0 else {throw Failure.damaged}
                        if let encoder {for value in raw.bindMemory(to:Int16.self) {try encoder.push(value)}}
                    }
                    if encoder==nil {try file.write(contentsOf:bytes)}
                }
            }
            if let encoder {try encoder.finish()}
            else {
                let count=Int64(try file.offset())-44
                let header=try waveHeader(count:count,rate:rate,channels:channels)
                try file.seek(toOffset:0)
                try file.write(contentsOf:header)
            }
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.damaged}
        let report=try check(temp,format.kind,copy,t.seconds)
        if FileManager.default.fileExists(atPath:target.path){_ = try FileManager.default.replaceItemAt(target,withItemAt:temp)}
        else {try FileManager.default.moveItem(at:temp,to:target)}
        return report
    }

    static func waveHeader(count:Int64,rate:Int,channels:Int)throws->Data {
        guard count+36<=Int64(UInt32.max) else {throw Failure.tooLarge}
        var header=Data("RIFF".utf8)
        header.long(count+36)
        header.append(Data("WAVEfmt ".utf8))
        header.long(16)
        header.word(1)
        header.word(channels)
        header.long(Int64(rate))
        header.long(Int64(rate*channels*2))
        header.word(channels*2)
        header.word(16)
        header.append(Data("data".utf8))
        header.long(count)
        return header
    }

    static func validSample(_ sample:CMSampleBuffer)->Bool {
        CMSampleBufferGetNumSamples(sample)>0 && CMSampleBufferGetPresentationTimeStamp(sample).isNumeric
    }

    static func formatHint(_ sample:CMSampleBuffer,_ fallback:@autoclosure ()->Any?)throws->CMFormatDescription {
        if let hint=CMSampleBufferGetFormatDescription(sample) {return hint}
        guard let raw=fallback(), CFGetTypeID(raw as CFTypeRef)==CMFormatDescriptionGetTypeID() else {throw Failure.invalid}
        return raw as! CMFormatDescription
    }

    static func writeM4A(_ output:AVAssetReaderTrackOutput,to target:URL,copy:Bool,rate:Int,channels:Int,kbps:Int)throws {
        let writer=try AVAssetWriter(outputURL:target,fileType:.m4a)
        let aac:[String:Any]=[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:rate,
                              AVNumberOfChannelsKey:channels,AVEncoderBitRateKey:kbps*1000]
        func next()->CMSampleBuffer? {
            while let sample=output.copyNextSampleBuffer() {
                if validSample(sample) {return sample}
            }
            return nil
        }
        guard let first=next() else {throw Failure.empty}
        let hint=try formatHint(first,output.track.formatDescriptions.first)
        let input=AVAssetWriterInput(mediaType:.audio,outputSettings:copy ? nil : aac,sourceFormatHint:hint)
        guard writer.canAdd(input) else {throw Failure.invalid}
        writer.add(input)
        guard writer.startWriting() else {throw writer.error ?? Failure.damaged}
        writer.startSession(atSourceTime:CMSampleBufferGetPresentationTimeStamp(first))
        func append(_ sample:CMSampleBuffer) throws {
            let deadline=Date().addingTimeInterval(30)
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing,Date()<deadline else {throw writer.error ?? Failure.damaged}
                Thread.sleep(forTimeInterval:0.002)
            }
            guard input.append(sample) else {throw writer.error ?? Failure.damaged}
        }
        try append(first)
        while let sample=next(){try autoreleasepool {try append(sample)}}
        input.markAsFinished()
        let done=DispatchSemaphore(value:0)
        writer.finishWriting {done.signal()}
        guard done.wait(timeout:.now()+60) == .success, writer.status == .completed else {throw writer.error ?? Failure.damaged}
    }

    static func check(_ url:URL,_ kind:Kind,_ copy:Bool,_ duration:Double)throws->Report {
        let f=try FileHandle(forReadingFrom:url)
        defer {try? f.close()}
        let h=try f.read(upToCount:44) ?? Data()
        guard h.count==44 else {throw Failure.damaged}
        let valid:Bool
        switch kind {
        case .mp3: valid=h.starts(with:[73,68,51,3]) && h[31]==255 && h[32]==251
        case .m4a: valid=h[4..<8]==Data("ftyp".utf8)
        case .wav: valid=h.starts(with:Data("RIFF".utf8)) && h[8..<12]==Data("WAVE".utf8) && h[34]==16
        }
        guard valid else {throw Failure.damaged}
        let audio=try AVAudioFile(forReading:url)
        let fmt=audio.processingFormat
        guard let buf=AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:8192) else {throw Failure.invalid}
        var count=0, sum=0.0, peaks=[Double](repeating:0,count:80)
        let expected=max(1,Int(duration*fmt.sampleRate))
        // AVAudioFile can throw at EOF even after returning a valid short final block.
        let length=audio.length
        while audio.framePosition<length {
            let request=AVAudioFrameCount(min(8192,length-audio.framePosition))
            try audio.read(into:buf,frameCount:request)
            guard buf.frameLength>0,let pcm=buf.floatChannelData else {break}
            for ch in 0..<Int(fmt.channelCount) {
                for i in 0..<Int(buf.frameLength) {
                    let v=Double(pcm[ch][i])
                    sum += v*v
                    let k=min(79,(count+i)*80/expected)
                    peaks[k]=max(peaks[k],abs(v))
                }
            }
            count += Int(buf.frameLength)
            if buf.frameLength<request {break}
        }
        let rms=sqrt(sum/Double(max(1,count*Int(fmt.channelCount))))
        let seconds=Double(count)/fmt.sampleRate
        guard rms>1e-4,abs(seconds-duration)<=max(1.0,duration*0.02) else {throw Failure.damaged}
        return Report(kind:kind,passthrough:copy,seconds:seconds,rms:rms,bytes:url.size,peaks:peaks)
    }
}

extension Engine {
    // Short source preview, replaced by the complete decoded output envelope.
    static func preview(_ url:URL,_ index:Int)->[Double] {
        let asset=AVURLAsset(url:url)
        let tracks=asset.tracks(withMediaType:.audio)
        guard tracks.indices.contains(index),let reader=try? AVAssetReader(asset:asset) else {return []}
        let output=AVAssetReaderTrackOutput(track:tracks[index],outputSettings:pcm16Settings)
        guard reader.canAdd(output) else {return []}
        reader.add(output)
        guard reader.startReading() else {return []}
        defer {reader.cancelReading()}
        var values=[Double]()
        while values.count<160,let sample=output.copyNextSampleBuffer() {
            guard let data=CMSampleBufferGetDataBuffer(sample) else {continue}
            let count=CMBlockBufferGetDataLength(data)
            var pcm=[Int16](repeating:0,count:count/2)
            guard count>0,count%2==0,CMBlockBufferCopyDataBytes(data,atOffset:0,dataLength:count,destination:&pcm)==0 else {break}
            for i in stride(from:0,to:pcm.count,by:512) {
                values.append(pcm[i..<min(i+512,pcm.count)].reduce(0.0){max($0,abs(Double($1))/32768)})
            }
        }
        return values.isEmpty ? [] : (0..<80).map {values[$0*values.count/80]}
    }
}
