package com.ahmad.tasmee3

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Debug builds only: plays the recogniser's part, since the emulator has no one reading to it.
 * adb shell am broadcast -a com.ahmad.tasmee3.SAY -n com.ahmad.tasmee3/.SayReceiver --es w "…" --ez final true
 */
class SayReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val words = intent.getStringExtra("w").orEmpty().split(' ').filter { it.isNotEmpty() }
        if (intent.getBooleanExtra("start", false)) SpeechEngine.current?.onTaskStart?.invoke()
        SpeechEngine.current?.onWords?.invoke(words, intent.getBooleanExtra("final", false))
    }
}
