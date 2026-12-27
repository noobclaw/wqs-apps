import AVFoundation
#if canImport(TrackCrate)
@testable import TrackCrate
#endif

enum MP3Quality {
    static func nativePCM(_ url:URL)throws->[Float] {
        let file=try AVAudioFile(forReading:url,commonFormat:.pcmFormatFloat32,interleaved:false)
        guard let buffer=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length)) else {throw Failure.invalid}
        try file.read(into:buffer,frameCount:buffer.frameCapacity)
        guard let samples=buffer.floatChannelData else {throw Failure.invalid}
        return Array(UnsafeBufferPointer(start:samples[0],count:Int(buffer.frameLength)))
    }

    static func check(_ root:URL,decode:(URL)throws->[Float]=nativePCM)throws {
        let rate=44100
        for tones in [[440],[220,660,1760,4400]] {
            let pcm=(0..<rate).map { i -> Int16 in
                let phase=Double(i)*2*Double.pi/Double(rate)
                let sum=tones.reduce(0.0){$0+sin(phase*Double($1))}
                return Int16(sum*24000/Double(tones.count))
            }
            let source=pcm.map { Double($0)/32768 }
            let energy=source.reduce(0.0){$0+$1*$1}
            for channels in 1...2 {
                var baseline=0.0
                for kbps in [128,192,320] {
                    var data=Data()
                    let encoder=try LayerIII(rate:rate,kbps:kbps,channels:channels){data.append($0)}
                    for v in pcm {for _ in 0..<channels {try encoder.push(v)}}
                    try encoder.finish()
                    let url=root.appendingPathComponent("snr-\(tones.count)-\(channels)-\(kbps).mp3")
                    try data.write(to:url)
                    let decoded=try decode(url)
                    guard decoded.count>=source.count else {throw Failure.damaged}
                    // Include onset in alignment to disambiguate periodic peaks. No level matching.
                    func error(_ lag:Int,_ limit:Int,_ step:Int)->Double {
                        var sum=0.0
                        for i in stride(from:0,to:limit,by:step) {
                            let e=Double(decoded[i+lag])-source[i]
                            sum+=e*e
                        }
                        return sum
                    }
                    let offsets=0...min(2304,decoded.count-source.count)
                    let lag=offsets.min {error($0,2048,11)<error($1,2048,11)}!
                    let noise=error(lag,source.count,1)
                    let rms=sqrt(noise/Double(source.count))
                    let snr=10*log10(energy/noise)
                    print(tones,channels,"ch",kbps,"kbps lag",lag,"SNR",snr,"dB RMS",rms)
                    if kbps==128 {baseline=rms}
                    if kbps==192 && !(snr>=32) {throw Failure.damaged}
                    if kbps==320 && !(snr>=38 && rms<baseline) {throw Failure.damaged}
                }
            }
        }
    }
}
