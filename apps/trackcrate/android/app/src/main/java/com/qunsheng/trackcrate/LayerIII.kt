package com.qunsheng.trackcrate

import java.io.OutputStream
import kotlin.math.*

// ISO/IEC 11172-3 analysis window, long scalefactor bands.
private val halfWindow = intArrayOf(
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
64019,65290,66494,67629,68692,69679,70590,71420,72169,72835,73415,73908,74313,74630,74856,74992,75038)
private val alias = doubleArrayOf(-0.6,-0.535,-0.33,-0.185,-0.095,-0.041,-0.0142,-0.0037)
// ISO/IEC 11172-3, Annex B.7. Pair codes indexed by x * dimension + y.
// The leading 1 is a sentinel so leading zeroes survive integer storage.
private val h1 = intArrayOf(
    3,9,5,8
)
private val h5 = intArrayOf(
    3,10,70,133,11,9,68,132,71,69,135,257,134,65,129,256
)
private val h10 = intArrayOf(
    3,10,74,279,547,542,524,1041,11,19,72,140,274,533,268,263,
    75,73,143,277,544,1064,531,518,142,141,278,546,1070,1047,530,1031,
    276,275,545,1071,1051,1046,1033,1027,543,534,1065,1050,2069,2068,1029,2051,
    270,269,522,1035,1040,1030,2053,2049,521,264,519,1032,1028,2052,2050,2048
)
private val h16 = intArrayOf(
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
)
private val h24 = intArrayOf(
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
)
private val bands48000 = intArrayOf(0,4,8,12,16,20,24,30,36,42,50,60,72,88,106,128,156,190,230,276,330,384,576)
private val bands32000 = intArrayOf(0,4,8,12,16,20,24,30,36,44,54,66,82,102,126,156,194,240,296,364,448,550,576)
private val bands44100 = intArrayOf(0,4,8,12,16,20,24,30,36,44,52,62,74,90,110,134,162,196,238,288,342,418,576)
private val window = DoubleArray(512) { i ->
    halfWindow[min(i,512-i)] / (if (i/64%2 == 1) -2097152.0 else 2097152.0)
}
private val matrix = DoubleArray(2048) { i -> cos((2*(i/64)+1)*(i%64-16)*PI/64) }
private val mdct = DoubleArray(648) { i ->
    val t = i%36 + 0.5
    sin(PI/36*t)*cos(PI/36*(t+9)*(2*(i/36)+1))/9
}
private class Bits(size: Int) {
    val bytes = ByteArray(size)
    var count = 0
    fun put(value: Int, width: Int) {
        for (i in width-1 downTo 0) {
            val bit = ((value ushr i) and 1) shl (7-count%8)
            bytes[count/8] = (bytes[count/8].toInt() or bit).toByte()
            count++
        }
    }
}
private class Codebook(val id:Int,val dim:Int,val words:IntArray,val lin:Int=0) {
    fun word(a:Int,b:Int)=words[min(a,15)*dim+min(b,15)]
    fun cost(q:IntArray,start:Int,end:Int):Int {
        var bits=0
        for (i in start until end step 2) {
            bits+=31-word(q[i],q[i+1]).countLeadingZeroBits()
            for (j in i..i+1) if (q[j]>0) bits+=1+(if (q[j]>=15) lin else 0)
        }
        return bits
    }
}
private val zero=Codebook(0,1,intArrayOf(1))
private val smallBooks=listOf(Codebook(1,2,h1),Codebook(5,4,h5),Codebook(10,8,h10))
private val escapeBooks=listOf(
    listOf(1,2,3,4,6,8,10,13).mapIndexed {i,n->Codebook(16+i,16,h16,n)},
    listOf(4,5,6,7,8,9,11,13).mapIndexed {i,n->Codebook(24+i,16,h24,n)}
)

private class Granule(x:DoubleArray,bands:IntArray,floors:IntArray,target:Int) {
    val gain=max(target,floors.max())
    val scales=IntArray(21)
    val q=IntArray(576)
    val ends:IntArray
    val r0:Int
    val r1:Int
    val tail:Int
    val books=Array(3){zero}
    var length=0
    init {
        for (b in 0..21) {
            // Beyond the peak limit refine quieter bands in full octaves.
            val limit=if (b<11) 15 else if (b<21) 7 else 0
            val scale=min(limit,(gain-max(target,floors[b]))/4)
            if (b<21) scales[b]=scale
            val factor=exp(ln(2.0)*((210-gain)/4.0+scale))
            for (i in bands[b] until bands[b+1]) {
                val v=abs(x[i])*factor
                q[i]=min(8191,(sqrt(v*sqrt(v))+0.4054).toInt())
            }
        }
        if (scales.any {it>0}) length=74
        var stop=576
        while (stop>0 && q[stop-1]+q[stop-2]==0) stop-=2
        tail=stop
        while (stop>=4 && (stop-4 until stop).all {q[it]<=1}) {
            stop-=4
            length+=4+q[stop]+q[stop+1]+q[stop+2]+q[stop+3]
        }
        val active=bands.indexOfFirst {it>=stop}
        val a=max(1,active/2)
        val b=a+max(1,(active-a)/2)
        r0=a-1
        r1=b-a-1
        ends=intArrayOf(min(stop,bands[a]),min(stop,bands[b]),stop)
        var start=0
        for (region in ends.indices) {
            val end=ends[region]
            var peak=0
            for (i in start until end) peak=max(peak,q[i])
            if (peak>0) {
                var cost=Int.MAX_VALUE
                smallBooks.firstOrNull {it.dim>peak}?.let {
                    books[region]=it
                    cost=it.cost(q,start,end)
                }
                if (peak>=4) for (family in escapeBooks) {
                    val book=family.first {peak-15 < (1 shl it.lin)}
                    val n=book.cost(q,start,end)
                    if (n<cost) {books[region]=book;cost=n}
                }
                length+=cost
            }
            start=end
        }
    }
    companion object {
        fun fit(x:DoubleArray,bands:IntArray,budget:Int):Granule {
            val floors=IntArray(22) { b->
                var peak=1e-20
                for (i in bands[b] until bands[b+1]) peak=max(peak,abs(x[i]))
                max(0,ceil(210+4*log2(peak)-16*log2(8191.0)/3).toInt())
            }
            var low=max(0,floors.max()-60)
            var high=255
            while (low<high) {
                val mid=(low+high)/2
                if (Granule(x,bands,floors,mid).length<=budget) high=mid else low=mid+1
            }
            return Granule(x,bands,floors,high)
        }
    }
    fun write(x:DoubleArray,side:Bits,data:Bits) {
        val begin=data.count
        val shaped=scales.any {it>0}
        side.put(length,12)
        side.put(ends[2]/2,9)
        side.put(gain,8)
        side.put(if (shaped) 15 else 0,4)
        side.put(0,1)
        for (book in books) side.put(book.id,5)
        side.put(r0,4)
        side.put(r1,3)
        side.put(3,3) // preflag=0, scalefac_scale=1, count1 table B
        if (shaped) for (b in scales.indices) data.put(scales[b],if (b<11) 4 else 3)
        var start=0
        for (region in ends.indices) {
            val book=books[region]
            val end=ends[region]
            if (book.id!=0) for (i in start until end step 2) {
                val word=book.word(q[i],q[i+1])
                data.put(word,31-word.countLeadingZeroBits())
                for (j in i..i+1) if (q[j]>0) {
                    if (q[j]>=15) data.put(q[j]-15,book.lin)
                    data.put(if (x[j]<0) 1 else 0,1)
                }
            }
            start=end
        }
        for (i in start until tail step 4) {
            val pattern=q[i]*8+q[i+1]*4+q[i+2]*2+q[i+3]
            data.put(15-pattern,4)
            for (j in i until i+4) if (q[j]>0) data.put(if (x[j]<0) 1 else 0,1)
        }
        check(data.count-begin==length)
    }
}

private class Analysis {
    private val history = DoubleArray(512)
    private val sub = DoubleArray(1152)
    private val x = DoubleArray(576)
    private val y = DoubleArray(64)
    fun spectrum(pcm: DoubleArray, start: Int, channels: Int): DoubleArray {
        for (t in 0..17) {
            history.copyInto(history,32,0,480)
            for (i in 0..31) history[i] = pcm[start+(32*t+31-i)*channels]
            for (k in 0..63) {
                var sum=0.0
                for (j in k..511 step 64) sum += history[j]*window[j]
                y[k]=sum
            }
            for (band in 0..31) {
                var sum=0.0
                for (k in 0..63) sum += y[k]*matrix[band*64+k]
                sub[band*36+18+t] = if (band*t%2==0) sum else -sum
            }
        }
        for (band in 0..31) {
            for (k in 0..17) {
                var sum=0.0
                for (j in 0..35) sum += sub[band*36+j]*mdct[k*36+j]
                x[band*18+k]=sum
            }
            sub.copyInto(sub,band*36,band*36+18,band*36+36)
            if (band>0) for (i in 0..7) {
                val a=band*18-1-i
                val b=band*18+i
                val c=alias[i]
                val d=sqrt(1+c*c)
                val u=x[a]
                val v=x[b]
                x[a]=(u+c*v)/d
                x[b]=(v-c*u)/d
            }
        }
        return x
    }
}

class LayerIII(private val rate:Int, private val kbps:Int, private val channels:Int, private val out:OutputStream) {
    private val bank = Array(channels) { Analysis() }
    private val bands = when(rate) { 48000 -> bands48000; 32000 -> bands32000; else -> bands44100 }
    private val pcm = DoubleArray(1152*channels)
    private var pos = 0
    private var pad = 0
    init {
        out.write(byteArrayOf(73,68,51,3,0,0,0,0,0,21,84,83,83,69,0,0,0,11,0,0,0))
        out.write("TrackCrate".toByteArray())
    }
    fun push(sample:Short) {
        pcm[pos++]=sample/32768.0
        if (pos==pcm.size) {
            frame()
            pos=0
        }
    }
    fun finish() {
        repeat(1056*channels) { push(0) }
        while (pos>0) push(0)
    }
    private fun frame() {
        pad += 144000*kbps%rate
        val extra=pad/rate
        pad %= rate
        val size=144000*kbps/rate+extra
        val mono=channels==1
        val header=if (mono) 21 else 36
        val budget=min(4095,(size-header)*4/channels)
        val side=Bits(header)
        val data=Bits(size-header)
        side.put(0xfffb,16)
        side.put(when(kbps){128->9;192->11;else->14},4)
        side.put(when(rate){48000->1;32000->2;else->0},2)
        side.put(extra,1)
        side.put(0,1)
        side.put(if (mono) 192 else 0,8)
        side.put(0,if (mono) 18 else 20)
        for (g in 0..1) for (ch in bank.indices) {
            val x=bank[ch].spectrum(pcm,g*576*channels+ch,channels)
            Granule.fit(x,bands,budget).write(x,side,data)
        }
        out.write(side.bytes)
        out.write(data.bytes)
    }
}
