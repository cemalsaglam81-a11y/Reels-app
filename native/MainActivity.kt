package com.cemox.cemoxsound

import android.content.ContentValues
import android.media.*
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var player: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cemoxsound/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cacheDir" -> result.success(cacheDir.absolutePath)
                    "stop" -> { stop(); result.success(null) }
                    "play" -> try {
                        play(call.argument<String>("path")!!); result.success(null)
                    } catch (e: Exception) { result.error("play", e.message, null) }
                    "decode" -> background(result) {
                        decode(call.argument("input")!!, call.argument("output")!!)
                    }
                    "export" -> background(result) {
                        export(call.argument("input")!!, call.argument("pcm")!!,
                            call.argument("name")!!, call.argument<Boolean>("video")!!)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any) {
        val main = Handler(Looper.getMainLooper())
        thread {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Throwable) {
                main.post { result.error("media", e.message ?: e.toString(), null) }
            }
        }
    }

    private fun stop() { player?.release(); player = null }

    /** Önce/sonra geçişinde kaldığı yerden devam eder. */
    private fun play(path: String) {
        val at = player?.let { if (it.isPlaying) it.currentPosition else 0 } ?: 0
        stop()
        player = MediaPlayer().apply {
            setDataSource(path)
            prepare()
            seekTo(at)
            start()
        }
    }

    private fun track(ex: MediaExtractor, prefix: String): Int? =
        (0 until ex.trackCount).firstOrNull {
            ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!.startsWith(prefix)
        }

    /** Sesi çözer, mono float32 olarak yazar ve örnekleme hızını döndürür. */
    private fun decode(input: String, output: String): Int {
        val ex = MediaExtractor()
        ex.setDataSource(input)
        val t = track(ex, "audio/") ?: throw IOException("Bu dosyada ses yok")
        ex.selectTrack(t)
        val format = ex.getTrackFormat(t)
        val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(format, null, null, 0)
        codec.start()
        var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        var isFloat = false
        val temp = File("$output.all")
        val energy = DoubleArray(2)
        var frames = 0L
        DataOutputStream(BufferedOutputStream(FileOutputStream(temp))).use { out ->
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            while (true) {
                if (!inputDone) {
                    val i = codec.dequeueInputBuffer(10000)
                    if (i >= 0) {
                        val n = ex.readSampleData(codec.getInputBuffer(i)!!, 0)
                        if (n < 0) {
                            codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(i, 0, n, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 10000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = codec.outputFormat
                    rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    isFloat = f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                } else if (o >= 0) {
                    val b = codec.getOutputBuffer(o)!!
                    b.position(info.offset)
                    b.limit(info.offset + info.size)
                    b.order(ByteOrder.nativeOrder())
                    val count = info.size / (if (isFloat) 4 else 2) / channels
                    repeat(count) {
                        var l = 0f
                        var r = 0f
                        for (c in 0 until channels) {
                            val v = if (isFloat) b.float else b.short / 32768f
                            if (c == 0) l = v
                            if (c == 1) r = v
                        }
                        if (channels == 1) r = l
                        energy[0] += (l * l).toDouble()
                        energy[1] += (r * r).toDouble()
                        out.writeFloat(l)
                        out.writeFloat(r)
                        frames++
                    }
                    codec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
        }
        codec.stop(); codec.release(); ex.release()

        // Bir kanal bozuk/sessizse sağlam olan kanal kullanılır.
        val useLeft = energy[1] < energy[0] * 0.05
        val useRight = energy[0] < energy[1] * 0.05
        DataInputStream(BufferedInputStream(FileInputStream(temp))).use { inp ->
            BufferedOutputStream(FileOutputStream(output)).use { out ->
                val buf = ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN)
                for (i in 0 until frames) {
                    val l = inp.readFloat()
                    val r = inp.readFloat()
                    buf.putFloat(0, if (useLeft) l else if (useRight) r else (l + r) / 2)
                    out.write(buf.array())
                }
            }
        }
        temp.delete()
        return rate
    }

    /** 48 kHz mono float PCM'i AAC (M4A) dosyasına çevirir. */
    private fun encode(pcm: String, out: File) {
        val rate = 48000
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, 1)
        format.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        format.setInteger(MediaFormat.KEY_BIT_RATE, 192000)
        format.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
        val muxer = MediaMuxer(out.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var trackIndex = -1
        var samples = 0L
        var inputDone = false
        val info = MediaCodec.BufferInfo()
        val bytes = ByteArray(8192)
        DataInputStream(BufferedInputStream(FileInputStream(pcm))).use { inp ->
            while (true) {
                if (!inputDone) {
                    val i = codec.dequeueInputBuffer(10000)
                    if (i >= 0) {
                        var n = 0
                        while (n < bytes.size) {
                            val got = inp.read(bytes, n, bytes.size - n)
                            if (got < 0) break
                            n += got
                        }
                        val floats = ByteBuffer.wrap(bytes, 0, n).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
                        val b = codec.getInputBuffer(i)!!
                        b.clear()
                        b.order(ByteOrder.nativeOrder())
                        val count = floats.remaining()
                        repeat(count) { b.putShort((floats.get().coerceIn(-1f, 1f) * 32767).toInt().toShort()) }
                        val time = samples * 1_000_000L / rate
                        samples += count
                        inputDone = count == 0
                        codec.queueInputBuffer(i, 0, count * 2, time,
                            if (inputDone) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 10000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    trackIndex = muxer.addTrack(codec.outputFormat)
                    muxer.start()
                } else if (o >= 0) {
                    if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0 && info.size > 0) {
                        muxer.writeSampleData(trackIndex, codec.getOutputBuffer(o)!!, info)
                    }
                    codec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
        }
        codec.stop(); codec.release(); muxer.stop(); muxer.release()
    }

    /** Görüntü yeniden sıkıştırılmaz; yalnızca ses izi değiştirilir. */
    private fun mux(video: String, audio: File, out: File) {
        val v = MediaExtractor().apply { setDataSource(video) }
        val a = MediaExtractor().apply { setDataSource(audio.absolutePath) }
        val vt = track(v, "video/") ?: throw IOException("Videoda görüntü yok")
        val at = track(a, "audio/") ?: throw IOException("Ses kodlanamadı")
        v.selectTrack(vt)
        a.selectTrack(at)
        val muxer = MediaMuxer(out.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        val meta = MediaMetadataRetriever()
        meta.setDataSource(video)
        meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
            ?.toIntOrNull()?.let { muxer.setOrientationHint(it) }
        meta.release()
        val vf = v.getTrackFormat(vt)
        val vo = muxer.addTrack(vf)
        val ao = muxer.addTrack(a.getTrackFormat(at))
        muxer.start()
        val size = if (vf.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE))
            vf.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) else 0
        val buffer = ByteBuffer.allocate(maxOf(size, 8 * 1024 * 1024))
        val info = MediaCodec.BufferInfo()
        for ((ex, trackOut) in listOf(v to vo, a to ao)) {
            while (true) {
                val n = ex.readSampleData(buffer, 0)
                if (n < 0) break
                val key = ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0
                info.set(0, n, maxOf(0L, ex.sampleTime),
                    if (key) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                muxer.writeSampleData(trackOut, buffer, info)
                ex.advance()
            }
        }
        muxer.stop(); muxer.release(); v.release(); a.release()
    }

    private fun publish(file: File, collection: Uri, folder: String, name: String, mime: String) {
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "$folder/CemoXsound")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(collection, values) ?: throw IOException("Kaydedilemedi")
        contentResolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
        values.clear()
        values.put(MediaStore.MediaColumns.IS_PENDING, 0)
        contentResolver.update(uri, values, null, null)
    }

    private fun export(input: String, pcm: String, name: String, video: Boolean): Map<String, String> {
        stop()
        cacheDir.listFiles()?.filter { it.name.startsWith("CemoXsound_") }?.forEach { it.delete() }
        val audio = File(cacheDir, "$name.m4a")
        encode(pcm, audio)
        publish(audio, MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, "Music", "$name.m4a", "audio/mp4")
        var saved = "Ses kaydedildi: Music/CemoXsound"
        if (video) {
            val movie = File(cacheDir, "$name.mp4")
            try {
                mux(input, audio, movie)
                publish(movie, MediaStore.Video.Media.EXTERNAL_CONTENT_URI, "Movies", "$name.mp4", "video/mp4")
                saved = "Video kaydedildi: Movies/CemoXsound (Galeri)\n$saved"
            } catch (e: Exception) {
                saved = "Bu video biçimi birleştirilemedi (${e.message}).\n$saved"
            } finally {
                movie.delete()
            }
        }
        return mapOf("preview" to audio.absolutePath, "saved" to saved)
    }

    override fun onDestroy() { stop(); super.onDestroy() }
}
