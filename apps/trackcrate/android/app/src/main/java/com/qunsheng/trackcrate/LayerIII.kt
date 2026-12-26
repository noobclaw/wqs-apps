package com.qunsheng.trackcrate

import java.io.OutputStream
import kotlin.math.*

// ISO/IEC 11172-3 analysis window, long scalefactor bands and pair table 5.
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
private val codes = intArrayOf(1,2,6,5,3,1,4,4,7,5,7,1,6,1,1,0)
private val lengths = intArrayOf(1,3,6,7,3,3,6,7,6,6,7,8,7,6,7,8)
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
            val peak=x.maxOf { abs(it) }
            val gain=ceil(210+4*log2(max(peak,1e-14)/4.4)).toInt().coerceIn(0,255)
            val begin=data.count
            val q=IntArray(576)
            for (b in 0..21) {
                val range=bands[b] until bands[b+1]
                var top=0.0
                for (i in range) top=max(top,abs(x[i]))
                val limit=if (b<11) 15 else if (b<21) 7 else 0
                val scale=floor((gain-210)/4.0-log2(max(top,1e-14)/4.4)).toInt().coerceIn(0,limit)
                if (b<21) data.put(scale,if (b<11) 4 else 3)
                val factor=exp(ln(2.0)*((210-gain)/4.0+scale))
                for (i in range) {
                    val v=abs(x[i])*factor
                    q[i]=min(3,(sqrt(v*sqrt(v))+0.405).toInt())
                }
            }
            var pairs=0
            var used=data.count-begin
            for (i in 0..575 step 2) {
                used += lengths[q[i]*4+q[i+1]]+min(q[i],1)+min(q[i+1],1)
                if (used>budget) break
                if (q[i]+q[i+1]>0) pairs=i/2+1
            }
            for (i in 0 until 2*pairs step 2) {
                val k=q[i]*4+q[i+1]
                data.put(codes[k],lengths[k])
                for (j in i..i+1) if (q[j]>0) data.put(if (x[j]<0) 1 else 0,1)
            }
            side.put(data.count-begin,12)
            side.put(pairs,9)
            side.put(gain,8)
            side.put(15,4)
            side.put(0,1)
            repeat(3) { side.put(5,5) }
            side.put(7,4)
            side.put(5,3)
            side.put(2,3)
        }
        out.write(side.bytes)
        out.write(data.bytes)
    }
}
