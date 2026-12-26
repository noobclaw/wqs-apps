import Foundation

// MPEG-1 Layer III, long blocks, independent CBR frames. ISO/IEC 11172-3
// analysis window (integer half), long scalefactor bands and pair table 5.
private let halfWindow = [
0,-1,-1,-1,-1,-1,-1,-2,-2,-2,-2,-3,-3,-4,-4,-5,
-5,-6,-7,-7,-8,-9,-10,-11,-13,-14,-16,-17,-19,-21,-24,-26,
-29,-31,-35,-38,-41,-45,-49,-53,-58,-63,-68,-73,-79,-85,-91,-97,
-104,-111,-117,-125,-132,-139,-147,-154,-161,-169,-176,-183,-190,-196,-202,-208,
-213,-218,-222,-225,-227,-228,-228,-227,-224,-221,-215,-208,-200,-189,-177,-163,
-146,-127,-106,-83,-57,-29,2,36,72,111,153,197,244,294,347,401,
459,519,581,645,711,779,848,919,991,1064,1137,1210,1283,1356,1428,1498,
1567,1634,1698,1759,1817,1870,1919,1962,2001,2032,2057,2075,2085,2087,2080,2063,
2037,2000,1952,1893,1822,1739,1644,1535,1414,1280,1131,970,794,605,402,185,
-45,-288,-545,-814,-1095,-1388,-1692,-2006,-2330,-2663,-3004,-3351,-3705,-4063,-4425,-4788,
-5153,-5517,-5879,-6237,-6589,-6935,-7271,-7597,-7910,-8209,-8491,-8755,-8998,-9219,-9416,-9585,
-9727,-9838,-9916,-9959,-9966,-9935,-9863,-9750,-9592,-9389,-9139,-8840,-8492,-8092,-7640,-7134,
-6574,-5959,-5288,-4561,-3776,-2935,-2037,-1082,-70,998,2122,3300,4533,5818,7154,8540,
9975,11455,12980,14548,16155,17799,19478,21189,22929,24694,26482,28289,30112,31947,33791,35640,
37489,39336,41176,43006,44821,46617,48390,50137,51853,53534,55178,56778,58333,59838,61289,62684,
64019,65290,66494,67629,68692,69679,70590,71420,72169,72835,73415,73908,74313,74630,74856,74992,75038]
private let window = (0..<512).map { i -> Double in
    let sign = (i/64 % 2 == 1) ? -1.0 : 1.0
    return Double(halfWindow[min(i,512-i)]) * sign / 2097152
}
private let matrix = (0..<2048).map { i -> Double in
    let a = Double(2*(i/64)+1)
    let b = Double(i%64-16)
    return cos(a*b*Double.pi/64)
}
private let mdct = (0..<648).map { i -> Double in
    let p = Double.pi / 36
    let t = Double(i%36)+0.5
    return sin(p*t) * cos(p*(t+9)*Double(2*(i/36)+1)) / 9
}
private let alias = [-0.6,-0.535,-0.33,-0.185,-0.095,-0.041,-0.0142,-0.0037]
private let codes = [1,2,6,5,3,1,4,4,7,5,7,1,6,1,1,0]
private let lengths = [1,3,6,7,3,3,6,7,6,6,7,8,7,6,7,8]

private struct Bits {
    var bytes = [UInt8]()
    var count = 0
    mutating func put(_ value:Int,_ width:Int) {
        for s in (0..<width).reversed() {
            if count%8 == 0 { bytes.append(0) }
            bytes[count/8] |= UInt8((value >> s) & 1) << (7-count%8)
            count += 1
        }
    }
    mutating func append(_ other:Bits) {
        for i in 0..<other.count {put(Int(other.bytes[i/8]) >> (7-i%8),1)}
    }
}

private final class Analysis {
    var history = [Double](repeating:0,count:512)
    var sub = [Double](repeating:0,count:1152)
    func spectrum(_ pcm:[Double], _ start:Int, _ channels:Int) -> [Double] {
        var y = [Double](repeating:0,count:64)
        var x = [Double](repeating:0,count:576)
        for t in 0..<18 {
            for i in (32..<512).reversed() {history[i]=history[i-32]}
            for i in 0..<32 {history[i]=pcm[start+(32*t+31-i)*channels]}
            for k in 0..<64 {
                var sum = 0.0
                for j in stride(from:k,to:512,by:64) {sum += history[j]*window[j]}
                y[k]=sum
            }
            for band in 0..<32 {
                var sum = 0.0
                for k in 0..<64 {sum += y[k]*matrix[band*64+k]}
                sub[band*36+18+t] = band*t%2 == 0 ? sum : -sum
            }
        }
        for band in 0..<32 {
            for k in 0..<18 {
                var sum = 0.0
                for j in 0..<36 {sum += sub[band*36+j]*mdct[k*36+j]}
                x[band*18+k]=sum
            }
            for k in 0..<18 {sub[band*36+k]=sub[band*36+18+k]}
            if band>0 {
                for i in 0..<8 {
                    let a=band*18-1-i, b=band*18+i, c=alias[i], d=sqrt(1+c*c)
                    let u=x[a], v=x[b]
                    x[a]=(u+c*v)/d
                    x[b]=(v-c*u)/d
                }
            }
        }
        return x
    }
}

final class LayerIII {
    private let rate:Int, kbps:Int, channels:Int, bands:[Int], bank:[Analysis]
    private var pad = 0
    private var pcm = [Double]()
    private let output:(Data)throws->Void
    init(rate:Int,kbps:Int,channels:Int,output:@escaping(Data)throws->Void) throws {
        self.rate=rate
        self.kbps=kbps
        self.channels=channels
        self.output=output
        bank=(0..<channels).map {_ in Analysis()}
        switch rate {
        case 48000: bands=[0,4,8,12,16,20,24,30,36,42,50,60,72,88,106,128,156,190,230,276,330,384,576]
        case 32000: bands=[0,4,8,12,16,20,24,30,36,44,54,66,82,102,126,156,194,240,296,364,448,550,576]
        default: bands=[0,4,8,12,16,20,24,30,36,44,52,62,74,90,110,134,162,196,238,288,342,418,576]
        }
        try output(Data([73,68,51,3,0,0,0,0,0,21,84,83,83,69,0,0,0,11,0,0,0])+Data("TrackCrate".utf8))
    }
    func push(_ sample:Int16) throws {
        pcm.append(Double(sample)/32768)
        if pcm.count==1152*channels {try frame()}
    }
    func finish() throws {
        for _ in 0..<(1056*channels) {try push(0)}
        if !pcm.isEmpty {
            pcm += Array(repeating:0,count:1152*channels-pcm.count)
            try frame()
        }
    }
    private func frame() throws {
        pad += 144000*kbps%rate
        let extra = pad/rate
        pad %= rate
        let size = 144000*kbps/rate+extra
        let index = kbps==128 ? 9 : kbps==192 ? 11 : 14
        let sr = rate==48000 ? 1 : rate==32000 ? 2 : 0
        let mono = channels==1
        let budget = min(4095,(size-(mono ? 21 : 36))*4/channels)
        var side=Bits(), data=Bits()
        side.put(0xfffb,16)
        side.put(index,4)
        side.put(sr,2)
        side.put(extra,1)
        side.put(0,1)
        side.put(mono ? 0xc0 : 0,8)
        side.put(0,mono ? 18 : 20)
        for g in 0..<2 {
            for ch in 0..<channels {
                let x=bank[ch].spectrum(pcm,g*576*channels+ch,channels)
                let peak=x.reduce(0.0){max($0,abs($1))}
                let gain=max(0,min(255,Int(ceil(210+4*log2(max(peak,1e-14)/4.4)))))
                var bits=Bits(), q=[Int](repeating:0,count:576)
                for b in 0..<22 {
                    let range=bands[b]..<bands[b+1]
                    let top=range.reduce(0.0){max($0,abs(x[$1]))}
                    let limit=b<11 ? 15 : b<21 ? 7 : 0
                    let scale=min(limit,max(0,Int(floor(Double(gain-210)/4-log2(max(top,1e-14)/4.4)))))
                    if b<21 {bits.put(scale,b<11 ? 4 : 3)}
                    let factor=exp2(Double(210-gain)/4+Double(scale))
                    for i in range {
                        let v=abs(x[i])*factor
                        q[i]=min(3,Int(sqrt(v*sqrt(v))+0.405))
                    }
                }
                var pairs=0, used=bits.count
                for i in stride(from:0,to:576,by:2) {
                    let length=lengths[q[i]*4+q[i+1]]+(q[i]>0 ? 1 : 0)+(q[i+1]>0 ? 1 : 0)
                    if used+length>budget {break}
                    used += length
                    if q[i]+q[i+1]>0 {pairs=i/2+1}
                }
                for i in stride(from:0,to:2*pairs,by:2) {
                    let k=q[i]*4+q[i+1]
                    bits.put(codes[k],lengths[k])
                    for j in i...i+1 where q[j]>0 {bits.put(x[j]<0 ? 1 : 0,1)}
                }
                side.put(bits.count,12)
                side.put(pairs,9)
                side.put(gain,8)
                side.put(15,4)
                side.put(0,1)
                for _ in 0..<3 {side.put(5,5)}
                side.put(7,4)
                side.put(5,3)
                side.put(2,3)
                data.append(bits)
            }
        }
        var packet=Data(side.bytes+data.bytes)
        packet.count=size
        try output(packet)
        pcm.removeAll(keepingCapacity:true)
    }
}
