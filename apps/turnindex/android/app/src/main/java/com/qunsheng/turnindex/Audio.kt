package com.qunsheng.turnindex

import android.content.Context
import android.net.Uri
import java.io.DataInputStream
import java.io.InputStream
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

// All working copies use interleaved signed 16-bit little-endian PCM, independent of the source container.
object Audio {
    private fun DataInputStream.tag()=String(ByteArray(4).also { readFully(it) },Charsets.US_ASCII)
    private fun DataInputStream.u32()=Integer.reverseBytes(readInt()).toLong() and 0xffffffffL
    private fun DataInputStream.u16()=java.lang.Short.reverseBytes(readShort()).toInt() and 65535
    private data class Layout(val rate:Int,val channels:Int,val size:Long,val bits:Int,
                              val floating:Boolean=false,val big:Boolean=false) {
        val stride=channels*(bits/8)
        init { require(rate in 1000..384000 && channels in 1..32 && size>0 && size%stride==0L) }
        val duration get()=(size/stride*1000+rate-1)/rate
    }
    // Stop at the first audio byte, also for non-seekable document providers.
    private fun layout(src:DataInputStream,fileSize:Long):Layout? {
        val caf=when(src.tag()) {
            "RIFF" -> false
            "caff" -> true
            else -> return null
        }
        src.readInt()
        if(!caf && src.tag()!="WAVE") return null
        var offset=if(caf) 8L else 12L
        var channels=0
        var rate=0
        var bits=0
        var big=false
        var floating=false
        while(offset<fileSize || fileSize<0) {
            val tag=src.tag()
            val size=if(caf) src.readLong() else src.u32()
            offset+=if(caf) 12 else 8
            if(tag=="data" && channels>0) {
                if(caf) src.readInt()
                val bytes=(if(size<0) fileSize-offset else size)-(if(caf) 4 else 0)
                return Layout(rate,channels,bytes,bits,floating,big)
            }
            if(size<0 || size>Int.MAX_VALUE) return null
            var consumed=0
            if(!caf && tag=="fmt ") {
                if(size<16) return null
                var format=src.u16()
                channels=src.u16()
                rate=src.u32().toInt()
                src.readInt()
                val stride=src.u16()
                bits=src.u16()
                consumed=16
                if(format==0xfffe) {
                    if(size<40 || src.u16()<22) return null
                    src.u16() // valid bits are left-aligned in the container
                    src.readInt()
                    format=src.u32().toInt()
                    if(src.readInt()!=0x00001000 || src.readInt()!=0x800000aa.toInt() || src.readInt()!=0x00389b71) return null
                    consumed=40
                }
                floating=format==3
                if(format !in listOf(1,3) || bits !in listOf(8,16,24,32) ||
                    (floating && bits!=32) || stride!=channels*(bits/8)) return null
            } else if(caf && tag=="desc") {
                if(size<32) return null
                rate=src.readDouble().toInt()
                if(src.tag()!="lpcm") return null
                val flags=src.readInt()
                big=(flags and 2)==0
                src.readLong()
                channels=src.readInt()
                bits=src.readInt()
                if(bits!=16 || (flags and 1)!=0) return null
                consumed=32
            }
            val padded=if(caf) size else size+(size and 1L)
            offset+=padded
            if(fileSize<0 && offset>1048576) return null
            var skip=padded-consumed
            while(skip>0) {
                val n=src.skip(skip)
                if(n==0L) { src.readByte(); skip-- } else skip-=n
            }
        }
        return null
    }
    internal fun headerDuration(input:InputStream,length:Long = -1):Long? =
        layout(DataInputStream(input.buffered()),length)?.duration

    fun probe(context:Context,uri:Uri):Long? {
        val header=runCatching {
            context.contentResolver.openInputStream(uri)?.use { headerDuration(it) }
        }.getOrNull()
        if(header!=null) return header
        val extractor=MediaExtractor()
        return try {
            extractor.setDataSource(context,uri,null)
            val format=(0 until extractor.trackCount).map { extractor.getTrackFormat(it) }
                .firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("audio/")==true }
            if(format!=null && format.containsKey(MediaFormat.KEY_DURATION))
                (format.getLong(MediaFormat.KEY_DURATION)+999)/1000 else null
        } catch(_:Exception) { null } finally { extractor.release() }
    }
    fun decode(file:File,target:File,title:String,label:String):Project {
        val rate=RandomAccessFile(target,"rw").use { out ->
            out.setLength(44)
            out.seek(44)
            val hz=DataInputStream(file.inputStream().buffered()).use { src ->
                val l=layout(src,file.length())
                if(l==null) compressed(file,out) else {
                    require(l.size<=file.length())
                    val bytes=ByteArray(8192*l.stride)
                    var remaining=l.size
                    while(remaining>0) {
                        val count=minOf(bytes.size.toLong(),remaining).toInt()
                        src.readFully(bytes,0,count)
                        val data=ByteBuffer.wrap(bytes,0,count).order(if(l.big) ByteOrder.BIG_ENDIAN else ByteOrder.LITTLE_ENDIAN)
                        mono(data,l.channels,l.floating,out,l.bits)
                        remaining-=count
                    }
                    l.rate
                }
            }
            require(hz in 1000..384000 && out.length() in 46L..Int.MAX_VALUE.toLong())
            val len=out.length().toInt()
            val header=ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            header.put("RIFF".toByteArray()).putInt(len-8).put("WAVEfmt ".toByteArray()).putInt(16)
                .putShort(1).putShort(1).putInt(hz).putInt(hz*2).putShort(2).putShort(16)
                .put("data".toByteArray()).putInt(len-44)
            out.seek(0)
            out.write(header.array())
            hz
        }
        return Project(target.nameWithoutExtension,title,target.name,false,rate,(target.length()-44)/2,
            listOf(Speaker(0,"$label 1",0)),speakerLabel=label)
    }
    private fun mono(data:ByteBuffer,channels:Int,floating:Boolean,out:RandomAccessFile,bits:Int=if(floating) 32 else 16) {
        val group=channels*(bits/8)
        require(group>0)
        val buffer=ByteBuffer.allocate(data.remaining()/group*2).order(ByteOrder.LITTLE_ENDIAN)
        while(data.remaining()>=group) {
            var sum=0
            repeat(channels) {
                sum+=when {
                    floating -> (data.float.coerceIn(-1f,1f)*32768).toInt().coerceIn(-32768,32767)
                    bits==8 -> ((data.get().toInt() and 255)-128) shl 8
                    bits==24 -> { data.get(); data.short.toInt() }
                    bits==32 -> data.int shr 16
                    else -> data.short.toInt()
                }
            }
            buffer.putShort((sum/channels).toShort())
        }
        out.write(buffer.array())
    }
    private fun compressed(file:File,out:RandomAccessFile):Int {
        val source=MediaExtractor()
        try {
            source.setDataSource(file.path)
            val track=(0 until source.trackCount).first { source.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/")==true }
            source.selectTrack(track)
            val input=source.getTrackFormat(track)
            val decoder=MediaCodec.createDecoderByType(requireNotNull(input.getString(MediaFormat.KEY_MIME)))
            try {
                decoder.configure(input,null,null,0)
                decoder.start()
                val info=MediaCodec.BufferInfo()
                var format=input
                var eof=false
                var idle=0
                while(true) {
                    check(++idle<1500)
                    if(!eof) {
                        val slot=decoder.dequeueInputBuffer(10000)
                        if(slot>=0) {
                            val n=source.readSampleData(requireNotNull(decoder.getInputBuffer(slot)),0)
                            eof=n<0
                            decoder.queueInputBuffer(slot,0,maxOf(0,n),if(eof) 0L else source.sampleTime,if(eof) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                            if(!eof) source.advance()
                            idle=0
                        }
                    }
                    val index=decoder.dequeueOutputBuffer(info,10000)
                    if(index==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) format=decoder.outputFormat
                    if(index>=0) {
                        idle=0
                        if(info.size>0) {
                            val data=requireNotNull(decoder.getOutputBuffer(index)).order(ByteOrder.LITTLE_ENDIAN)
                            data.position(info.offset)
                            data.limit(info.offset+info.size)
                            val floating=format.containsKey(MediaFormat.KEY_PCM_ENCODING) && format.getInteger(MediaFormat.KEY_PCM_ENCODING)==AudioFormat.ENCODING_PCM_FLOAT
                            mono(data,format.getInteger(MediaFormat.KEY_CHANNEL_COUNT),floating,out)
                        }
                        decoder.releaseOutputBuffer(index,false)
                        if((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM)!=0) break
                    }
                }
                return format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } finally { decoder.release() }
        } finally { source.release() }
    }
    fun chunk(file:File,p:Project,windows:Int=1000):Project {
        val count=minOf(p.frames-p.cursor,(p.rate/50*windows).toLong()).toInt()
        val bytes=ByteArray(count*2)
        RandomAccessFile(file,"r").use { f -> f.seek(44+p.cursor*2); f.readFully(bytes) }
        val pcm=ShortArray(count)
        ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(pcm)
        return p.consume(pcm)
    }
}
