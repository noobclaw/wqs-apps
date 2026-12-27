import AVFoundation
import Foundation
import CryptoKit

let root=URL(fileURLWithPath:CommandLine.arguments[1])
let samples=(0...2).map {URL(fileURLWithPath:"ios/TrackCrate/sample\($0).mp4")}
func require(_ value:Bool,_ message:String)throws {
    if !value {throw NSError(domain:"TrackCrate",code:1,userInfo:[NSLocalizedDescriptionKey:message])}
}
func validateMedia(_ source:URL)throws {
    let asset=AVURLAsset(url:source)
    let tracks=asset.tracks(withMediaType:.video)+asset.tracks(withMediaType:.audio)
    try require(tracks.count>=2,"missing tracks")
    for t in tracks {
        let reader=try AVAssetReader(asset:asset)
        let output:[String:Any] = t.mediaType == .video ? [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA] : Engine.pcm16Settings
        let stream=AVAssetReaderTrackOutput(track:t,outputSettings:output)
        reader.add(stream)
        guard reader.startReading() else {throw reader.error ?? Failure.invalid}
        var count=0
        while let buffer=stream.copyNextSampleBuffer(){count+=CMSampleBufferGetNumSamples(buffer)}
        guard count>0,reader.status == .completed else {throw reader.error ?? Failure.damaged}
        print(source.lastPathComponent,t.mediaType.rawValue,count)
    }
}

func compressed(_ url:URL,_ index:Int,_ target:URL?=nil)throws->Data {
    let asset=AVURLAsset(url:url)
    let tracks=asset.tracks(withMediaType:.audio)
    guard tracks.indices.contains(index) else {throw Failure.invalid}
    let reader=try AVAssetReader(asset:asset)
    let output=AVAssetReaderTrackOutput(track:tracks[index],outputSettings:nil)
    reader.add(output)
    guard reader.startReading() else {throw Failure.invalid}
    if let target {
        try Engine.writeM4A(output,to:target,copy:true,rate:0,channels:0,kbps:0)
    }
    var bytes=Data()
    while let buffer=output.copyNextSampleBuffer() {
        guard let block=CMSampleBufferGetDataBuffer(buffer) else {try require(CMSampleBufferGetNumSamples(buffer)==0,"empty AAC buffer");continue}
        let count=CMBlockBufferGetDataLength(block)
        var packet=[UInt8](repeating:0,count:count)
        try require(CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:count,destination:&packet)==0,"AAC block")
        bytes.append(contentsOf:packet)
    }
    guard reader.status == .completed else {throw reader.error ?? Failure.damaged}
    return bytes
}
func stress(_ portable:Bool)throws {
    var rows=[Item]()
    for i in 0..<12 {
        let url=root.appendingPathComponent("input\(i).mp4")
        try Data(contentsOf:samples[i%3]).write(to:url)
        rows.append(Item.read(url,url.lastPathComponent))
    }
    try Data([1,2,3]).write(to:rows[3].input(root))
    var b=Batch(items:rows,format:Format(kind:.mp3),prefix:"clip")
    var order=[Int]()
    func extract(_ src:URL,_ dst:URL,_ index:Int,_ fmt:Format)throws->Report {
        if !portable {return try Engine.extract(src,dst,index,fmt)}
        // Exercise the CBR writer and queue independently of system codec availability.
        let t=try Engine.inspect(src)[index]
        var packets=Data()
        let encoder=try LayerIII(rate:t.rate,kbps:fmt.kbps,channels:t.channels){packets.append($0)}
        let n=Int(t.seconds*Double(t.rate))
        for i in 0..<n {
            let value=Int16(12000*sin(2*Double.pi*330*Double(i)/Double(t.rate)))
            for _ in 0..<t.channels {try encoder.push(value)}
        }
        try encoder.finish()
        try require(abs(Double(packets.count)/fmt.estimate(t)-1)<=0.1,"MP3 estimate")
        try packets.write(to:dst)
        let audio=try AVAudioFile(forReading:dst,commonFormat:.pcmFormatFloat32,interleaved:false)
        let seconds=Double(audio.length)/audio.fileFormat.sampleRate
        try require(abs(t.seconds-seconds)<0.5,"CBR duration")
        return Report(kind:.mp3,passthrough:false,seconds:seconds,rms:0,bytes:dst.size,peaks:[])
    }
    try b.run(root,pro:true,extractor:extract,update:{_,i in order.append(i)})
    b=try Batch.load(root)
    try require(order==Array(0..<12) && b.items[3].failed && b.items.compactMap(\.report).count==11,"isolation")
    try Data(contentsOf:samples[0]).write(to:rows[3].input(root))
    order=[]
    try b.run(root,pro:true,retry:true,extractor:extract,update:{_,i in order.append(i)})
    try require(order==[3] && b.items.allSatisfy{$0.report != nil},"retry")
    let files=try b.exports(root)
    let zip=try Archive.zip(files)
    try FileManager.default.copyItem(at:zip,to:root.appendingPathComponent("batch.zip"))
    for file in files {
        try FileManager.default.linkItem(at:file,to:root.appendingPathComponent(file.lastPathComponent))
    }
    print("12 serial items, 11 successes, repaired #4, 12 archived")
}
do {
    if CommandLine.arguments.contains("--quality") {
        try MP3Quality.check(root) {url in
            guard let binary=ProcessInfo.processInfo.environment["TRACKCRATE_FFMPEG"] else {
                return try MP3Quality.nativePCM(url)
            }
            // Explicit alternative for CI hosts without an AudioComponent registry.
            let task=Process(), pipe=Pipe()
            task.executableURL=URL(fileURLWithPath:binary)
            task.arguments=["-v","error","-i",url.path,"-af","pan=mono|c0=c0","-f","f32le","-"]
            task.standardOutput=pipe
            try task.run()
            let pcm=pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus==0 else {throw Failure.damaged}
            return pcm.withUnsafeBytes {Array($0.bindMemory(to:Float.self))}
        }
    } else if CommandLine.arguments.contains("--portable") {
        for (i,url) in samples.enumerated() {
            for track in try Engine.inspect(url) {
                // Exercise the validation reader initializer even without a decoder service.
                let audio=AVURLAsset(url:url).tracks(withMediaType:.audio)[track.index]
                _=AVAssetReaderTrackOutput(track:audio,outputSettings:Engine.pcm16Settings)
                let target=root.appendingPathComponent("direct-\(i)-\(track.index).m4a")
                let bytes=try compressed(url,track.index)
                _=try compressed(url,track.index,target)
                let copy=try compressed(target,0)
                try require(bytes==copy && !copy.isEmpty,"AAC passthrough changed bytes")
                let ratio=Double(target.size)/Format().estimate(track)
                try require(abs(ratio-1)<=0.1,"M4A estimate")
                print(target.lastPathComponent,bytes.count,"AAC bytes unchanged, size ratio",ratio)
            }
        }
        let wave=root.appendingPathComponent("control.wav")
        var pcm=try Engine.waveHeader(count:88200,rate:44100,channels:1)
        try require(pcm.count==44,"WAV header size")
        for i in 0..<44100 {pcm.le(Int16(12000*sin(2*Double.pi*440*Double(i)/44100)))}
        try pcm.write(to:wave)
        let checked=try Engine.check(wave,.wav,false,1.0)
        try require(checked.bytes==88244 && checked.rms>0.2,"PCM readback")
        print("WAV round trip",checked.seconds,"s RMS",checked.rms)
        try stress(true)
    } else {
        for source in samples {try validateMedia(source)}
        let source=samples[0]
        let before=try SHA256.hash(data:Data(contentsOf:source))
        let tracks=try Engine.inspect(source)
        try require(tracks.count==2,"multi-track")
        for fmt in [Format(),Format(kind:.wav)]+[128,192,320].flatMap({[Format(kind:.mp3,kbps:$0),Format(kind:.m4a,kbps:$0,direct:false)]}) {
            let target=root.appendingPathComponent("out-\(fmt.kbps)-\(fmt.direct)."+fmt.kind.rawValue)
            let r=try Engine.extract(source,target,0,fmt)
            try require(r.passthrough==fmt.copy(tracks[0]) && r.rms>0.01 && abs(r.seconds-tracks[0].seconds)<=0.5,"integrity")
            print(target.lastPathComponent,r.bytes,r.seconds,"s RMS",r.rms)
        }
        _=try Engine.extract(source,root.appendingPathComponent("second.m4a"),1,Format())
        try require(try SHA256.hash(data:Data(contentsOf:source))==before,"source modified")
        try stress(false)
    }
} catch {
    print("FAIL",error)
    exit(1)
}
