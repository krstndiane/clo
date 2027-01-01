package app.clo

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import app.clo.kit.*
import kotlinx.coroutines.launch

/** Welcome, then three short steps: pieces like yours, campus week, weather. */
@Composable
fun WelcomeScreen(app: AppModel) {
    var step by rememberSaveable { mutableIntStateOf(0) }
    var picked by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var busy by remember { mutableStateOf(false) }
    var signingIn by rememberSaveable { mutableStateOf(false) }
    fun finish() {
        if (!app.adding.isOpen) app.screen = Screen.Today
        app.closet.change { copy(onboarded = true) }
    }
    /** Replaces the starter pieces, so Back then Next doesn't add them twice. */
    fun seed(pieces: List<Sample>) {
        val before = app.closet.data.items
        busy = true
        app.scope.launch {
            val added = if (pieces.isEmpty()) 0 else app.addSamples(pieces)
            busy = false
            if (added == null) { app.toast = Toast(AppModel.NO_SPACE); return@launch }
            app.closet.delete(before)
            if (pieces.isEmpty()) { app.screen = Screen.Closet; app.add() } else app.showToday()
            step = 2
        }
    }
    BackHandler(step > 0) { step-- }
    if (signingIn) SignInSheet(app) { signingIn = false }
    // Someone who came back here from picking pieces has two closets already.
    else ClosetQuestion(app) { finish() }
    AnimatedContent(step, transitionSpec = {
        val way = if (targetState > initialState) 1 else -1
        (slideInHorizontally { it / 4 * way } + fadeIn()) togetherWith (slideOutHorizontally { -it / 4 * way } + fadeOut())
    }) { at ->
        when (at) {
            0 -> Welcome(if (app.cloud.neon != null) ({ signingIn = true }) else null) { step = 1 }
            1 -> {
                val missing = Category.core.filter { c -> Sample.starter.none { it.category == c && it.name in picked } }
                StepFrame(1, "Pick pieces like yours", "Pick a top, a bottom, and shoes for your first outfit. Add your own photos anytime.", { step = 0 }, {
                    FilledButton(missing.firstOrNull()?.let { "Pick ${it.addPhrase} to continue" } ?: "Next", {
                        seed(Sample.starter.filter { it.name in picked })
                    }, enabled = missing.isEmpty() && !busy)
                    TextButton("Skip, I'll add my own", { if (!busy) { picked = emptyList(); seed(emptyList()) } }, Modifier.fillMaxWidth())
                }) {
                    Cabinet(Modifier.fillMaxWidth(), radius = Radius.Sheet) {
                        Column(Modifier.padding(start = 10.dp, end = 10.dp, bottom = 10.dp, top = 20.dp), Arrangement.spacedBy(6.dp)) {
                            for (row in Sample.starter.chunked(3)) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                for (piece in row) StarterPiece(piece, piece.name in picked, Modifier.weight(1f)) { picked = if (it) picked + piece.name else picked - piece.name }
                            }
                        }
                    }
                    CapText(1.3f) {
                        Row(horizontalArrangement = Arrangement.spacedBy(Space.S)) {
                            for (c in Category.core) {
                                val done = c !in missing
                                Row(
                                    Modifier.weight(1f).then(if (done) Modifier.background(CloColor.Beige, CircleShape) else Modifier.dashed(CloColor.Tan, Radius.Chip)).heightIn(min = Height.Chip)
                                        .clearAndSetSemantics { contentDescription = "${c.singular}, ${if (done) "picked" else "still needed"}" },
                                    Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally), Alignment.CenterVertically,
                                ) {
                                    if (done) CloIcon(R.drawable.ic_check, CloColor.Walnut, 16.dp)
                                    CloText(c.singular, CloType.Label.semibold, if (done) CloColor.Walnut else CloColor.Oak, lines = 1)
                                }
                            }
                        }
                    }
                }
            }
            2 -> StepFrame(2, "Your campus week", "Set your dress code for each day. You can change it later in You.", { step = 1 }, { FilledButton("Next", { step = 3 }) }) {
                Box(Modifier.background(CloColor.Beige.copy(alpha = 0.42f), RoundedCornerShape(Radius.Sheet)).padding(14.dp)) { DressCodeEditor(app.closet) }
            }
            else -> StepFrame(3, "Dress for the weather", "CLO uses your approximate location to suggest outfits that fit the forecast.", { step = 2 }, {
                FilledButton("Use my location", rememberLocate(app, ::finish), icon = R.drawable.ic_location)
                OutlineButton("Use Manila", { app.scope.launch { Forecast.refresh(app.context, app.closet) }; finish() })
            }) {
                Column(Modifier.clip(RoundedCornerShape(Radius.Sheet)).background(CloColor.Beige.copy(alpha = 0.42f))) {
                    Image(painterResource(R.drawable.onboarding_rain), null, Modifier.fillMaxWidth().aspectRatio(1.16f), contentScale = ContentScale.Crop)
                    Row(Modifier.padding(Space.L), Arrangement.spacedBy(Space.S), Alignment.CenterVertically) {
                        CloIcon(R.drawable.ic_rain, CloColor.Walnut, 24.dp)
                        CloText("Rain later? Try closed shoes.", CloType.Subheading.medium, CloColor.Walnut)
                    }
                }
            }
        }
    }
}

@Composable
private fun StarterPiece(piece: Sample, selected: Boolean, modifier: Modifier, onChange: (Boolean) -> Unit) = Box(
    modifier.height(114.dp).press(role = Role.Checkbox) { onChange(!selected) }.clip(RoundedCornerShape(Radius.Button))
        .semantics { contentDescription = piece.name; toggleableState = ToggleableState(selected) }
        .background(if (selected) CloColor.Cream.copy(alpha = 0.45f) else Color.Transparent)
        .border(2.5.dp, if (selected) CloColor.Walnut else Color.Transparent, RoundedCornerShape(Radius.Button)),
) {
    Image(painterResource(piece.art), null, Modifier.fillMaxSize().padding(9.dp))
    if (selected) Box(Modifier.align(Alignment.TopEnd).padding(6.dp).size(22.dp).background(CloColor.Walnut, CircleShape), Alignment.Center) { CloIcon(R.drawable.ic_check, CloColor.Cream, 16.dp) }
}

@Composable
private fun Welcome(onSignIn: (() -> Unit)?, onStart: () -> Unit) = BoxWithConstraints(Modifier.fillMaxSize(), Alignment.TopCenter) {
    val screen = maxHeight; val width = min(maxWidth - 36.dp, 420.dp)
    Column(Modifier.widthIn(max = width).fillMaxSize().padding(bottom = 10.dp)) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
            Wordmark(40.dp, 27.sp, Modifier.align(Alignment.CenterHorizontally).padding(vertical = 10.dp))
            Image(
                painterResource(R.drawable.welcome_wardrobe), null, Modifier.fillMaxWidth().height(min(width * 1.25f, screen * 0.58f / LocalDensity.current.fontScale.coerceAtLeast(1f))).clip(RoundedCornerShape(Radius.Sheet)),
                Alignment.TopCenter, ContentScale.Crop,
            )
            ScreenlessTitle("Open your closet.\nKnow what to wear.", "Outfit ideas from clothes you own.", Modifier.padding(horizontal = 6.dp, vertical = 18.dp), CloType.Display)
        }
        FilledButton("Get started", onStart)
        if (onSignIn != null) TextButton("I have an account", onSignIn, Modifier.fillMaxWidth())
    }
}

@Composable
private fun StepFrame(step: Int, title: String, subtitle: String, back: () -> Unit, actions: @Composable () -> Unit, content: @Composable () -> Unit) =
    Box(Modifier.fillMaxSize(), Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 456.dp).fillMaxSize().padding(vertical = 10.dp), Arrangement.spacedBy(Space.M)) {
            Box(Modifier.fillMaxWidth().padding(horizontal = 18.dp), Alignment.Center) {
                RoundIcon(R.drawable.ic_back, "Back", back, Modifier.align(Alignment.CenterStart))
                Wordmark(32.dp, 23.sp)
                CloText("$step of 3", CloType.Caption.medium, CloColor.Walnut, Modifier.align(Alignment.CenterEnd))
            }
            Box(Modifier.padding(horizontal = 18.dp)) { Bar(step / 3f, CloColor.Walnut) }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 18.dp, vertical = 6.dp), Arrangement.spacedBy(Space.L)) {
                ScreenlessTitle(title, subtitle, Modifier.padding(horizontal = 6.dp), CloType.Display)
                content()
            }
            Column(Modifier.padding(horizontal = 18.dp), Arrangement.spacedBy(Space.S)) { actions() }
        }
    }

@Composable
fun ScreenlessTitle(title: String, subtitle: String, modifier: Modifier = Modifier, style: androidx.compose.ui.text.TextStyle = CloType.Heading) =
    Column(modifier, Arrangement.spacedBy(Space.S)) {
        CloText(title, style, CloColor.Walnut, Modifier.semantics { heading() })
        CloText(subtitle, CloType.Button.normal)
    }

@Composable
fun Logo(height: Dp) = Image(painterResource(R.drawable.logo_mark), null, Modifier.height(height))

@Composable
private fun Wordmark(logo: Dp, size: TextUnit, modifier: Modifier = Modifier) =
    CapText(1f) {
        Row(modifier.clearAndSetSemantics {}, Arrangement.spacedBy(Space.M), Alignment.CenterVertically) {
            Logo(logo)
            CloText("CLO", CloType.Title.copy(fontSize = size, fontWeight = FontWeight.Light, letterSpacing = 0.37.em), CloColor.Walnut)
        }
    }
