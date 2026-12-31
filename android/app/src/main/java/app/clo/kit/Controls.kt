package app.clo.kit

import android.view.Gravity
import android.view.WindowManager
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import androidx.core.view.WindowCompat
import app.clo.R
import kotlinx.coroutines.launch

/** What SwiftUI gives iOS for free: menus, sheets, switches. */

class MenuItem(val title: String, val icon: Int? = null, val dot: Color? = null, val selected: Boolean = false, val onClick: (() -> Unit)? = null)

/** Opens beside whatever it wraps. An item without `onClick` is a heading or a line to read. */
@Composable
fun Menu(items: List<MenuItem>, modifier: Modifier = Modifier, anchor: @Composable (open: () -> Unit) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        anchor { open = true }
        if (open) {
            val gap = with(LocalDensity.current) { Space.S.roundToPx() }
            val place = remember(gap) { Beside(gap) }; val grow = remember { Animatable(0f) }
            LaunchedEffect(Unit) { grow.animateTo(1f, spring(0.72f, 600f)) }
            Popup(place, { open = false }, PopupProperties(focusable = true)) {
                Column(
                    // Out of the corner it belongs to.
                    Modifier.graphicsLayer {
                        transformOrigin = place.corner
                        scaleX = 0.8f + 0.2f * grow.value; scaleY = scaleX; alpha = grow.value.coerceIn(0f, 1f)
                    }.padding(Space.S).shadow(12.dp, RoundedCornerShape(Radius.Cabinet), ambientColor = CloColor.Walnut, spotColor = CloColor.Walnut)
                        .background(CloColor.Cream, RoundedCornerShape(Radius.Cabinet)).border(1.dp, CloColor.Beige, RoundedCornerShape(Radius.Cabinet))
                        .widthIn(200.dp, 300.dp).heightIn(max = 600.dp).verticalScroll(rememberScrollState()).padding(vertical = Space.Xs),
                ) {
                    val marks = items.any { it.selected }
                    for (item in items) {
                        val tap = item.onClick?.let { act -> Modifier.press(sink = ROW) { open = false; act() }.semantics { if (item.selected) selected = true } }
                        Row(
                            (tap ?: Modifier).fillMaxWidth().heightIn(min = if (tap == null) 34.dp else 48.dp).padding(horizontal = Space.L, vertical = Space.S),
                            Arrangement.spacedBy(Space.M), Alignment.CenterVertically,
                        ) {
                            // An icon stands where the check would, so titles line up.
                            if (item.icon != null) CloIcon(item.icon, CloColor.Walnut, 20.dp)
                            else if (marks && tap != null) CloIcon(R.drawable.ic_check, if (item.selected) CloColor.Walnut else Color.Transparent, 20.dp)
                            item.dot?.let { Box(Modifier.size(20.dp).background(it, CircleShape).border(1.dp, CloColor.Tan, CircleShape)) }
                            CloText(item.title, if (tap == null) CloType.Caption else CloType.Body.medium, if (tap == null) CloColor.Oak else CloColor.Ink)
                        }
                    }
                }
            }
        }
    }
}

/** Under the anchor, or above it when there is no room. */
private class Beside(val gap: Int) : PopupPositionProvider {
    var corner by mutableStateOf(TransformOrigin(1f, 0f))
        private set
    override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
        val right = anchorBounds.center.x > windowSize.width / 2
        val x = (if (right) anchorBounds.right - popupContentSize.width + gap else anchorBounds.left - gap)
            .coerceIn(0, (windowSize.width - popupContentSize.width).coerceAtLeast(0))
        val below = anchorBounds.bottom
        val y = if (below + popupContentSize.height <= windowSize.height - gap) below else (anchorBounds.top - popupContentSize.height).coerceAtLeast(0)
        corner = TransformOrigin(if (right) 1f else 0f, if (y == below) 0f else 1f)
        return IntOffset(x, y)
    }
}

/** A cream panel from the bottom. Back, the dimmed area and pulling the handle all close it. */
@Composable
fun Sheet(title: String, onClose: () -> Unit, full: Boolean = true, content: @Composable ColumnScope.(close: () -> Unit) -> Unit) {
    val scope = rememberCoroutineScope()
    val shown = remember { Animatable(0f) }
    var height by remember { mutableStateOf(1) }
    // How far down it goes, 1 being all the way.
    val down = remember { Animatable(0f) }
    fun close() { scope.launch { shown.animateTo(0f); onClose() } }
    Dialog(::close, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val window = (LocalView.current.parent as DialogWindowProvider).window
        @Suppress("DEPRECATION")
        SideEffect {
            window.statusBarColor = android.graphics.Color.TRANSPARENT
            window.navigationBarColor = android.graphics.Color.TRANSPARENT
            window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN)
            window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
            window.setGravity(Gravity.BOTTOM)
            window.setDimAmount(0f)
            window.setWindowAnimations(0)
            // Under the status bar and the camera hole too, or they stay black.
            window.attributes = window.attributes.apply { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES }
            WindowCompat.getInsetsController(window, window.decorView).run { isAppearanceLightStatusBars = true; isAppearanceLightNavigationBars = true }
        }
        LaunchedEffect(Unit) { shown.animateTo(1f) }
        Box(Modifier.fillMaxSize().alpha(shown.value).background(CloColor.Ink.copy(alpha = 0.4f)).clickable(null, null) { close() }.semantics { contentDescription = "Close" })
        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.statusBars).padding(top = Space.S), Alignment.BottomCenter) {
            Column(
                Modifier.widthIn(max = 640.dp).fillMaxWidth().then(if (full) Modifier.fillMaxHeight() else Modifier)
                    .onSizeChanged { height = it.height }
                    .graphicsLayer { translationY = size.height * (1 - shown.value + down.value) }
                    .background(CloColor.Cream, RoundedCornerShape(topStart = Radius.Sheet, topEnd = Radius.Sheet))
                    .pointerInput(Unit) { detectTapGestures {} }
                    .semantics { paneTitle = title }
                    .navigationBarsPadding().imePadding(),
            ) {
                Box(
                    Modifier.fillMaxWidth().height(Space.Xl).draggable(
                        rememberDraggableState { d -> scope.launch { down.snapTo((down.value + d / height).coerceAtLeast(0f)) } }, Orientation.Vertical,
                        onDragStopped = { v -> if (down.value > 0.25f || v > 1500) { shown.animateTo(0f); onClose() } else down.animateTo(0f) },
                    ),
                    Alignment.Center,
                ) { Box(Modifier.size(36.dp, 5.dp).background(CloColor.Tan, CircleShape)) }
                content(::close)
            }
        }
    }
}

/** A question before something that can't be undone. */
@Composable
fun Confirm(title: String, message: String, action: String, onConfirm: () -> Unit, onClose: () -> Unit) = Dialog(onClose) {
    Column(
        Modifier.fillMaxWidth().background(CloColor.Cream, RoundedCornerShape(Radius.Sheet)).verticalScroll(rememberScrollState()).padding(Space.Screen),
        Arrangement.spacedBy(Space.M),
    ) {
        CloText(title, CloType.Subheading, CloColor.Walnut, Modifier.semantics { heading() })
        CloText(message, CloType.Body)
        Spacer(Modifier.height(Space.Xs))
        DangerButton(action, { onClose(); onConfirm() }, Modifier.fillMaxWidth())
        OutlineButton("Cancel", onClose)
    }
}

@Composable
fun DangerButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier) = Box(
    modifier.press(onClick = onClick).background(CloColor.DangerSoft, RoundedCornerShape(Radius.Button))
        .heightIn(min = Height.Button).padding(horizontal = Space.Xl, vertical = Space.S),
    Alignment.Center,
) { CloText(text, CloType.Button, CloColor.Danger) }

/** Words that act, with no box around them. */
@Composable
fun TextButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, color: Color = CloColor.Walnut) = Box(
    modifier.press(onClick = onClick).heightIn(min = 48.dp).padding(horizontal = Space.S),
    Alignment.Center,
) { CloText(text, CloType.Body.medium, color) }

@Composable
fun Toggle(title: String, on: Boolean, onChange: (Boolean) -> Unit, modifier: Modifier = Modifier) {
    val at by animateFloatAsState(if (on) 1f else 0f, spring(0.7f, 500f)); val touch = LocalHapticFeedback.current
    Row(
        modifier.fillMaxWidth().toggleable(on, role = Role.Switch) { touch.performHapticFeedback(if (it) HapticFeedbackType.ToggleOn else HapticFeedbackType.ToggleOff); onChange(it) }.heightIn(min = 50.dp).padding(vertical = Space.Xs),
        Arrangement.spacedBy(Space.M), Alignment.CenterVertically,
    ) {
        CloText(title, CloType.Body.medium, modifier = Modifier.weight(1f))
        Canvas(Modifier.size(50.dp, 30.dp)) {
            val r = size.height / 2
            drawRoundRect(androidx.compose.ui.graphics.lerp(CloColor.Tan, CloColor.Oak, at), cornerRadius = androidx.compose.ui.geometry.CornerRadius(r))
            drawCircle(CloColor.Cream, r - 3.dp.toPx(), Offset(r + (size.width - 2 * r) * at, r))
        }
    }
}

@Composable
fun Segments(titles: List<String>, selected: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    val at by animateFloatAsState(selected.toFloat(), spring(0.8f, 500f)); val touch = LocalHapticFeedback.current
    Row(
        modifier.fillMaxWidth().background(CloColor.Beige, CircleShape).padding(3.dp).drawBehind {
            val w = size.width / titles.size
            drawRoundRect(CloColor.Cream, Offset(w * at, 0f), Size(w, size.height), CornerRadius(size.height / 2))
        },
    ) {
        titles.forEachIndexed { i, t ->
            Box(
                Modifier.weight(1f).press(role = Role.Tab) { if (i != selected) touch.performHapticFeedback(HapticFeedbackType.SegmentTick); onSelect(i) }
                    .semantics { this.selected = i == selected }.heightIn(min = 42.dp),
                Alignment.Center,
            ) { CloText(t, CloType.Label.semibold, CloColor.Walnut) }
        }
    }
}

@Composable
fun Field(
    value: String, onChange: (String) -> Unit, label: String, style: TextStyle, modifier: Modifier = Modifier,
    keyboard: KeyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), actions: KeyboardActions = KeyboardActions.Default,
) = BasicTextField(
    value, onChange, modifier.semantics { contentDescription = label }, textStyle = style.copy(color = CloColor.Ink), singleLine = true,
    keyboardOptions = keyboard, keyboardActions = actions, cursorBrush = SolidColor(CloColor.Walnut),
    decorationBox = { field -> Box(contentAlignment = Alignment.CenterStart) { if (value.isEmpty()) CloText(label, style, CloColor.Oak); field() } },
)

@Composable
fun Line(alpha: Float = 0.4f) = Box(Modifier.fillMaxWidth().height(1.dp).background(CloColor.Tan.copy(alpha = alpha)))
