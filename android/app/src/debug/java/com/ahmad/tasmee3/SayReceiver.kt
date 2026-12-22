package com.ahmad.tasmee3

import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent

/**
 * Debug builds only: plays the recogniser's part, since the emulator has no one reading to it.
 * `--es clip "…"` puts Arabic on the clipboard instead, which adb can't type.
 * adb shell am broadcast -a com.ahmad.tasmee3.SAY -n com.ahmad.tasmee3/.SayReceiver --es w "…" --ez final true
 */
class SayReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        intent.getStringExtra("clip")?.let {
            context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("text", it))
            return
        }
        // `--es cloud http://10.0.2.2:8180/v1/projects/demo-tasmee3`: the Firestore emulator.
        intent.getStringExtra("cloud")?.let {
            Cloud.base = it
            Cloud.authBase = "http://10.0.2.2:9099/"
            return
        }
        // `--es contribute http://10.0.2.2:8787`: `node worker/local.mjs`; read when the app next starts.
        intent.getStringExtra("contribute")?.let {
            context.getSharedPreferences("debug", Context.MODE_PRIVATE).edit().putString("contributeBase", it).apply()
            return
        }
        // `--es mic FILE`: raw 16 kHz mono PCM in the app's files folder, read as if spoken.
        intent.getStringExtra("mic")?.let { Mic.testFile = context.filesDir.resolve(it).path; return }
        // `--ez listen true`: as the microphone button.
        if (intent.getBooleanExtra("listen", false)) { SpeechEngine.current?.toggle(); return }
        val words = intent.getStringExtra("w").orEmpty().split(' ').filter { it.isNotEmpty() }
        if (intent.getBooleanExtra("start", false)) SpeechEngine.current?.onTaskStart?.invoke()
        SpeechEngine.current?.onWords?.invoke(words, intent.getBooleanExtra("final", false))
    }
}
