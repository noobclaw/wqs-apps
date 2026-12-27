import Foundation

// MPEG-1 Layer III, long blocks, independent CBR frames. ISO/IEC 11172-3
// analysis window (integer half), long scalefactor bands.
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
// ISO/IEC 11172-3, Annex B.7. Pair codes indexed by x * dimension + y.
// The leading 1 is a sentinel so leading zeroes survive integer storage.
private let h1 = [
    3,9,5,8
]
private let h5 = [
    3,10,70,133,11,9,68,132,71,69,135,257,134,65,129,256
]
private let h10 = [
    3,10,74,279,547,542,524,1041,11,19,72,140,274,533,268,263,
    75,73,143,277,544,1064,531,518,142,141,278,546,1070,1047,530,1031,
    276,275,545,1071,1051,1046,1033,1027,543,534,1065,1050,2069,2068,1029,2051,
    270,269,522,1035,1040,1030,2053,2049,521,264,519,1032,1028,2052,2050,2048
]
private let h16 = [
    3,21,78,300,586,575,1134,1117,2220,2197,2186,4338,4321,4291,8568,529,
    11,20,76,148,291,574,565,559,1107,1099,1092,2167,4297,2155,4303,265,
    79,77,151,294,579,570,1127,1114,2209,1096,2175,2165,2158,4305,4302,528,
    301,149,295,581,576,1138,1123,1111,2206,2188,4348,4308,4295,8579,8557,1050,
    587,292,580,577,1139,1125,2227,2212,2203,4360,4342,4322,8587,8574,8554,521,
    578,286,571,568,1126,2233,2221,4361,2190,4349,4328,8592,8580,8570,16829,1040,
    1135,566,564,1124,2232,2226,2208,2181,4353,4340,4324,4313,8577,8558,17099,1034,
    1122,560,1115,1112,2213,2205,2196,4357,4344,8599,8589,8564,8572,33657,33652,1032,
    1109,1108,1105,2207,2204,2191,4356,4345,8619,8593,8584,8575,17111,17097,17092,1031,
    2202,1100,1097,2189,2179,4352,4341,8618,8598,8586,8576,17119,8551,17094,8544,2059,
    2187,2177,1091,2173,4343,4329,4325,4315,8585,17127,17121,17104,33653,33650,16823,1028,
    4339,2168,2166,2163,4323,4319,8588,17130,17126,17120,17105,17096,17090,8415,16820,2054,
    4298,4320,4318,4314,4312,8581,8578,8573,8556,33656,16827,17091,16824,16821,67264,2052,
    17131,4307,4306,4304,8562,8571,17118,17107,17098,67271,33651,33645,33644,134531,33633,2050,
    8569,8561,2150,4283,17110,17106,8550,17095,17093,33634,67270,33639,134530,33638,16818,2048,
    524,266,263,523,522,1041,1035,1033,2061,2060,2058,2055,2053,2051,2049,259
]
private let h24 = [
    31,29,110,208,402,774,760,1458,1450,2717,2701,2697,2669,2565,5128,600,
    30,28,53,102,199,386,378,728,721,710,1351,1369,1343,1321,1303,298,
    111,54,105,202,196,384,376,733,719,706,694,1364,1339,1319,2589,146,
    209,103,203,198,390,381,372,732,716,702,690,1349,1335,1317,1295,144,
    403,200,197,391,383,374,368,722,712,700,1376,1347,1330,1309,2588,142,
    775,194,385,382,375,370,726,714,704,692,1365,1341,1325,1305,1286,140,
    761,379,377,373,369,727,718,707,697,1371,1354,1332,1315,1296,2568,138,
    1459,371,367,365,723,715,708,699,1377,1356,1337,1322,1307,2579,2429,273,
    1451,724,720,717,713,705,698,689,681,1344,1327,1310,1292,2562,2425,272,
    1359,711,709,703,701,693,686,1357,1345,1329,1313,1299,2569,2427,2419,267,
    2716,696,695,691,687,1368,1355,1338,1328,1314,1301,2578,2431,2421,2414,266,
    2700,1370,683,680,676,1342,1333,1323,1311,1300,1287,2561,2423,2416,2410,262,
    2696,1346,1340,1336,1331,1326,1316,1308,1293,1285,2560,2424,2418,2412,2407,260,
    2668,1324,1320,1318,1312,1306,1297,1290,2563,2428,2422,2417,2413,2409,2405,258,
    5129,1304,1302,1298,1291,1288,1283,2430,2426,2420,2415,2411,2408,2406,2404,256,
    299,148,147,145,143,141,139,137,135,134,132,263,261,259,257,19
]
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
}

private struct Codebook {
    let id:Int, dim:Int, lin:Int, words:[Int]
    init(_ id:Int,_ dim:Int,_ words:[Int],_ lin:Int=0) {
        self.id=id
        self.dim=dim
        self.words=words
        self.lin=lin
    }
    func word(_ a:Int,_ b:Int)->Int { words[min(a,15)*dim+min(b,15)] }
    func cost(_ q:[Int],_ start:Int,_ end:Int)->Int {
        var bits=0
        for i in stride(from:start,to:end,by:2) {
            bits += Int.bitWidth-1-word(q[i],q[i+1]).leadingZeroBitCount
            for j in i...i+1 where q[j]>0 {bits += 1 + (q[j]>=15 ? lin : 0)}
        }
        return bits
    }
}
private let smallBooks=[Codebook(1,2,h1),Codebook(5,4,h5),Codebook(10,8,h10)]
private let escapeBooks=[
    [1,2,3,4,6,8,10,13].enumerated().map {Codebook(16+$0.offset,16,h16,$0.element)},
    [4,5,6,7,8,9,11,13].enumerated().map {Codebook(24+$0.offset,16,h24,$0.element)}
]

private struct Granule {
    let gain:Int, scales:[Int], q:[Int], ends:[Int], r0:Int, r1:Int, tail:Int
    var books=[Codebook]()
    var length:Int

    init(_ x:[Double],_ bands:[Int],_ floors:[Int],_ target:Int) {
        let global=max(target,floors.max()!)
        gain=global
        var sf=[Int](), values=[Int](repeating:0,count:576)
        for b in 0..<22 {
            // scalefac_scale=1. Once the loudest band reaches the escape limit,
            // refine quieter bands in full octaves without clipping the peak.
            let scale=min(b<11 ? 15 : b<21 ? 7 : 0,(global-max(target,floors[b]))/4)
            if b<21 {sf.append(scale)}
            let factor=exp2(Double(210-global)/4+Double(scale))
            for i in bands[b]..<bands[b+1] {
                let v=abs(x[i])*factor
                values[i]=min(8191,Int(sqrt(v*sqrt(v))+0.4054))
            }
        }
        q=values
        scales=sf.contains(where:{$0>0}) ? sf : []
        length=scales.isEmpty ? 0 : 74
        var stop=576
        while stop>0 && values[stop-1]+values[stop-2]==0 {stop-=2}
        tail=stop
        // Table B codes the trailing groups of four coefficients of magnitude <= 1.
        while stop>=4 && values[(stop-4)..<stop].allSatisfy({$0<=1}) {
            stop-=4
            length += 4 + values[stop..<stop+4].reduce(0,+)
        }
        let active=bands.firstIndex(where:{$0>=stop})!
        let a=max(1,active/2), b=a+max(1,(active-a)/2)
        r0=a-1
        r1=b-a-1
        ends=[min(stop,bands[a]),min(stop,bands[b]),stop]
        var start=0
        for end in ends {
            let peak=values[start..<end].max() ?? 0
            var best=Codebook(0,1,[1]), cost=peak==0 ? 0 : Int.max
            if peak>0 {
                if let small=smallBooks.first(where:{$0.dim>peak}) {
                    best=small
                    cost=small.cost(values,start,end)
                }
                if peak>=4 {
                    for family in escapeBooks {
                        let book=family.first(where:{peak-15 < (1 << $0.lin)})!
                        let n=book.cost(values,start,end)
                        if n<cost {best=book;cost=n}
                    }
                }
            }
            books.append(best)
            length+=cost
            start=end
        }
    }

    static func fit(_ x:[Double],_ bands:[Int],_ budget:Int)->Granule {
        let quantizerRange: Double = 16.0 * log2(8191.0) / 3.0
        var floors = [Int](repeating: 0, count: 22)
        for b in 0..<22 {
            var peak: Double = 0.0
            for i in bands[b]..<bands[b + 1] {
                peak = max(peak, abs(x[i]))
            }
            let logPeak: Double = log2(max(peak, 1e-20))
            let gain: Double = 210.0 + 4.0 * logPeak
            let minimumGain: Int = Int(ceil(gain - quantizerRange))
            floors[b] = max(0, minimumGain)
        }
        var low=max(0,floors.max()!-60), high=255
        while low<high {
            let mid=(low+high)/2
            if Granule(x,bands,floors,mid).length<=budget {high=mid}
            else {low=mid+1}
        }
        return Granule(x,bands,floors,high)
    }

    func write(_ x:[Double],_ side:inout Bits,_ data:inout Bits) {
        let begin=data.count
        side.put(length,12)
        side.put(ends[2]/2,9)
        side.put(gain,8)
        side.put(scales.isEmpty ? 0 : 15,4)
        side.put(0,1)
        for book in books {side.put(book.id,5)}
        side.put(r0,4)
        side.put(r1,3)
        side.put(3,3) // preflag=0, scalefac_scale=1, count1table_select=1
        for (b,s) in scales.enumerated() {data.put(s,b<11 ? 4 : 3)}
        var start=0
        for (book,end) in zip(books,ends) {
            if book.id != 0 {
                for i in stride(from:start,to:end,by:2) {
                    let word=book.word(q[i],q[i+1])
                    data.put(word,Int.bitWidth-1-word.leadingZeroBitCount)
                    for j in i...i+1 where q[j]>0 {
                        if q[j]>=15 {data.put(q[j]-15,book.lin)}
                        data.put(x[j]<0 ? 1 : 0,1)
                    }
                }
            }
            start=end
        }
        for i in stride(from:start,to:tail,by:4) {
            let pattern=q[i]*8+q[i+1]*4+q[i+2]*2+q[i+3]
            data.put(15-pattern,4)
            for j in i..<i+4 where q[j]>0 {data.put(x[j]<0 ? 1 : 0,1)}
        }
        precondition(data.count-begin==length)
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
                Granule.fit(x,bands,budget).write(x,&side,&data)
            }
        }
        var packet=Data(side.bytes+data.bytes)
        packet.count=size
        try output(packet)
        pcm.removeAll(keepingCapacity:true)
    }
}
