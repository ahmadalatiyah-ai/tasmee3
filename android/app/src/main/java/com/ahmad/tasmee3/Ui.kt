package com.ahmad.tasmee3

import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog

// Pieces shared by the screens.

@Composable
fun RoundButton(icon: ImageVector, label: String, size: Int = 44, onClick: () -> Unit) {
    Box(Modifier.size(size.dp).clip(CircleShape).background(Theme.raised).clickable(role = Role.Button, onClick = onClick), Alignment.Center) {
        Icon(icon, label, tint = Theme.soft, modifier = Modifier.size(20.dp))
    }
}

/** A screen's title, with a button that closes it. */
@Composable
fun ScreenTitle(text: String, onClose: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        RoundButton(Icons.Filled.Close, "إغلاق", onClick = onClose)
        Text(text, fontSize = 21.sp, fontWeight = FontWeight.Bold)
    }
}

enum class Look { FILLED, TEAL, OUTLINE, DANGER }

@Composable
fun BigButton(text: String, look: Look, modifier: Modifier = Modifier, enabled: Boolean = true, size: Float = 15.5f, onClick: () -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    val ground = when (look) { Look.FILLED -> Theme.ink; Look.TEAL -> Theme.tealButton; else -> Color.Transparent }
    val edge = when (look) { Look.OUTLINE -> Theme.line; Look.DANGER -> Theme.redLine; else -> Color.Transparent }
    val ink = when (look) { Look.FILLED -> Theme.bg; Look.TEAL -> Theme.onTeal; Look.DANGER -> Theme.red; else -> Theme.ink }
    Box(
        modifier.alpha(if (enabled) 1f else 0.4f).heightIn(min = 50.dp).clip(shape).background(ground).border(1.dp, edge, shape)
            .clickable(enabled, role = Role.Button, onClick = onClick).padding(horizontal = 8.dp),
        Alignment.Center,
    ) { Text(text, color = ink, fontSize = size.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center, maxLines = 1) }
}

@Composable
fun HairLine(modifier: Modifier = Modifier) = Spacer(modifier.fillMaxWidth().height(1.dp).background(Theme.hairline))

/** Buttons fixed under a scrolling screen. */
@Composable
fun BottomButtons(content: @Composable RowScope.() -> Unit) {
    HairLine()
    Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(10.dp), content = content)
}

@Composable
fun Section(title: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(title, color = Theme.sub, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        content()
    }
}

/** A choice with a line about it; [many]: more than one may be on. */
@Composable
fun Choice(on: Boolean, title: String, sub: String, many: Boolean = false, onClick: () -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(if (on) Theme.tealBg else Theme.card)
            .border(if (on) 1.5.dp else 1.dp, if (on) Theme.teal else Theme.line, shape)
            .clickable(role = if (many) Role.Checkbox else Role.RadioButton, onClick = onClick).semantics { selected = on }
            .heightIn(min = 64.dp).padding(horizontal = 14.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        if (many) Tick(on) else Box(Modifier.size(20.dp).border(if (on) 6.dp else 2.dp, if (on) Theme.teal else Theme.faint, CircleShape))
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text(sub, color = Theme.sub, fontSize = 12.5.sp, lineHeight = 17.sp)
        }
    }
}

@Composable
fun Tick(on: Boolean) {
    val shape = RoundedCornerShape(5.dp)
    Box(Modifier.size(21.dp).clip(shape).background(if (on) Theme.teal else Color.Transparent).border(2.dp, if (on) Theme.teal else Theme.faint, shape), Alignment.Center) {
        if (on) Icon(Icons.Filled.Check, null, tint = Theme.bg, modifier = Modifier.size(16.dp))
    }
}

/** The ground of every bar in the app: the same as the bottom bar's, floating over what is under it. */
@Composable
fun FloatingBar(modifier: Modifier = Modifier, flat: Boolean = false, content: @Composable () -> Unit) =
    Surface(modifier, shape = CircleShape, color = if (flat) Theme.bg else Theme.card.copy(alpha = 0.96f),
        shadowElevation = if (flat) 0.dp else 6.dp, border = BorderStroke(1.dp, Theme.line), content = content)

/** One choice of a few, side by side, its mark sliding to what is chosen. [flat]: inside a card. */
@Composable
fun <T> Segments(options: List<Pair<T, String>>, value: T, flat: Boolean = false, onPick: (T) -> Unit) {
    FloatingBar(Modifier.fillMaxWidth(), flat) {
        BoxWithConstraints(Modifier.padding(5.dp)) {
            val w = maxWidth / options.size
            val at = options.indexOfFirst { it.first == value }
            val x by animateDpAsState(w * maxOf(at, 0), spring(0.8f, Spring.StiffnessMediumLow), label = "segment")
            if (at >= 0) Box(Modifier.offset(x = x).width(w).height(40.dp).background(Theme.tealBg, CircleShape))
            Row {
                for ((v, label) in options) {
                    val on = v == value
                    Box(
                        Modifier.weight(1f).height(40.dp).clip(CircleShape).clickable(role = Role.RadioButton) { onPick(v) }.semantics { selected = on },
                        Alignment.Center,
                    ) { Text(label, color = if (on) Theme.teal else Theme.soft, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1) }
                }
            }
        }
    }
}

@Composable
fun SearchField(query: String, hint: String, modifier: Modifier = Modifier, onChange: (String) -> Unit) {
    FloatingBar(modifier.fillMaxWidth()) {
        Row(Modifier.height(48.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Icon(Icons.Filled.Search, null, tint = Theme.sub, modifier = Modifier.size(20.dp))
            Box(Modifier.weight(1f)) {
                if (query.isEmpty()) Text(hint, color = Theme.sub, fontSize = 16.sp)
                BasicTextField(query, onChange, Modifier.fillMaxWidth().semantics { contentDescription = hint }, singleLine = true,
                    textStyle = TextStyle(color = Theme.ink, fontSize = 16.sp), cursorBrush = SolidColor(Theme.teal))
            }
            if (query.isNotEmpty()) Icon(Icons.Filled.Close, "مسح البحث", tint = Theme.sub,
                modifier = Modifier.clip(CircleShape).clickable { onChange("") }.padding(8.dp).size(18.dp))
        }
    }
}

/** A list with bars floating over its top: it begins under them, and passes under them as it goes. [list] is given the room to leave. */
@Composable
fun UnderBars(modifier: Modifier, bars: @Composable ColumnScope.() -> Unit, list: @Composable (Dp) -> Unit) {
    var room by remember { mutableIntStateOf(0) }
    Box(modifier) {
        list(with(LocalDensity.current) { room.toDp() })
        // (The list fades out under the title instead of being cut there.)
        Box(Modifier.fillMaxWidth().height(22.dp).background(Brush.verticalGradient(listOf(Theme.bg, Theme.bg.copy(alpha = 0f)))))
        Column(Modifier.fillMaxWidth().onSizeChanged { room = it.height }.padding(start = 12.dp, end = 12.dp, top = 8.dp, bottom = 10.dp),
            Arrangement.spacedBy(8.dp), content = bars)
    }
}

@Composable
fun Confirm(title: String, yes: String, text: String? = null, no: String = "إلغاء", color: Color = Theme.red, word: String? = null, onYes: () -> Unit, onDismiss: () -> Unit) {
    // With a [word], the button waits until it is typed.
    var typed by remember { mutableStateOf("") }
    val sure = word == null || typed.trim() == word
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = Theme.sheet, titleContentColor = Theme.ink, textContentColor = Theme.soft,
        title = { Text(title, fontSize = 18.sp, fontWeight = FontWeight.Bold) },
        text = text?.let { { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Text(it, fontSize = 14.5.sp); if (word != null) Field(typed, word, { typed = it }, minHeight = 0) } } },
        confirmButton = { TextButton({ onDismiss(); onYes() }, enabled = sure) { Text(yes, color = if (sure) color else Theme.sub, fontWeight = FontWeight.Bold) } },
        dismissButton = { TextButton(onDismiss) { Text(no, color = Theme.soft) } },
    )
}

/** Pick one of a long list. */
@Composable
fun PickList(title: String, options: List<String>, selected: Int, search: (@Composable () -> Unit)? = null, onPick: (Int) -> Unit, onDismiss: () -> Unit) {
    Dialog(onDismiss) {
        Column(Modifier.fillMaxWidth().heightIn(max = 560.dp).background(Theme.sheet, RoundedCornerShape(24.dp)).padding(vertical = 16.dp)) {
            Text(title, color = Theme.ink, fontSize = 18.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp))
            if (search != null) Box(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) { search() }
            LazyColumn(state = rememberLazyListState(maxOf(0, selected - 2)), contentPadding = PaddingValues(horizontal = 20.dp)) {
                itemsIndexed(options) { i, o ->
                    Row(Modifier.fillMaxWidth().clickable { onPick(i); onDismiss() }.heightIn(min = 50.dp), verticalAlignment = Alignment.CenterVertically) {
                        TitleText(o, 19f, Modifier.weight(1f), color = if (i == selected) Theme.teal else Theme.ink)
                        if (i == selected) Icon(Icons.Filled.Check, null, tint = Theme.teal, modifier = Modifier.size(18.dp))
                    }
                    HairLine()
                }
            }
        }
    }
}

/** A text field on the design's card ground. */
@Composable
fun Field(value: String, hint: String, onChange: (String) -> Unit, modifier: Modifier = Modifier, error: Boolean = false, singleLine: Boolean = true, minHeight: Int = 220, style: TextStyle = TextStyle(fontSize = 16.sp)) {
    val shape = RoundedCornerShape(14.dp)
    Box(modifier.fillMaxWidth().background(Theme.card, shape).border(BorderStroke(1.dp, if (error) Theme.red else Theme.line), shape).padding(14.dp)) {
        if (value.isEmpty()) Text(hint, color = Theme.sub, fontSize = 15.sp)
        BasicTextField(value, onChange, Modifier.fillMaxWidth().semantics { contentDescription = hint }.then(if (singleLine) Modifier else Modifier.heightIn(min = minHeight.dp)),
            singleLine = singleLine, textStyle = style.copy(color = Theme.ink), cursorBrush = SolidColor(Theme.teal))
    }
}
