package app.clo.kit

import androidx.compose.animation.AnimatedContentTransitionScope
import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.EnterExitState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

// How things move. All of it stops when the phone's animations are off: Compose reads that setting.

/** How far a full-width row sinks. Smaller than a button, or its ends would travel. */
const val ROW = 0.98f

/** A tap that can be felt: it sinks under the finger and springs back. Goes before the background, so all of it moves. */
@Composable
fun Modifier.press(enabled: Boolean = true, role: Role? = Role.Button, label: String? = null, sink: Float = 0.95f, onClick: () -> Unit): Modifier {
    val source = remember { MutableInteractionSource() }
    val down = remember { Animatable(0f) }
    LaunchedEffect(source) {
        var sinking: Job? = null; var rising: Job? = null
        source.interactions.collect { i ->
            when (i) {
                is PressInteraction.Press -> { rising?.cancel(); sinking = launch { down.animateTo(1f, tween(80)) } }
                // A quick tap is over within a frame or two. It still sinks all the way first.
                is PressInteraction.Release, is PressInteraction.Cancel -> { val before = sinking; rising = launch { before?.join(); down.animateTo(0f, spring(0.45f, 700f)) } }
            }
        }
    }
    // Only ever with a keyboard: a finger doesn't focus.
    val focused by source.collectIsFocusedAsState()
    // The tap area stays outside the layer, so it keeps its size while the rest shrinks.
    return clickable(source, null, enabled, label, role, onClick).graphicsLayer {
        val s = 1 - (1 - sink) * down.value
        scaleX = s; scaleY = s
        alpha = 1 - 0.18f * down.value.coerceIn(0f, 1f)
    }.then(if (focused) Modifier.border(3.dp, CloColor.Oak, RoundedCornerShape(Radius.Button)) else Modifier)
}

/** One thing in the place of another: a tab, a filter, a line of text. */
fun swap(): ContentTransform = fadeIn(tween(180)) + scaleIn(tween(220, easing = FastOutSlowInEasing), 0.98f) togetherWith fadeOut(tween(140))

/** Without the growing, for words. Null keeps what is around it from being resized frame by frame. */
fun AnimatedContentTransitionScope<*>.words(): ContentTransform = (fadeIn(tween(220, 60)) togetherWith fadeOut(tween(90))).using(null)

/** Wraps what a transition brings in. No taps until it has arrived or once it is leaving, or a quick second tap lands on the wrong screen. */
@Composable
fun AnimatedVisibilityScope.Settled(content: @Composable () -> Unit) {
    val moving = transition.isRunning || transition.targetState != EnterExitState.Visible
    Box(
        Modifier.pointerInput(moving) {
            if (moving) awaitPointerEventScope { while (true) awaitPointerEvent(PointerEventPass.Initial).changes.forEach { it.consume() } }
        },
        propagateMinConstraints = true,
    ) { content() }
}

/** Deeper into a page, or back out. */
fun push(forward: Boolean): ContentTransform {
    val way = if (forward) 1 else -1
    return slideInHorizontally(tween(300, easing = FastOutSlowInEasing)) { it / 5 * way } + fadeIn(tween(220, 40)) togetherWith
        slideOutHorizontally(tween(300, easing = FastOutSlowInEasing)) { -it / 5 * way } + fadeOut(tween(120))
}
