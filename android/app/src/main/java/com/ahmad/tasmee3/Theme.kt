package com.ahmad.tasmee3

import android.content.res.AssetManager
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight

/** Colours and fonts from the design (dark ground, warm text, teal accent). */
object Theme {
    val bg = Color(0xFF0E1416)
    val card = Color(0xFF151D20)
    val raised = Color(0xFF182124)
    val line = Color(0xFF2A3638)
    val hairline = Color(0xFF1C2629)
    val ink = Color(0xFFEDE9E0)
    val sub = Color(0xFF8F9A98)
    val faint = Color(0xFF5C6866)
    val soft = Color(0xFFB9C2C0)
    val teal = Color(0xFF5FC2A6)
    val tealSoft = Color(0xFF9FD4C3)
    val tealBg = Color(0xFF14302A)
    val tealCard = Color(0xFF16352F)
    val orange = Color(0xFFF2A65A)
    val red = Color(0xFFFF8A80)
    val optional = Color(0xFF6F7B79)
    val box = Color(0xFF1F2A2D)
    val weakBg = Color(0xFF4A3F1C)
    val weakInk = Color(0xFFF4D98B)

    /** Amiri for the du'a text (SIL Open Font License); the file is shared with the iOS app. */
    lateinit var amiri: FontFamily
        private set

    fun loadFonts(assets: AssetManager) {
        if (::amiri.isInitialized) return
        amiri = FontFamily(
            Font("fonts/Amiri-Regular.ttf", assets, FontWeight.Normal),
            Font("fonts/Amiri-Bold.ttf", assets, FontWeight.Bold),
        )
    }
}
