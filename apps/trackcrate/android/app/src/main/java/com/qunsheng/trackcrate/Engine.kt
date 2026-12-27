package com.qunsheng.trackcrate

import android.media.*
import kotlinx.serialization.Serializable
import java.io.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*

@Serializable
data class Track(val index:Int, val codec:String, val rate:Int, val channels:Int, val seconds:Double, val bits:Int) {
    val technical get() = "$codec · ${rate/1000.0} kHz · $channels ch"
}
@Serializable
data class Format(val kind:String="m4a", val kbps:Int=192, val direct:Boolean=true) {
    fun passthrough(t:Track) = kind=="m4a" && direct && t.codec=="AAC"
    fun estimate(t:Track):Double = when (kind) {
        "wav" -> 44.0 + (t.seconds * t.rate).roundToLong() * t.channels * 2
        "mp3" -> {
            // Mirror LayerIII.finish, including the filterbank tail, CBR padding and ID3.
            val hz = encodingRate(t.rate)
            val frames = ceil(((t.seconds * hz).roundToLong() + 1056) / 1152.0)
            31 + floor(frames * 144000 * kbps / hz)
        }
        else -> {
            val bps = if (passthrough(t) && t.bits>0) t.bits else kbps*1000
            // Budget fixed boxes and muxer padding between AVAssetWriter and MediaMuxer,
            // then one 32-bit stsz entry per 1024-sample AAC access unit.
            val packets = ceil(t.seconds * (if (passthrough(t)) t.rate else encodingRate(t.rate)) / 1024)
            (t.seconds * bps / 8).roundToLong() + 2304 + 4 * packets
        }
    }
}
@Serializable
data class Report(val kind:String,val passthrough:Boolean,val seconds:Double,val rms:Double,val bytes:Long,val peaks:List<Double>)

private inline fun <T> File.media(use:(MediaExtractor)->T):T {
    val reader=MediaExtractor()
    try {
        FileInputStream(this).use { reader.setDataSource(it.fd) }
        return use(reader)
    } finally { reader.release() }
}

private fun MediaFormat.mime() = getString(MediaFormat.KEY_MIME).orEmpty()
private fun MediaFormat.rate() = getInteger(MediaFormat.KEY_SAMPLE_RATE)
private fun MediaFormat.channels() = getInteger(MediaFormat.KEY_CHANNEL_COUNT)
private fun MediaExtractor.audioTracks() = (0 until trackCount).filter { getTrackFormat(it).mime().startsWith("audio/") }

internal fun pcm16(data:ByteBuffer,encoding:Int):ByteBuffer {
    data.order(ByteOrder.LITTLE_ENDIAN)
    if (encoding==AudioFormat.ENCODING_PCM_16BIT || encoding==AudioFormat.ENCODING_DEFAULT) return data
    val width=when (encoding) {
        AudioFormat.ENCODING_PCM_FLOAT,AudioFormat.ENCODING_PCM_32BIT -> 4
        AudioFormat.ENCODING_PCM_24BIT_PACKED -> 3
        AudioFormat.ENCODING_PCM_8BIT -> 1
        else -> error("Unsupported PCM encoding $encoding")
    }
    require(data.remaining()%width==0)
    val out=ByteBuffer.allocate(data.remaining()/width*2).order(ByteOrder.LITTLE_ENDIAN)
    while (data.hasRemaining()) {
        val sample=when (encoding) {
            AudioFormat.ENCODING_PCM_FLOAT -> data.float.let {
                if (it.isFinite()) (it.coerceIn(-1f,1f)*32768).roundToInt() else 0
            }
            AudioFormat.ENCODING_PCM_32BIT -> data.int shr 16
            AudioFormat.ENCODING_PCM_24BIT_PACKED -> {
                data.get() // discard least significant byte
                data.short.toInt()
            }
            else -> ((data.get().toInt() and 255)-128) shl 8
        }
        out.putShort(sample.coerceIn(-32768,32767).toShort())
    }
    out.flip()
    return out
}

private fun MediaFormat.pcm(data:ByteBuffer)=pcm16(data,
    if (containsKey(MediaFormat.KEY_PCM_ENCODING)) getInteger(MediaFormat.KEY_PCM_ENCODING)
    else AudioFormat.ENCODING_PCM_16BIT)

internal fun encodingRate(rate:Int)=when (rate) {32000,44100,48000->rate;else->44100}
internal fun muxTime(time:Long,start:Long,last:Long)=max(last+1,max(0L,time-start))

// Phase is in units of 1 / outputRate input frames. Retain the last frame
// across codec buffers so a boundary never resets interpolation.
internal class PcmStream(val rate:Int,val channels:Int) {
    private var phase=0L
    private var previousL=0.0
    private var previousR=0.0
    private var started=false
    private var inputRate=0
    private val buffer=ByteBuffer.allocate(16384).order(ByteOrder.LITTLE_ENDIAN)

    private fun flush(write:(ByteBuffer)->Unit) {
        if (buffer.position()==0) return
        buffer.flip()
        write(buffer)
        buffer.clear()
    }
    private fun emit(l:Double,r:Double,write:(ByteBuffer)->Unit) {
        if (buffer.remaining()<channels*2) flush(write)
        buffer.putShort(l.roundToInt().coerceIn(-32768,32767).toShort())
        if (channels==2) buffer.putShort(r.roundToInt().coerceIn(-32768,32767).toShort())
    }
    fun push(data:ByteBuffer,hz:Int,ch:Int,write:(ByteBuffer)->Unit) {
        require(hz>0 && ch>0 && data.remaining()%(2*ch)==0)
        if (inputRate!=0 && hz!=inputRate) finish(write)
        inputRate=hz
        while (data.hasRemaining()) {
            var l=data.short.toDouble()
            var r=if (ch==1) l else data.short.toDouble()
            if (ch>2) {
                // Android interleaved channel order: FL FR FC LFE BL BR [SL SR].
                // Quad has no center. Five channels omit LFE.
                var weight=1.0
                for (c in 2 until ch) {
                    val v=data.short.toDouble()
                    when {
                        c==2 && ch!=4 -> {l+=0.707*v;r+=0.707*v;weight+=0.707}
                        c==3 && ch>=6 -> {l+=0.25*v;r+=0.25*v;weight+=0.25}
                        (c-(if (ch==5) 3 else 2))%2==0 -> {l+=0.707*v;weight+=0.707}
                        else -> r+=0.707*v
                    }
                }
                l/=weight
                r/=weight
            }
            if (!started) {
                started=true
                phase=hz.toLong()
                emit(l,r,write)
            } else {
                while (phase<=rate) {
                    val f=phase.toDouble()/rate
                    emit(previousL+(l-previousL)*f,previousR+(r-previousR)*f,write)
                    phase+=hz
                }
                phase-=rate
            }
            previousL=l
            previousR=r
        }
    }
    fun finish(write:(ByteBuffer)->Unit) {
        while (started && phase<rate) {
            emit(previousL,previousR,write)
            phase+=inputRate
        }
        flush(write)
        started=false
    }
}

internal fun durationSeconds(format:MediaFormat,fallback:()->Double):Double {
    val us=if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0L
    return if (us>0) us/1e6 else fallback()
}

private fun File.durationFallback(id:Int):Double {
    val metadata=runCatching {
        val retriever=MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
        } finally {retriever.release()}
    }.getOrNull()
    if (metadata!=null && metadata>0) return metadata/1000.0
    return media { probe ->
        var seconds=0.0
        probe.decode(id) { buffer,hz,ch->seconds+=buffer.remaining()/(2.0*hz*ch)}
        seconds
    }
}

// Feed and drain alternately. Never retain a codec buffer after its callback returns.
private fun MediaExtractor.decode(index:Int, consume:(ByteBuffer,Int,Int)->Unit) {
    val fmt=getTrackFormat(index)
    selectTrack(index)
    if (fmt.mime()=="audio/raw") {
        val data=ByteBuffer.allocateDirect(262144).order(ByteOrder.LITTLE_ENDIAN)
        while (true) {
            data.clear()
            val size=readSampleData(data,0)
            if (size<0) break
            data.position(0).limit(size)
            if (size>0) consume(fmt.pcm(data),fmt.rate(),fmt.channels())
            advance()
        }
        return
    }
    val decoder=MediaCodec.createDecoderByType(fmt.mime())
    try {
        decoder.configure(fmt,null,null,0)
        decoder.start()
        val info=MediaCodec.BufferInfo()
        var inputDone=false
        var waits=0
        while (true) {
            if (!inputDone) {
                val i=decoder.dequeueInputBuffer(5000)
                if (i>=0) {
                    val size=readSampleData(decoder.getInputBuffer(i)!!,0)
                    if (size<0) {
                        decoder.queueInputBuffer(i,0,0,0,MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone=true
                    } else {
                        require(sampleFlags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED == 0)
                        decoder.queueInputBuffer(i,0,size,sampleTime,0)
                        advance()
                        waits=0
                    }
                }
            }
            val i=decoder.dequeueOutputBuffer(info,5000)
            if (i>=0) {
                waits=0
                try {
                    if (info.size>0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        val buffer=decoder.getOutputBuffer(i)!!.order(ByteOrder.LITTLE_ENDIAN)
                        val actual=decoder.getOutputFormat(i)
                        buffer.position(info.offset).limit(info.offset+info.size)
                        consume(actual.pcm(buffer),actual.rate(),actual.channels())
                    }
                } finally {decoder.releaseOutputBuffer(i,false)}
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            } else check(++waits<3000)
        }
    } finally { decoder.release() }
}

private class Aac(private val target:File, val rate:Int, val channels:Int, kbps:Int): Closeable {
    private val encoder=MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
    private val mux=MediaMuxer(target.path,MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private val info=MediaCodec.BufferInfo()
    private var track = -1
    private var frames=0L
    init {
        try {
            val fmt=MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC,rate,channels)
            fmt.setInteger(MediaFormat.KEY_AAC_PROFILE,MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            fmt.setInteger(MediaFormat.KEY_BIT_RATE,kbps*1000)
            encoder.configure(fmt,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()
        } catch(e:Exception) { close(); throw e }
    }
    private fun drain(final:Boolean) {
        var waits=0
        while (true) {
            val i=encoder.dequeueOutputBuffer(info,if (final) 10000L else 0L)
            if (i==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                if (track<0) {
                    track=mux.addTrack(encoder.outputFormat)
                    mux.start()
                }
            } else if (i>=0) {
                if (info.size>0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                    mux.writeSampleData(track,encoder.getOutputBuffer(i)!!,info)
                }
                encoder.releaseOutputBuffer(i,false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
            } else if (!final) return else check(++waits<1500)
        }
    }
    fun write(data:ByteBuffer?) {
        var waits=0
        do {
            drain(false)
            val i=encoder.dequeueInputBuffer(5000)
            if (i<0) { check(++waits<3000); continue }
            val buffer=encoder.getInputBuffer(i)!!
            val n=min(buffer.remaining(),data?.remaining() ?: 0)/(2*channels)*(2*channels)
            if (data!=null) {
                check(n>0)
                val end=data.limit()
                data.limit(data.position()+n)
                buffer.put(data)
                data.limit(end)
            }
            encoder.queueInputBuffer(i,0,n,frames*1000000/rate,if (data==null) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
            frames+=n/(2*channels)
            if (data==null) {drain(true);mux.stop();return}
        } while (data==null || data.hasRemaining())
    }
    override fun close() { try {encoder.release()} finally {mux.release()} }
}

object Engine {
    private class PreviewDone:RuntimeException()
    fun preview(file:File,index:Int):List<Double> {
        val peaks=mutableListOf<Double>()
        try {
            file.media { ex ->
                ex.decode(ex.audioTracks()[index]) { data,_,_ ->
                    while (data.remaining()>=2) {
                        var peak=0.0
                        repeat(min(512,data.remaining()/2)) {peak=max(peak,abs(data.short/32768.0))}
                        peaks.add(peak)
                        if (peaks.size==160) throw PreviewDone()
                    }
                }
            }
        } catch (_:PreviewDone) { /* Only a short preview is needed. */ }
        return if (peaks.isEmpty()) emptyList() else List(80){peaks[it*peaks.size/80]}
    }

    fun inspect(file:File):List<Track> = file.media { ex ->
        require((0 until ex.trackCount).any { ex.getTrackFormat(it).mime().startsWith("video/") })
        val tracks=ex.audioTracks().mapIndexed { index,id ->
            val f=ex.getTrackFormat(id)
            val seconds=durationSeconds(f) {file.durationFallback(id)}
            val codec=if (f.mime()==MediaFormat.MIMETYPE_AUDIO_AAC) "AAC" else f.mime().substringAfter('/').uppercase()
            require(seconds.isFinite() && seconds>0 && f.rate()>0 && f.channels()>0)
            var bits=if (f.containsKey(MediaFormat.KEY_BIT_RATE)) f.getInteger(MediaFormat.KEY_BIT_RATE) else 0
            if (bits<=0 && codec=="AAC") {
                // Some containers omit the average bitrate. Bound the probe for long imports.
                bits=file.media { probe ->
                    probe.selectTrack(id)
                    val buffer=ByteBuffer.allocateDirect(262144)
                    val start=probe.sampleTime
                    var total=0L
                    var span=seconds
                    while (probe.sampleTime>=0) {
                        if (probe.sampleTime-start>=10_000_000L) {
                            span=(probe.sampleTime-start)/1e6
                            break
                        }
                        buffer.clear()
                        val n=probe.readSampleData(buffer,0)
                        if (n<0) break
                        total+=n
                        if (!probe.advance()) break
                    }
                    (total*8/span).roundToInt()
                }
            }
            Track(index,codec,f.rate(),f.channels(),seconds,bits)
        }
        require(tracks.isNotEmpty())
        tracks
    }

    private fun direct(ex:MediaExtractor,index:Int,target:File) {
        val mux=MediaMuxer(target.path,MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            val track=mux.addTrack(ex.getTrackFormat(index))
            ex.selectTrack(index)
            mux.start()
            val bytes=ByteBuffer.allocateDirect(262144)
            val info=MediaCodec.BufferInfo()
            val start=ex.sampleTime
            var lastPts= -1L
            while (true) {
                bytes.clear()
                val size=ex.readSampleData(bytes,0)
                if (size<0) break
                require(ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED == 0)
                lastPts=muxTime(ex.sampleTime,start,lastPts)
                info.set(0,size,lastPts,MediaCodec.BUFFER_FLAG_KEY_FRAME)
                mux.writeSampleData(track,bytes,info)
                ex.advance()
            }
            mux.stop()
        } finally {mux.release()}
    }

    fun extract(source:File,target:File,index:Int,format:Format):Report {
        require(source!=target)
        val t=inspect(source)[index]
        val copy=format.passthrough(t)
        val tmp=File.createTempFile("mix",".${format.kind}",target.parentFile)
        try {
            source.media { ex ->
                val id=ex.audioTracks()[index]
                if (copy) direct(ex,id,tmp)
                else encodeDecoded(tmp,format) { consume -> ex.decode(id,consume) }
            }
            val report=verify(tmp,format.kind,copy,t.seconds)
            check(tmp.renameTo(target))
            return report
        } finally {tmp.delete()}
    }

    // Container metadata can describe only the AAC core. Let the decoder's
    // first PCM block determine both the stream layout and the file header.
    internal fun encodeDecoded(tmp:File,format:Format,decode:((ByteBuffer,Int,Int)->Unit)->Unit) {
        when {
            format.kind=="m4a" || format.kind=="mp3" -> {
                var aac:Aac?=null
                var mp3:LayerIII?=null
                var out:OutputStream?=null
                var stream:PcmStream?=null
                fun write(buffer:ByteBuffer) {
                    val encoder=mp3
                    if (encoder!=null) while (buffer.hasRemaining()) encoder.push(buffer.short)
                    else requireNotNull(aac).write(buffer)
                }
                try {
                    decode { data,actualRate,actualChannels ->
                        if (stream==null) {
                            val hz=encodingRate(actualRate)
                            val stereo=format.kind=="m4a" && format.kbps>128
                            val channels=if (stereo) 2 else min(2,actualChannels)
                            stream=PcmStream(hz,channels)
                            if (format.kind=="m4a") aac=Aac(tmp,hz,channels,format.kbps)
                            else {
                                val sink=tmp.outputStream().buffered()
                                out=sink
                                mp3=LayerIII(hz,format.kbps,channels,sink)
                            }
                        }
                        requireNotNull(stream).push(data,actualRate,actualChannels,::write)
                    }
                    requireNotNull(stream).finish(::write)
                    aac?.write(null)
                    mp3?.finish()
                } finally {aac?.close();out?.close()}
            }
            else -> RandomAccessFile(tmp,"rw").use { file ->
                var actualRate=0
                var actualChannels=0
                decode { data,rate,ch ->
                    if (actualRate==0) {
                        actualRate=rate
                        actualChannels=ch
                        file.seek(44)
                    }
                    require(actualRate==rate && actualChannels==ch)
                    while (data.hasRemaining()) file.channel.write(data)
                }
                val n=file.length()-44
                require(n in 1L..4294967259L)
                val h=ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
                h.put("RIFF".toByteArray()).putInt(n.toInt()+36).put("WAVEfmt ".toByteArray())
                h.putInt(16).putShort(1).putShort(actualChannels.toShort()).putInt(actualRate)
                h.putInt(actualRate*actualChannels*2).putShort((2*actualChannels).toShort()).putShort(16)
                h.put("data".toByteArray()).putInt(n.toInt())
                file.seek(0)
                file.write(h.array())
            }
        }
    }

    internal fun decodeFirst(file:File,consume:(ByteBuffer,Int,Int)->Unit) {
        file.media {ex->ex.decode(ex.audioTracks().first(),consume)}
    }

    fun verify(file:File,kind:String,copy:Boolean,expected:Double):Report {
        val header=ByteArray(44)
        DataInputStream(file.inputStream()).use { it.readFully(header) }
        fun tag(i:Int,s:String)=header.copyOfRange(i,i+s.length).contentEquals(s.toByteArray())
        require(when(kind) {
            "mp3" -> tag(0,"ID3") && header[3].toInt()==3 && header[31].toInt()==-1 && header[32].toInt()==-5
            "m4a" -> tag(4,"ftyp")
            else -> tag(0,"RIFF") && tag(8,"WAVE") && header[34].toInt()==16
        })
        var samples=0L
        var seconds=0.0
        var energy=0.0
        val peaks=DoubleArray(80)
        decodeFirst(file) { pcm,rate,ch ->
            val step=1.0/(rate*ch)
            while (pcm.remaining()>=2) {
                val x=pcm.short/32768.0
                val k=(seconds*80/expected).toInt().coerceIn(0,79)
                peaks[k]=max(peaks[k],abs(x))
                energy+=x*x
                samples++
                seconds+=step
            }
        }
        val rms=sqrt(energy/samples)
        check(rms>1e-4 && abs(seconds-expected)<=max(1.0,expected*0.02))
        return Report(kind,copy,seconds,rms,file.length(),peaks.toList())
    }
}
