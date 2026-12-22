package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.ArabicModel
import org.json.JSONObject
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * The sounds model against what the iPhone heard: EARS=/folder of r1.wav (16 kHz mono) and r1.json (a test
 * recording's, with its `stream`). Skipped without them: the recordings are the reader's own, and never in the repository.
 */
class ArabicModelTest {
    @Test fun hearsWhatTheIPhoneHeard() {
        val dir = File(System.getenv("EARS") ?: ""); val onnx = File("../../ios/ArabicModel/zipformer_p_arabic_v2.int8.onnx")
        assumeTrue(dir.isDirectory && onnx.exists())
        val m = ArabicModel(File("../../ios/ArabicModel/model.json").readText()) { env, o -> env.createSession(onnx.path, o) }
        for (f in dir.listFiles()!!.filter { it.extension == "wav" }.sorted()) {
            val b = f.readBytes(); var at = 12
            while (String(b, at, 4) != "data") at += 8 + ByteBuffer.wrap(b, at + 4, 4).order(ByteOrder.LITTLE_ENDIAN).int
            val s = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN)
            val pcm = FloatArray((b.size - at - 8) / 2) { s.getShort(at + 8 + 2 * it) / 32768f }
            m.reset()
            val t0 = System.nanoTime()
            val got = StringBuilder()
            for (i in pcm.indices step 3200) got.append(m.push(pcm.copyOfRange(i, minOf(i + 3200, pcm.size))))
            val ms = (System.nanoTime() - t0) / 1e6
            val want = JSONObject(File(dir, f.nameWithoutExtension + ".json").readText()).getJSONArray("stream").let { a -> (0 until a.length()).joinToString("") { a.getJSONArray(it).getString(1) } }
            println("${f.name} %.1fs %.0f ms  ${if (got.toString() == want) "SAME" else "DIFF"}\n  A $got\n  I $want".format(pcm.size / 16000.0, ms))
        }
        m.close()
    }
}
