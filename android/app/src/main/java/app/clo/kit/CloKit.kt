package app.clo.kit

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.clo.R
import kotlinx.coroutines.delay
import kotlin.math.sin
import kotlin.random.Random

// Mirrors app/CLO/Theme.swift. Keep names and behaviour in step.

@OptIn(ExperimentalTextApi::class)
private fun dm(weight: Int) = Font(R.font.dm_sans, FontWeight(weight), variationSettings = FontVariation.Settings(FontVariation.weight(weight)))
val DmSans = FontFamily(dm(300), dm(400), dm(500), dm(600), dm(700))

@Composable
fun CloText(text: String, style: TextStyle, color: Color = CloColor.Ink, modifier: Modifier = Modifier) =
    BasicText(text, modifier, style.copy(color = color))

// Wardrobe pieces

/** Seeded so the grain is identical on every redraw. */
@Composable
fun Wood(modifier: Modifier = Modifier) {
    Canvas(modifier) {
        drawRect(Brush.horizontalGradient(WoodTone.Grain))
        val rng = Random(7)
        fun r(a: Float, b: Float) = a + rng.nextFloat() * (b - a)
        for (i in 0 until (size.width / 3.dp.toPx()).toInt()) {
            val x0 = i * 3.dp.toPx() + r(-1f, 1f)
            val amp = r(0.5f, 4f).dp.toPx(); val freq = r(0.004f, 0.015f); val phase = r(0f, 6.28f)
            val p = Path().apply {
                moveTo(x0, 0f)
                var y = 0f
                while (y <= size.height + 8) { lineTo(x0 + amp * sin(y / density * freq + phase), y); y += 8.dp.toPx() }
            }
            val tone = if (rng.nextFloat() > 0.5f) Color.Black else WoodTone.GrainLight
            drawPath(p, tone.copy(alpha = r(0.04f, 0.14f)), style = Stroke(r(0.5f, 2.2f).dp.toPx()))
        }
    }
}

@Composable
fun LightStrip(modifier: Modifier = Modifier, inset: Float = 18f) {
    Canvas(modifier.fillMaxWidth().height(150.dp)) {
        drawRect(Brush.verticalGradient(listOf(CloColor.WarmLight.copy(alpha = 0.32f), Color.Transparent)))
        val y = 9.5.dp.toPx(); val x = inset.dp.toPx()
        for ((w, a) in listOf(14f to 0.25f, 6f to 0.6f)) {
            drawLine(CloColor.WarmLight.copy(alpha = a), Offset(x, y), Offset(size.width - x, y), w.dp.toPx(), StrokeCap.Round)
        }
        drawLine(WoodTone.LightCore, Offset(x, y), Offset(size.width - x, y), 3.dp.toPx(), StrokeCap.Round)
    }
}

/** Lit wooden frame. Wood only appears where clothes are shown. */
@Composable
fun Cabinet(modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    val shape = RoundedCornerShape(Radius.Cabinet)
    Box(
        modifier
            .shadow(14.dp, shape, ambientColor = CloColor.Walnut, spotColor = CloColor.Walnut)
            .clip(shape)
            .border(5.dp, Brush.verticalGradient(WoodTone.Frame), shape),
    ) {
        Wood(Modifier.matchParentSize())
        content()
        LightStrip(Modifier.align(Alignment.TopCenter))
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

@Composable
fun Hanger(modifier: Modifier = Modifier.size(60.dp, 40.dp)) {
    Canvas(modifier) {
        val cx = size.width / 2; val s = size.height
        val p = Path().apply {
            moveTo(cx - s * 0.16f, s * 0.2f)
            quadraticTo(cx - s * 0.16f, 0f, cx, 0f)
            quadraticTo(cx + s * 0.2f, s * 0.08f, cx, s * 0.45f)
            lineTo(0f, s); lineTo(size.width, s); close()
        }
        drawPath(p, Brush.verticalGradient(WoodTone.Hanger), style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

// Controls

@Composable
private fun Pressable(onClick: () -> Unit, pressedAlpha: Float, content: @Composable (Modifier) -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    content(
        Modifier
            .scale(if (pressed) 0.98f else 1f)
            .alpha(if (pressed) pressedAlpha else 1f)
            .clickable(source, indication = null, role = Role.Button, onClick = onClick),
    )
}

@Composable
fun FilledButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, light: Boolean = false) =
    Pressable(onClick, 0.85f) { press ->
        Box(
            modifier.then(press).fillMaxWidth().defaultMinSize(minHeight = Height.Button)
                .background(if (light) CloColor.Cream else CloColor.Walnut, RoundedCornerShape(Radius.Button)),
            contentAlignment = Alignment.Center,
        ) { CloText(text, CloType.Button, if (light) CloColor.Walnut else CloColor.Cream) }
    }

@Composable
fun OutlineButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, onWood: Boolean = false) =
    Pressable(onClick, 0.75f) { press ->
        val shape = RoundedCornerShape(Radius.Button)
        Box(
            modifier.then(press).fillMaxWidth().defaultMinSize(minHeight = Height.Button)
                .background(if (onWood) Color.Transparent else CloColor.Cream, shape)
                .border(1.5.dp, if (onWood) CloColor.Cream.copy(alpha = 0.6f) else CloColor.Tan, shape),
            contentAlignment = Alignment.Center,
        ) { CloText(text, CloType.Button, if (onWood) CloColor.Cream else CloColor.Walnut) }
    }

@Composable
fun RoundIcon(label: String, onClick: () -> Unit, modifier: Modifier = Modifier, icon: @Composable () -> Unit) = Box(
    modifier.size(Height.Tap)
        .background(CloColor.Beige.copy(alpha = 0.6f), CircleShape)
        .clip(CircleShape)
        .clickable(role = Role.Button, onClick = onClick)
        .semantics { contentDescription = label },
    contentAlignment = Alignment.Center,
) { icon() }

@Composable
fun Chip(title: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) = Box(
    modifier.defaultMinSize(minHeight = Height.Chip)
        .clip(CircleShape)
        .background(if (selected) CloColor.Walnut else CloColor.Cream)
        .border(1.dp, if (selected) Color.Transparent else CloColor.Tan, CircleShape)
        .clickable(role = Role.Button, onClick = onClick)
        .semantics { this.selected = selected }
        .padding(horizontal = 14.dp),
    contentAlignment = Alignment.Center,
) { CloText(title, CloType.Label, if (selected) CloColor.Cream else CloColor.Ink) }

@Composable
fun ScreenHeader(title: String, modifier: Modifier = Modifier, subtitle: String? = null, trailing: @Composable () -> Unit = {}) =
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Column(Modifier.weight(1f)) {
            CloText(title, CloType.Title, CloColor.Walnut)
            if (subtitle != null) CloText(subtitle, CloType.Label.copy(fontWeight = FontWeight.Normal), CloColor.Oak)
        }
        trailing()
    }

data class Toast(val text: String, val id: Long = System.nanoTime(), val undo: (() -> Unit)? = null)

@Composable
fun ToastView(toast: Toast?, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    LaunchedEffect(toast?.id) { if (toast != null) { delay(4000); onDismiss() } }
    AnimatedVisibility(toast != null, modifier, enter = slideInVertically { it } + fadeIn(), exit = slideOutVertically { it } + fadeOut()) {
        val t = toast ?: return@AnimatedVisibility
        Row(
            Modifier.padding(horizontal = Space.Screen).padding(bottom = Space.S)
                .fillMaxWidth().defaultMinSize(minHeight = Height.Toast)
                .background(CloColor.Walnut, RoundedCornerShape(Radius.Button))
                .padding(horizontal = 18.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            CloText(t.text, CloType.Body.copy(fontWeight = FontWeight.Medium), CloColor.Cream, Modifier.weight(1f))
            t.undo?.let { undo ->
                Spacer(Modifier.size(Space.M))
                CloText("Undo", CloType.Body.copy(fontWeight = FontWeight.Bold), CloColor.WarmLight,
                    Modifier.clickable(role = Role.Button) { undo(); onDismiss() }.padding(vertical = 12.dp))
            }
        }
    }
}

@Composable
fun CloScreen(content: @Composable BoxScope.() -> Unit) = Box(Modifier.fillMaxSize().background(CloColor.Cream), content = content)
