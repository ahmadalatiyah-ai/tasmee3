package com.ahmad.tasmee3

import android.content.res.AssetManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier

/** Colours and fonts from the design: a dark green-black ground, or warm paper in light. Same as iOS. */
object Theme {
    /** Which look is on; every colour below follows it. */
    var light by mutableStateOf(false)
    /** The phone corrects its colours for who can't tell them apart: a marked word is underlined too. */
    var noColor by mutableStateOf(false)

    /** The panel's colours by name (dark to light), in place of the app's own; set when the config is read. */
    var colors by mutableStateOf<Map<String, Pair<Long?, Long?>>>(emptyMap())

    private fun pick(dark: Long, light: Long) = Color(if (this.light) light else dark)
    private fun pick(name: String, dark: Long, light: Long) = colors[name].let { pick(it?.first ?: dark, it?.second ?: light) }

    val bg get() = pick("bg", 0xFF0E1416, 0xFFF6F1E6)
    val card get() = pick("card", 0xFF151D20, 0xFFFFFCF5)
    val raised get() = pick(0xFF182124, 0xFFEBE4D4)
    val sheet get() = pick(0xFF131B1E, 0xFFFBF7EE)
    val line get() = pick(0xFF2A3638, 0xFFDAD0BC)
    val hairline get() = pick(0xFF1C2629, 0xFFE6DECD)
    val ink get() = pick("ink", 0xFFEDE9E0, 0xFF1F2A28)
    val sub get() = pick(0xFF8F9A98, 0xFF5E6863)
    val soft get() = pick(0xFFB9C2C0, 0xFF43504C)
    val faint get() = pick(0xFF616E6C, 0xFF858176)
    val teal get() = pick("teal", 0xFF5FC2A6, 0xFF1A745E)
    val tealSoft get() = pick(0xFF9FD4C3, 0xFF1B6B57)
    val tealBg get() = pick("tealBg", 0xFF14302A, 0xFFD8ECE4)
    val orange get() = pick(0xFFF2A65A, 0xFFA3540A)
    val orangeBg get() = pick(0xFF3A2A17, 0xFFFBE8D0)
    val red get() = pick(0xFFFF8A80, 0xFFB6372C)
    val redBg get() = pick(0xFF3A1D1C, 0xFFFAE0DC)
    val redLine get() = pick(0xFF5A2422, 0xFFE5B3AC)
    val gold get() = pick("gold", 0xFFE9C46A, 0xFF8E6610)
    val optional get() = pick(0xFF6F7B79, 0xFF7C7E78)
    val box get() = pick(0xFF1F2A2D, 0xFFE0D8C7)
    val weakBg get() = pick(0xFF4A3F1C, 0xFFF2E0A4)
    val weakInk get() = pick(0xFFF4D98B, 0xFF7D5E0A)
    val noteBg get() = pick(0xFF231E14, 0xFFFAF0D7)
    val noteInk get() = pick(0xFFB8A47A, 0xFF75602B)
    val band get() = pick(0xFF1B2528, 0xFFEAE3D2)
    val bandWord get() = pick(0xFF2A5F52, 0xFFA9DCCB)
    val tealCard get() = pick("tealCard", 0xFF16352F, 0xFF1F5A4B)
    val tealButton get() = pick(0xFF1D463E, 0xFF1F5A4B)
    val onTeal = Color(0xFFF3F0E8)
    val onTealSoft = Color(0xFFB8D9CF)
    val splash = Color(0xFF12302A)
    /** The widest the content gets on a wide screen. */
    val readableWidth = 660.dp

    /** The du'a text's font, chosen in the settings ([textFont]): Amiri (the default) or Scheherazade
     *  New, both SIL Open Font License; the files are shared with the iOS app. */
    val amiri: FontFamily get() = if (textFont == "scheherazade") scheherazade else amiriFont
    var textFont by androidx.compose.runtime.mutableStateOf("amiri")
    private lateinit var amiriFont: FontFamily
    /** Amiri whatever the text's font is: its ﷽ is the basmala drawn at the head of a surah. */
    val basmala: FontFamily get() = amiriFont
    private lateinit var scheherazade: FontFamily
    /** The Qur'an: the King Fahd Complex's Hafs font (the Madinah mushaf), or Amiri Quran
     *  (same licence as Amiri) if chosen in the settings. */
    lateinit var madina: FontFamily
        private set
    lateinit var khatt: FontFamily
        private set
    lateinit var amiriQuran: FontFamily
        private set
    /** The font chosen in the settings: "amiri", "hafs" (the Complex's Madinah font), or else
     *  DigitalKhatt New Madina, made to match the printed mushaf (SIL Open Font License). */
    fun quran(font: String) = when (font) { "amiri" -> amiriQuran; "hafs" -> madina; else -> khatt }

    fun loadFonts(assets: AssetManager) {
        if (::amiriFont.isInitialized) return
        madina = FontFamily(Font("fonts/KFGQPC-Hafs-V30.ttf", assets, FontWeight.Normal))
        khatt = FontFamily(Font("fonts/DigitalKhattNewMadina-VF.ttf", assets, FontWeight.Normal))
        amiriQuran = FontFamily(Font("fonts/AmiriQuran-Regular.ttf", assets, FontWeight.Normal))
        amiriFont = FontFamily(
            Font("fonts/Amiri-Regular.ttf", assets, FontWeight.Normal),
            Font("fonts/Amiri-Bold.ttf", assets, FontWeight.Bold),
        )
        scheherazade = FontFamily(
            Font("fonts/ScheherazadeNew-Regular.ttf", assets, FontWeight.Normal),
            Font("fonts/ScheherazadeNew-Bold.ttf", assets, FontWeight.Bold),
        )
    }
}

/** On a wide screen (an open folding phone, a tablet) the content keeps a comfortable reading
 *  width in the middle, while the screen's ground still fills it all. As readable() on the iPhone. */
fun Modifier.readable(): Modifier =
    fillMaxWidth().wrapContentWidth(Alignment.CenterHorizontally).widthIn(max = Theme.readableWidth).fillMaxWidth()

