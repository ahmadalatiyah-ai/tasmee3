package com.ahmad.tasmee3

import androidx.compose.ui.unit.times
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.draw.shadow
import androidx.compose.foundation.layout.absoluteOffset
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.IconButton
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.style.TextAlign
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.sin
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.ui.draw.drawWithContent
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
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.asImageBitmap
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
    // A day of joy keeps glittering for as long as its card is up; not where the phone's animations are off.
    val context = LocalContext.current
    val still = remember { android.provider.Settings.Global.getFloat(context.contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
    val clock = if (joy && !still) rememberInfiniteTransition(label = "glitter").animateFloat(0f, 3600f, infiniteRepeatable(tween(3_600_000, easing = LinearEasing)), label = "t") else null
    Row(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 12.dp).fillMaxWidth().clip(shape)
        .background(if (joy) Theme.tealCard else Color(0xFF0B0B0C)).then(if (joy) Modifier.ornament() else Modifier)
        .border(1.dp, if (joy) Gold.copy(alpha = 0.55f) else Color(0xFF3A3A3C), shape)
        .drawWithContent {
            drawContent()
            val t = clock?.value ?: return@drawWithContent
            for (g in glitter) {
                // Each star on its own beat: out, in, out.
                val a = 0.5f + 0.5f * sin(t * 6.2832f / g[3] + g[4])
                val c = Offset(g[0] * size.width, g[1] * size.height); val r = g[2].dp.toPx() * (0.6f + 0.4f * a)
                val star = Path().apply {
                    moveTo(c.x, c.y - r); quadraticBezierTo(c.x, c.y, c.x + r, c.y); quadraticBezierTo(c.x, c.y, c.x, c.y + r)
                    quadraticBezierTo(c.x, c.y, c.x - r, c.y); quadraticBezierTo(c.x, c.y, c.x, c.y - r); close()
                }
                drawPath(star, (if (g[5] > 0.5f) Gold else Color(0xFFF4D98B)).copy(alpha = a * a * 0.9f))
            }
        }
        .padding(18.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
        if (joy) Icon(Icons.Filled.Star, null, tint = Gold, modifier = Modifier.padding(top = 4.dp).size(20.dp)
            .graphicsLayer { val k = clock?.let { 1f + 0.075f * (1f + sin(it.value * 6.2832f / 2.4f)) } ?: 1f; scaleX = k; scaleY = k })
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            Plain(o.title, color = if (joy) Color(0xFFF4D98B) else Color(0xFFEDE9E0), fontFamily = Theme.amiri, fontSize = 21.sp, lineHeight = 32.sp, fontWeight = FontWeight.Bold)
            if (o.body.isNotEmpty()) Plain(o.body, color = if (joy) Theme.onTealSoft else Color(0xFFA9A9A4), fontSize = 14.5.sp, lineHeight = 21.sp)
        }
    }
}

/**
 * The occasion's pop-up: once for each occasion, when the app is opened while it is on. A card in the
 * middle over the dimmed app, closed by its ✕ or by touching outside it; the card in the list stays.
 * The motion is a stand-in until the artwork of each occasion comes. As iOS OccasionPop.
 */
@Composable
fun OccasionPop(model: AppModel) {
    if (model.screen != Screen.HOME) return
    val context = LocalContext.current
    val o = model.occasionToday
    val key = o?.let { "${it.m}-${it.d}-${Amal.hijri(model.occasionDay, model.hijriOffset).y}" }
    var shown by remember { mutableStateOf<Occasion?>(null) }
    // Not over the tour of the first opening.
    LaunchedEffect(key, model.settings.tourHomeDone) {
        if (o == null || key == null || !model.settings.tourHomeDone || model.settings.celebrated == key) return@LaunchedEffect
        model.settings.celebrated = key
        shown = o
    }
    val occ = shown ?: return
    val still = remember { android.provider.Settings.Global.getFloat(context.contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
    val joy = occ.kind != "sorrow"
    // The day's own film, if one was made for it.
    val film = remember(occ) { "occasion-${occ.m}-${occ.d}.mp4".takeIf { f -> occ.kind == "joy" && occ.art == null && context.assets.list("")?.contains(f) == true } }
    if (film != null) { FilmPop(film, listOf(occ.title, occ.body).filter { it.isNotEmpty() }.joinToString(". "), still) { shown = null }; return }
    // The panel's picture for it, if it loads; else what the app draws.
    val art by androidx.compose.runtime.produceState<androidx.compose.ui.graphics.ImageBitmap?>(null, occ.art) {
        value = occ.art?.let { url -> kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            runCatching { java.net.URL(url).openConnection().apply { connectTimeout = 8000; readTimeout = 8000 }.getInputStream().use { android.graphics.BitmapFactory.decodeStream(it) }?.asImageBitmap() }.getOrNull()
        } }
    }
    BackHandler { shown = null }
    val inn = remember { Animatable(if (still) 1f else 0f) }
    val title = remember { Animatable(if (still) 1f else 0f) }
    val body = remember { Animatable(if (still) 1f else 0f) }
    // Seconds since it opened: drives the banner's wave and the falling lights.
    val clock = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        if (still) return@LaunchedEffect
        launch { inn.animateTo(1f, tween(350)) }
        launch { delay(500); title.animateTo(1f, tween(600)) }
        launch { delay(1000); body.animateTo(1f, tween(600)) }
        clock.animateTo(600f, tween(600_000, easing = LinearEasing))
    }
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.6f * inn.value))
        .clickable(remember { MutableInteractionSource() }, null, onClickLabel = "إغلاق") { shown = null }, Alignment.Center) {
        Column(Modifier.padding(horizontal = 28.dp).graphicsLayer { alpha = inn.value; scaleX = 0.92f + 0.08f * inn.value; scaleY = scaleX },
            horizontalAlignment = Alignment.CenterHorizontally) {
            val shape = RoundedCornerShape(28.dp)
            Column(Modifier.widthIn(max = 340.dp).fillMaxWidth().aspectRatio(0.72f).clip(shape)
                .background(if (joy) Theme.tealCard else Color.Transparent)
                .then(if (art != null) Modifier.drawBehind {
                    val a = art!!; val k = maxOf(size.width / a.width, size.height / a.height)
                    val w = (size.width / k).toInt().coerceAtMost(a.width); val h = (size.height / k).toInt().coerceAtMost(a.height)
                    drawRect(Color.Black)
                    drawImage(a, androidx.compose.ui.unit.IntOffset((a.width - w) / 2, (a.height - h) / 2), androidx.compose.ui.unit.IntSize(w, h),
                        dstSize = androidx.compose.ui.unit.IntSize(size.width.toInt(), size.height.toInt()))
                    drawRect(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.75f)), startY = size.height / 2))
                } else if (joy) Modifier.ornament() else Modifier.background(Brush.verticalGradient(listOf(Color(0xFF1C1C1E), Color.Black))))
                .border(1.dp, if (joy) Gold.copy(alpha = 0.55f) else Color(0xFF3A3A3C), shape)
                // The card itself does not close it.
                .clickable(remember { MutableInteractionSource() }, null) {}
                .semantics(mergeDescendants = true) {},
                horizontalAlignment = Alignment.CenterHorizontally) {
                Canvas(Modifier.weight(1f).fillMaxWidth()) {
                    val t = clock.value
                    if (art != null) return@Canvas
                    if (joy) {
                        for ((x, s, delay, time) in popLights) {
                            val p = (((t - delay) % (time + 1f)) / time).coerceIn(0f, 1f)
                            if (t > delay && p < 1f) drawPath(star(Offset(x * size.width, p * size.height), s.dp.toPx() / 2), Gold.copy(alpha = 0.9f * (1 - p)))
                        }
                    } else {
                        // The pole on the right (the layout is right-to-left), the cloth to its left, waving more the farther from it.
                        val poleX = size.width * 0.8f; val top = size.height * 0.16f; val clothW = size.width * 0.58f; val clothH = size.height * 0.5f
                        fun wave(f: Float) = sin(f * 7f - t * 2.6f) * clothH * 0.07f * f
                        val cloth = Path().apply {
                            moveTo(poleX, top)
                            for (i in 1..24) { val f = i / 24f; lineTo(poleX - clothW * f, top + wave(f)) }
                            for (i in 24 downTo 0) { val f = i / 24f; lineTo(poleX - clothW * f, top + clothH + wave(f)) }
                            close()
                        }
                        drawPath(cloth, Brush.horizontalGradient(listOf(Color(0xFF2A2A2D), Color(0xFF050505)), poleX - clothW, poleX))
                        drawPath(cloth, Color(0xFF4A4A4E), style = Stroke(1.dp.toPx()))
                        drawLine(Color(0xFF8E8E93), Offset(poleX, top - 10.dp.toPx()), Offset(poleX, size.height), 4.dp.toPx(), StrokeCap.Round)
                    }
                }
                Plain(occ.title, Modifier.padding(horizontal = 20.dp).graphicsLayer { alpha = title.value; translationY = (1 - title.value) * 14.dp.toPx() },
                    color = if (joy) Color(0xFFF4D98B) else Color(0xFFEDE9E0), fontFamily = Theme.amiri, fontSize = 25.sp, lineHeight = 38.sp,
                    fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                if (occ.body.isNotEmpty()) Plain(occ.body, Modifier.padding(start = 20.dp, end = 20.dp, top = 8.dp).graphicsLayer { alpha = body.value; translationY = (1 - body.value) * 14.dp.toPx() },
                    color = if (joy) Theme.onTealSoft else Color(0xFFA9A9A4), fontSize = 16.sp, lineHeight = 24.sp, textAlign = TextAlign.Center)
                Spacer(Modifier.height(28.dp))
            }
            Spacer(Modifier.height(18.dp))
            IconButton({ shown = null }, Modifier.size(48.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f)).border(1.dp, Color.White.copy(alpha = 0.5f), CircleShape)) {
                Icon(Icons.Filled.Close, "إغلاق", tint = Color.White)
            }
        }
    }
}

/** The pointed arch of the films (876 × 1572): the same curve as their door. */
private val Arch = androidx.compose.foundation.shape.GenericShape { size, _ ->
    val x = size.width / 674f; val y = size.height / 1210f
    moveTo(337 * x, 0f)
    cubicTo(238 * x, 58 * y, 0f, 150 * y, 0f, 394 * y)
    lineTo(0f, 1168 * y); quadraticTo(0f, 1210 * y, 42 * x, 1210 * y)
    lineTo(632 * x, 1210 * y); quadraticTo(674 * x, 1210 * y, 674 * x, 1168 * y)
    lineTo(674 * x, 394 * y); cubicTo(674 * x, 150 * y, 436 * x, 58 * y, 337 * x, 0f)
    close()
}

/** The day's film in an arch in the middle of the app, played once and left on its last picture. As iOS FilmPop. */
@Composable
private fun FilmPop(film: String, label: String, still: Boolean, onClose: () -> Unit) {
    BackHandler(onBack = onClose)
    val inn = remember { Animatable(if (still) 1f else 0f) }
    LaunchedEffect(Unit) { inn.animateTo(1f, tween(500)) }
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.28f * inn.value))
        .clickable(remember { MutableInteractionSource() }, null, onClickLabel = "إغلاق", onClick = onClose), Alignment.Center) {
        val ratio = 876f / 1572
        val w = minOf(maxWidth * 0.81f, maxHeight * 0.80f * ratio, 520.dp)
        Box(Modifier.size(w, w / ratio).graphicsLayer { alpha = inn.value; scaleX = 0.94f + 0.06f * inn.value; scaleY = scaleX }) {
            Box(Modifier.fillMaxSize().shadow(18.dp, Arch).clip(Arch).background(Color(0xFFD9D2C6))
                // The card itself does not close it.
                .clickable(remember { MutableInteractionSource() }, null) {}
                .clearAndSetSemantics { contentDescription = label }) {
                androidx.compose.ui.viewinterop.AndroidView({ FilmView(it, film, still) }, Modifier.fillMaxSize())
                Box(Modifier.fillMaxSize().border(1.5.dp, Color(0xFFF0D9A0), Arch))
            }
            // On the arch's right shoulder, outside the picture.
            Box(Modifier.align(androidx.compose.ui.AbsoluteAlignment.TopLeft).absoluteOffset(w * 0.94f - 24.dp, w / ratio * 0.05f - 24.dp).size(48.dp)
                .clickable(remember { MutableInteractionSource() }, null, onClick = onClose), Alignment.Center) {
                Box(Modifier.size(30.dp).background(Color(0xFFEDE6D6), CircleShape), Alignment.Center) {
                    Icon(Icons.Filled.Close, "إغلاق", Modifier.size(17.dp), tint = Color(0xFF26211C))
                }
            }
        }
    }
}

/** Plays a film from the assets, without sound; `still` shows only its last picture. */
@android.annotation.SuppressLint("ViewConstructor")
private class FilmView(context: android.content.Context, private val film: String, private val still: Boolean) :
    android.view.TextureView(context), android.view.TextureView.SurfaceTextureListener {
    private var player: android.media.MediaPlayer? = null
    private var at = 0

    init { isOpaque = false; surfaceTextureListener = this }

    override fun onSurfaceTextureAvailable(st: android.graphics.SurfaceTexture, w: Int, h: Int) {
        // A phone that cannot play it keeps the plain arch, and its words are in the card below.
        runCatching {
            player = android.media.MediaPlayer().apply {
                context.assets.openFd(film).use { setDataSource(it.fileDescriptor, it.startOffset, it.length) }
                setSurface(android.view.Surface(st))
                setOnPreparedListener { p ->
                    if (still) p.seekTo((p.duration - 40L).coerceAtLeast(0), android.media.MediaPlayer.SEEK_CLOSEST)
                    else { if (at > 0) p.seekTo(at.toLong(), android.media.MediaPlayer.SEEK_CLOSEST); p.start() }
                }
                setOnErrorListener { _, _, _ -> true }
                prepareAsync()
            }
        }
    }

    override fun onSurfaceTextureDestroyed(st: android.graphics.SurfaceTexture): Boolean {
        player?.let { at = runCatching { it.currentPosition }.getOrDefault(0); it.release() }
        player = null
        return true
    }

    override fun onSurfaceTextureSizeChanged(st: android.graphics.SurfaceTexture, w: Int, h: Int) {}
    override fun onSurfaceTextureUpdated(st: android.graphics.SurfaceTexture) {}
}

// The card's glitter: where across and down, how big, its period in seconds, its phase, which gold.
private val glitter = List(14) { floatArrayOf(0.04f + Random.nextFloat() * 0.92f, 0.08f + Random.nextFloat() * 0.84f, 3f + Random.nextFloat() * 3f, 1.6f + Random.nextFloat() * 1.6f, Random.nextFloat() * 6.28f, Random.nextFloat()) }

// Each light: where across, how big, when it starts, how long it falls.
private val popLights = List(26) { floatArrayOf(Random.nextFloat(), 5 + Random.nextFloat() * 6, Random.nextFloat() * 2.5f, 2.4f + Random.nextFloat() * 1.6f) }
