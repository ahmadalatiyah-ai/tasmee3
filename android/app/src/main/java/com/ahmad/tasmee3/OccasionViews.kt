package com.ahmad.tasmee3

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseIn
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.Amal
import com.ahmad.tasmee3.core.Occasion
import kotlin.random.Random

private val Gold = Color(0xFFE9C46A)

/** The day's occasion at the top of the list: teal and gold for joy, near black for sorrow. */
@Composable
fun OccasionCard(o: Occasion) {
    val joy = o.kind != "sorrow"
    val shape = RoundedCornerShape(22.dp)
    Row(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 12.dp).fillMaxWidth().clip(shape)
        .background(if (joy) Theme.tealCard else Color(0xFF0B0B0C)).then(if (joy) Modifier.ornament() else Modifier)
        .border(1.dp, if (joy) Gold.copy(alpha = 0.55f) else Color(0xFF3A3A3C), shape)
        .padding(18.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
        if (joy) Icon(Icons.Filled.Star, null, tint = Gold, modifier = Modifier.padding(top = 4.dp).size(20.dp))
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            Text(o.title, color = if (joy) Color(0xFFF4D98B) else Color(0xFFEDE9E0), fontFamily = Theme.amiri, fontSize = 21.sp, lineHeight = 32.sp, fontWeight = FontWeight.Bold)
            if (o.body.isNotEmpty()) Text(o.body, color = if (joy) Theme.onTealSoft else Color(0xFFA9A9A4), fontSize = 14.5.sp, lineHeight = 21.sp)
        }
    }
}

/** Gold lights over the first screen, once on a day of joy; not when the phone's animations are off. */
@Composable
fun Celebration(model: AppModel) {
    if (model.screen != Screen.HOME) return
    val context = LocalContext.current
    val key = Amal.hijri(model.today, model.hijriOffset).key
    val joy = model.occasionToday?.kind == "joy"
    val t = remember { Animatable(0f) }
    var on by remember { mutableStateOf(false) }
    LaunchedEffect(key, joy, model.settings.tourHomeDone) {
        val still = android.provider.Settings.Global.getFloat(context.contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
        if (!joy || still || !model.settings.tourHomeDone || model.settings.celebrated == key) return@LaunchedEffect
        model.settings.celebrated = key
        on = true
        t.snapTo(0f)
        t.animateTo(4.6f, tween(4600, easing = LinearEasing))
        on = false
    }
    if (!on) return
    // Each light: where across, how big, when it starts, how long it falls.
    val lights = remember { List(34) { floatArrayOf(Random.nextFloat(), 5 + Random.nextFloat() * 6, Random.nextFloat() * 1.2f, 2.2f + Random.nextFloat() * 1.2f) } }
    Canvas(Modifier.fillMaxSize()) {
        for ((x, s, delay, time) in lights) {
            val p = EaseIn.transform(((t.value - delay) / time).coerceIn(0f, 1f))
            if (p < 1f) drawPath(star(Offset(x * size.width, -20.dp.toPx() + p * (size.height * 0.85f + 20.dp.toPx())), s.dp.toPx() / 2), Gold.copy(alpha = 0.95f * (1 - p)))
        }
    }
}
