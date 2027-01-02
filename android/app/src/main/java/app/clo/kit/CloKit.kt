package app.clo.kit

import android.provider.Settings
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.clo.R
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin
import kotlin.random.Random
import kotlinx.coroutines.delay

// Mirrors app/CLO/Theme.swift. Keep names and behaviour in step.

@OptIn(ExperimentalTextApi::class)
private fun dm(weight: Int) = Font(R.font.dm_sans, FontWeight(weight), variationSettings = FontVariation.Settings(FontVariation.weight(weight)))
val DmSans = FontFamily(dm(300), dm(400), dm(500), dm(600), dm(700))

@Composable
fun CloText(
    text: String, style: TextStyle, color: Color = CloColor.Ink, modifier: Modifier = Modifier, lines: Int = Int.MAX_VALUE,
    /** How far the text may shrink to fit its lines. */
    shrink: Float = 1f,
) = BasicText(
    text, modifier, style.copy(color = color), maxLines = lines, overflow = TextOverflow.Ellipsis,
    autoSize = if (shrink < 1f) TextAutoSize.StepBased(style.fontSize * shrink, style.fontSize) else null,
)

val TextStyle.normal get() = copy(fontWeight = FontWeight.Normal)
val TextStyle.medium get() = copy(fontWeight = FontWeight.Medium)
val TextStyle.semibold get() = copy(fontWeight = FontWeight.SemiBold)
val TextStyle.bold get() = copy(fontWeight = FontWeight.Bold)

/** Decorative. The control around it carries the name. */
@Composable
fun CloIcon(icon: Int, color: Color = CloColor.Walnut, size: Dp = 20.dp, modifier: Modifier = Modifier) =
    Image(painterResource(icon), null, modifier.size(size), colorFilter = ColorFilter.tint(color))

/** For bars and chips that would break at the largest text sizes. */
@Composable
fun CapText(max: Float, content: @Composable () -> Unit) {
    val d = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(d.density, min(d.fontScale, max)), content = content)
}

// Wardrobe pieces

/** Seeded so the grain is identical on every redraw. */
fun DrawScope.wood() {
    drawRect(Brush.horizontalGradient(WoodTone.Grain))
    val rng = Random(7)
    fun r(a: Float, b: Float) = a + rng.nextFloat() * (b - a)
    for (i in 0 until (size.width / 3.dp.toPx()).toInt()) {
        val x0 = i * 3.dp.toPx() + r(-1f, 1f)
        val amp = r(0.3f, 2f).dp.toPx(); val freq = r(0.004f, 0.015f); val phase = r(0f, 6.28f)
        val p = Path().apply {
            moveTo(x0, 0f)
            var y = 0f
            while (y <= size.height + 8) { lineTo(x0 + amp * sin(y / density * freq + phase), y); y += 8.dp.toPx() }
        }
        val tone = if (rng.nextFloat() > 0.5f) Color.Black else WoodTone.GrainLight
        drawPath(p, tone.copy(alpha = r(0.02f, 0.08f)), style = Stroke(r(0.5f, 2.2f).dp.toPx()))
    }
}

fun DrawScope.lightStrip(inset: Float = 18f) {
    drawRect(Brush.verticalGradient(listOf(CloColor.WarmLight.copy(alpha = 0.5f), Color.Transparent), endY = 150.dp.toPx()), size = Size(size.width, min(size.height, 150.dp.toPx())))
    val y = 9.5.dp.toPx(); val x = inset.dp.toPx()
    for ((w, a) in listOf(14f to 0.25f, 6f to 0.6f)) {
        drawLine(CloColor.WarmLight.copy(alpha = a), Offset(x, y), Offset(size.width - x, y), w.dp.toPx(), StrokeCap.Round)
    }
    drawLine(WoodTone.LightCore, Offset(x, y), Offset(size.width - x, y), 3.dp.toPx(), StrokeCap.Round)
}

/** Offscreen, so the grain is drawn once and not on every frame. */
@Composable
fun Wood(modifier: Modifier = Modifier) = Canvas(modifier.graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }) { wood() }

@Composable
fun LightStrip(modifier: Modifier = Modifier, inset: Float = 18f) = Canvas(modifier.fillMaxWidth().height(150.dp)) { lightStrip(inset) }

/** Lit wooden frame. Wood only appears where clothes are shown. */
@Composable
fun Cabinet(modifier: Modifier = Modifier, lit: Boolean = true, radius: Dp = Radius.Cabinet, content: @Composable BoxScope.() -> Unit) {
    val shape = RoundedCornerShape(radius)
    Box(
        modifier
            .shadow(if (radius < Radius.Cabinet) 6.dp else 14.dp, shape, ambientColor = CloColor.Walnut, spotColor = CloColor.Walnut)
            .clip(shape)
            .border(if (radius < Radius.Cabinet) 3.dp else 5.dp, Brush.verticalGradient(WoodTone.Frame), shape),
    ) {
        Wood(Modifier.matchParentSize())
        if (lit) LightStrip(Modifier.align(Alignment.TopCenter))
        content()
    }
}

@Composable
fun Rail(modifier: Modifier = Modifier) = Box(
    modifier.fillMaxWidth().height(7.dp)
        .shadow(3.dp, CircleShape)
        .background(Brush.verticalGradient(WoodTone.Rail), CircleShape),
)

@Composable
fun Shelf(modifier: Modifier = Modifier) = Box(
    modifier.fillMaxWidth().height(12.dp)
        .shadow(4.dp)
        .background(Brush.verticalGradient(WoodTone.Shelf)),
)

/** Wooden shoulders on a brass hook. */
fun DrawScope.hanger() {
    val cx = size.width / 2; val h = size.height
    val hook = Path().apply {
        moveTo(cx, h * 0.42f)
        cubicTo(cx, h * 0.26f, cx + h * 0.15f, h * 0.26f, cx + h * 0.15f, h * 0.12f)
        cubicTo(cx + h * 0.15f, -h * 0.01f, cx - h * 0.08f, -h * 0.01f, cx - h * 0.12f, h * 0.1f)
    }
    drawPath(hook, WoodTone.Rail[2], style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round))
    val wood = Path().apply {
        moveTo(cx, h * 0.36f)
        cubicTo(cx - h * 0.2f, h * 0.38f, 0f, h * 0.82f, 0f, h)
        lineTo(size.width, h)
        cubicTo(size.width, h * 0.82f, cx + h * 0.2f, h * 0.38f, cx, h * 0.36f)
    }
    drawPath(wood, Brush.verticalGradient(WoodTone.Hanger, startY = h * 0.42f, endY = h))
}

@Composable
fun Hanger(modifier: Modifier = Modifier.size(84.dp, 33.dp)) = Canvas(modifier) { hanger() }

// Controls

@Composable
private fun Pressable(onClick: () -> Unit, enabled: Boolean = true, content: @Composable (Modifier) -> Unit) {
    val strength by animateFloatAsState(if (enabled) 1f else 0.5f)
    content(Modifier.alpha(strength).press(enabled, onClick = onClick))
}

@Composable
private fun ButtonFace(text: String, icon: Int?, color: Color) = Row(
    Modifier.padding(horizontal = Space.M, vertical = Space.S), Arrangement.spacedBy(Space.S, Alignment.CenterHorizontally), Alignment.CenterVertically,
) {
    if (icon != null) CloIcon(icon, color, 22.dp)
    if (text.isNotEmpty()) CloText(text, CloType.Button.copy(textAlign = TextAlign.Center), color, Modifier.weight(1f, fill = false), lines = if (' ' in text) 3 else 1, shrink = 0.7f)
}

@Composable
fun FilledButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, light: Boolean = false, icon: Int? = null, enabled: Boolean = true) =
    Pressable(onClick, enabled) { press ->
        Box(
            modifier.then(press).fillMaxWidth().defaultMinSize(minHeight = Height.Button)
                .background(if (light) CloColor.Cream else CloColor.Walnut, RoundedCornerShape(Radius.Button)),
            contentAlignment = Alignment.Center,
        ) { ButtonFace(text, icon, if (light) CloColor.Walnut else CloColor.Cream) }
    }

@Composable
fun OutlineButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, onWood: Boolean = false, icon: Int? = null, enabled: Boolean = true) =
    Pressable(onClick, enabled) { press ->
        val shape = RoundedCornerShape(Radius.Button)
        Box(
            modifier.then(press).fillMaxWidth().defaultMinSize(minHeight = Height.Button)
                .background(if (onWood) Color.Transparent else CloColor.Cream, shape)
                .border(1.5.dp, if (onWood) CloColor.Walnut.copy(alpha = 0.6f) else CloColor.Tan, shape),
            contentAlignment = Alignment.Center,
        ) { ButtonFace(text, icon, CloColor.Walnut) }
    }

/** Small header action: Sign in, Done, Post a look. */
@Composable
fun PillButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, dark: Boolean = false, label: String = text, icon: (@Composable () -> Unit)? = null) =
    Pressable(onClick) { press ->
        Row(
            modifier.then(press).defaultMinSize(minHeight = Height.Tap)
                .background(if (dark) CloColor.Walnut else CloColor.Beige, CircleShape)
                .semantics { if (label != text) contentDescription = label }
                .padding(horizontal = 15.dp),
            Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), Alignment.CenterVertically,
        ) {
            icon?.invoke()
            if (text.isNotEmpty()) CloText(text, CloType.Label.semibold, if (dark) CloColor.Cream else CloColor.Walnut)
        }
    }

fun Modifier.dashed(color: Color, radius: Dp) = drawBehind {
    val w = 1.5.dp.toPx()
    drawRoundRect(
        color, Offset(w / 2, w / 2), Size(size.width - w, size.height - w), CornerRadius(min(radius.toPx(), size.minDimension / 2)),
        Stroke(w, pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 5.dp.toPx()))),
    )
}

/** Dashed "add" slot. Fills the space it is given. */
@Composable
fun AddSlot(title: String, onClick: () -> Unit, modifier: Modifier = Modifier) = Column(
    modifier.press(onClick = onClick)
        .dashed(CloColor.Walnut.copy(alpha = 0.55f), Radius.Button)
        .padding(6.dp),
    verticalArrangement = Arrangement.Center,
    horizontalAlignment = Alignment.CenterHorizontally,
) {
    val style = CloType.Label.copy(fontWeight = FontWeight.SemiBold)
    CloIcon(R.drawable.ic_plus, CloColor.Ink, 18.dp)
    CloText(title, style.copy(textAlign = TextAlign.Center))
}

@Composable
fun RoundIcon(label: String, onClick: () -> Unit, modifier: Modifier = Modifier, icon: @Composable () -> Unit) = Box(
    modifier.size(Height.Tap)
        .press(sink = 0.88f, onClick = onClick)
        .background(CloColor.Beige.copy(alpha = 0.6f), CircleShape)
        .semantics { contentDescription = label },
    contentAlignment = Alignment.Center,
) { icon() }

@Composable
fun RoundIcon(icon: Int, label: String, onClick: () -> Unit, modifier: Modifier = Modifier) =
    RoundIcon(label, onClick, modifier) { CloIcon(icon, CloColor.Walnut, 22.dp) }

@Composable
fun Chip(title: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) = Box(
    modifier.defaultMinSize(minHeight = Height.Chip)
        .press(onClick = onClick)
        .background(animateColorAsState(if (selected) CloColor.Walnut else CloColor.Cream).value, CircleShape)
        .border(1.dp, if (selected) Color.Transparent else CloColor.Tan, CircleShape)
        .semantics { this.selected = selected }
        .padding(horizontal = 14.dp),
    contentAlignment = Alignment.Center,
) { CloText(title, CloType.Label, animateColorAsState(if (selected) CloColor.Cream else CloColor.Ink).value) }

@Composable
fun ScreenHeader(title: String, modifier: Modifier = Modifier, subtitle: String? = null, trailing: @Composable () -> Unit = {}) =
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Column(Modifier.weight(1f)) {
            CloText(title, CloType.Title, CloColor.Walnut, Modifier.semantics { heading() })
            if (subtitle != null) CloText(subtitle, CloType.Label.copy(fontWeight = FontWeight.Normal), CloColor.Oak)
        }
        trailing()
    }

val TagBarColor = lerp(CloColor.Beige, CloColor.Cream, 0.45f)

class TagEntry(val title: String, val icon: Int)

/** Bottom navigation: the open tab hangs from a brass rail like a clothes tag. The + between the tabs is a button, so the tag never stops on it. */
@Composable
fun TagBar(entries: List<TagEntry>, selected: Int, onSelect: (Int) -> Unit, onAdd: () -> Unit, modifier: Modifier = Modifier) = CapText(1.2f) {
    // Tabs after the + stand one place further.
    fun place(i: Int) = if (i < entries.size / 2) i else i + 1
    val goal = place(selected)
    val resolver = LocalContext.current.contentResolver; val touch = LocalHapticFeedback.current
    var x by remember { mutableFloatStateOf(goal.toFloat()) }
    var angle by remember { mutableFloatStateOf(0f) }
    // Speeds of the hook and the swing, kept so a tap mid-swing carries on.
    val speed = remember { floatArrayOf(0f, 0f) }
    // Same spring and pendulum as TagSwing in Theme.swift, 77 points per tab.
    LaunchedEffect(selected) {
        if (Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f) {
            x = goal.toFloat(); angle = 0f; speed.fill(0f)
            return@LaunchedEffect
        }
        var last = withFrameNanos { it }
        while (true) {
            val now = withFrameNanos { it }
            val h = min(1 / 30f, (now - last) / 1e9f) / 8
            last = now
            repeat(8) {
                val push = 230 * (goal - x) * 77 - 27 * speed[0]
                speed[0] += push * h; x += speed[0] * h / 77
                speed[1] += (-150 * sin(angle) - 6.5f * speed[1] + push * 0.0105f * cos(angle)) * h
                angle = (angle + speed[1] * h).coerceIn(-0.5f, 0.5f)
            }
            if (abs(goal - x) < 0.002f && abs(speed[0]) < 1 && abs(angle) < 0.002f && abs(speed[1]) < 0.01f) break
        }
        x = goal.toFloat(); angle = 0f; speed.fill(0f)
    }
    fun cover(i: Int) = (1 - abs(x - place(i)) * 2).coerceIn(0f, 1f)
    BoxWithConstraints(modifier.fillMaxWidth().background(TagBarColor).height(66.dp)) {
        val tab = maxWidth / (entries.size + 1)
        Box(Modifier.fillMaxWidth().height(7.dp).background(Brush.verticalGradient(WoodTone.Rail)))
        Row {
            entries.forEachIndexed { i, e ->
                if (i == entries.size / 2) Box(Modifier.size(tab, 66.dp).press(sink = 1f, onClick = onAdd).semantics { contentDescription = "Add pieces" }.padding(top = 12.dp), Alignment.Center) {
                    Box(Modifier.size(48.dp, 46.dp).background(CloColor.Tan.copy(alpha = 0.5f), RoundedCornerShape(Radius.Button)), Alignment.Center) { CloIcon(R.drawable.ic_plus_bold, CloColor.Walnut, 28.dp) }
                }
                Box(Modifier.size(tab, 66.dp)
                    .clickable(remember { MutableInteractionSource() }, null, role = Role.Tab) { if (i != selected) touch.performHapticFeedback(HapticFeedbackType.SegmentTick); onSelect(i) }
                    .clearAndSetSemantics { contentDescription = e.title; this.selected = i == selected }) {
                    TagFace(e, CloColor.Oak, Modifier.fillMaxSize().padding(top = 12.dp).alpha(1 - cover(i)))
                }
            }
        }
        Box(
            Modifier.offset(x = tab * x + (tab - min(74f, tab.value).dp) / 2, y = (-3).dp).size(min(74f, tab.value).dp, 67.dp)
                .graphicsLayer { rotationZ = Math.toDegrees(angle.toDouble()).toFloat(); transformOrigin = TransformOrigin(0.5f, 0.1f) }
                .clearAndSetSemantics {},
        ) {
            Box(Modifier.align(Alignment.TopCenter).size(11.dp, 24.dp).border(2.5.dp, WoodTone.Rail[2], RoundedCornerShape(topStart = 7.dp, topEnd = 7.dp)))
            Box(Modifier.padding(top = 17.dp).fillMaxSize().shadow(5.dp, RoundedCornerShape(12.dp)).background(CloColor.Walnut, RoundedCornerShape(12.dp))) {
                entries.forEachIndexed { i, e -> TagFace(e, CloColor.Cream, Modifier.fillMaxSize().alpha(cover(i))) }
            }
        }
    }
}

@Composable
private fun TagFace(entry: TagEntry, color: Color, modifier: Modifier) =
    Column(modifier, verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(25.dp), contentAlignment = Alignment.Center) { CloIcon(entry.icon, color, 25.dp) }
        CloText(entry.title, CloType.Small.copy(fontSize = 11.sp).semibold, color, lines = 1)
    }

data class Toast(val text: String, val id: Long = System.nanoTime(), val undo: (() -> Unit)? = null)

@Composable
fun ToastView(toast: Toast?, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    val a11y = LocalAccessibilityManager.current
    LaunchedEffect(toast?.id) {
        if (toast != null) { delay(a11y?.calculateRecommendedTimeoutMillis(4000, containsText = true, containsControls = toast.undo != null) ?: 4000); onDismiss() }
    }
    // Keeps the words while it slides away.
    var last by remember { mutableStateOf(toast) }
    if (toast != null) last = toast
    AnimatedVisibility(toast != null, modifier, enter = slideInVertically { it } + fadeIn(), exit = slideOutVertically { it } + fadeOut()) {
        val t = last ?: return@AnimatedVisibility
        Row(
            Modifier.padding(horizontal = Space.Screen).padding(bottom = Space.M)
                .semantics { liveRegion = LiveRegionMode.Polite }
                .fillMaxWidth().defaultMinSize(minHeight = Height.Toast)
                .background(CloColor.Walnut, RoundedCornerShape(Radius.Button))
                .padding(horizontal = 18.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            CloText(t.text, CloType.Body.copy(fontWeight = FontWeight.Medium), CloColor.Cream, Modifier.weight(1f))
            t.undo?.let { undo ->
                Spacer(Modifier.size(Space.M))
                CloText("Undo", CloType.Body.copy(fontWeight = FontWeight.Bold), CloColor.WarmLight,
                    Modifier.press { onDismiss(); undo() }.padding(vertical = 14.dp))
            }
        }
    }
}

@Composable
fun CloScreen(content: @Composable BoxScope.() -> Unit) = Box(Modifier.fillMaxSize().background(CloColor.Cream), content = content)
