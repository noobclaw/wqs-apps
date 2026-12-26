package com.qunsheng.turnindex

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
    private fun RandomAccessFile.tag()=String(ByteArray(4).also { readFully(it) },Charsets.US_ASCII)
    private fun RandomAccessFile.u32()=Integer.reverseBytes(readInt()).toLong() and 0xffffffffL
    private fun RandomAccessFile.u16()=java.lang.Short.reverseBytes(readShort()).toInt() and 65535
    private data class Layout(val rate:Int,val channels:Int,val offset:Long,val size:Long,val big:Boolean=false)
    private fun layout(src:RandomAccessFile):Layout? {
        var rate=0
        var channels=0
        var big=false
        when(src.tag()) {
            "RIFF" -> {
                src.skipBytes(4)
                require(src.tag()=="WAVE")
                while(src.filePointer+8<=src.length()) {
                    val tag=src.tag()
                    val size=src.u32()
                    val next=src.filePointer+size+(size and 1L)
                    if(tag=="fmt ") {
                        if(src.u16()!=1) return null
                        channels=src.u16()
                        rate=src.u32().toInt()
                        src.skipBytes(6)
                        if(src.u16()!=16) return null
                    }
                    if(tag=="data" && channels>0) return Layout(rate,channels,src.filePointer,size)
                    src.seek(next)
                }
            }
            "caff" -> {
                src.skipBytes(4)
                while(src.filePointer+12<=src.length()) {
                    val tag=src.tag()
                    val size=src.readLong()
                    val next=src.filePointer+size
                    if(tag=="desc") {
                        rate=src.readDouble().toInt()
                        require(src.tag()=="lpcm")
                        big=(src.readInt() and 2)==0
                        src.skipBytes(8)
                        channels=src.readInt()
                        require(src.readInt()==16)
                    }
                    if(tag=="data" && channels>0) {
                        src.skipBytes(4)
                        return Layout(rate,channels,src.filePointer,if(size<0) src.length()-src.filePointer else size-4,big)
                    }
                    require(size>=0 && next>=src.filePointer)
                    src.seek(next)
                }
            }
        }
        return null
    }
    fun decode(file:File,target:File,title:String,label:String):Project {
        val rate=RandomAccessFile(target,"rw").use { out ->
            out.setLength(44)
            out.seek(44)
            val hz=RandomAccessFile(file,"r").use { src ->
                val l=layout(src)
                if(l==null) compressed(file,out) else {
                    require(l.channels in 1..32 && l.size>0 && l.size<=src.length()-l.offset)
                    val bytes=ByteArray(8192*l.channels*2)
                    src.seek(l.offset)
                    var remaining=l.size
                    while(remaining>0) {
                        val count=minOf(bytes.size.toLong(),remaining).toInt()
                        src.readFully(bytes,0,count)
                        val data=ByteBuffer.wrap(bytes,0,count).order(if(l.big) ByteOrder.BIG_ENDIAN else ByteOrder.LITTLE_ENDIAN)
                        mono(data,l.channels,false,out)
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
            List(3) { Speaker(it,label+" "+(it+1),it) })
    }
    private fun mono(data:ByteBuffer,channels:Int,floating:Boolean,out:RandomAccessFile) {
        val group=channels*(if(floating) 4 else 2)
        require(group>0)
        val buffer=ByteBuffer.allocate(data.remaining()/group*2).order(ByteOrder.LITTLE_ENDIAN)
        while(data.remaining()>=group) {
            var sum=0
            repeat(channels) { sum+=if(floating) (data.float.coerceIn(-1f,1f)*32767).toInt() else data.short.toInt() }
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
