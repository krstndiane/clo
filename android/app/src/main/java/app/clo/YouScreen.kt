package app.clo

import android.Manifest
import android.app.TimePickerDialog
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.text.format.DateFormat
import android.text.format.DateUtils
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import app.clo.kit.*
import java.time.LocalTime
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.launch

/** Monday first. The number is the place in the stored code, which starts on Sunday. */
private val week = listOf(1 to "Monday", 2 to "Tuesday", 3 to "Wednesday", 4 to "Thursday", 5 to "Friday", 6 to "Saturday", 0 to "Sunday")

private enum class Page { Campus, Morning, Privacy, Blocked }

/** Asks for a rough location if needed, then reads the weather there. `then` runs as soon as they have answered. */
@Composable
fun rememberLocate(app: AppModel, then: () -> Unit = {}): () -> Unit {
    fun read(asked: Boolean = true) { app.scope.launch { Forecast.refresh(app.context, app.closet, askedForLocation = asked) } }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { yes ->
        read(yes)
        if (!yes) app.toast = Toast("Location is off for CLO. Using Manila.")
        then()
    }
    return { if (Forecast.mayLocate(app.context)) { read(); then() } else ask.launch(Manifest.permission.ACCESS_COARSE_LOCATION) }
}

@Composable
fun YouScreen(app: AppModel) {
    var page by rememberSaveable { mutableStateOf<Page?>(null) }
    // Not while leaving for another tab, or Back would close a page nobody sees.
    BackHandler(page != null && app.screen == Screen.You) { page = if (page == Page.Blocked) Page.Privacy else null }
    AnimatedContent(page, transitionSpec = { push(targetState != null) }) { shown -> Settled { when (shown) {
        null -> You(app) { page = it }
        Page.Campus -> SubPage("Campus week", { page = null }) { DressCodeEditor(app.closet) }
        Page.Morning -> SubPage("Morning outfit", { page = null }) {
            MorningSettings(app)
            Spacer(Modifier.height(Space.S))
            CloText("On your home screen", CloType.Subheading, CloColor.Walnut)
            val widgets = AppWidgetManager.getInstance(app.context)
            if (widgets.isRequestPinAppWidgetSupported) OutlineButton("Add the widget", { widgets.requestPinAppWidget(ComponentName(app.context, OutfitWidget::class.java), null, null) })
            else CloText("Touch and hold an empty spot, tap Widgets, and look for CLO.", CloType.Body)
        }
        Page.Privacy -> SubPage(if (app.cloud.isSignedIn) "Account and privacy" else "Privacy and data", { page = null }) {
            Account(app)
            if (app.feed?.isIn == true) OutlineButton("Blocked people", { page = Page.Blocked })
            Privacy(app)
        }
        Page.Blocked -> SubPage("Blocked people", { page = Page.Privacy }) { app.feed?.let { BlockedPeople(it) } }
    } } }
}

@Composable
private fun SubPage(title: String, onBack: () -> Unit, content: @Composable () -> Unit) = Column(Modifier.fillMaxSize().padding(horizontal = Space.Screen).padding(top = Space.S)) {
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(Space.M), Alignment.CenterVertically) {
        RoundIcon(R.drawable.ic_back, "Back", onBack)
        ScreenHeader(title, Modifier.weight(1f))
    }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(vertical = Space.L), Arrangement.spacedBy(14.dp)) { content() }
}

@Composable
private fun You(app: AppModel, onOpen: (Page) -> Unit) {
    val data = app.closet.data; val items = data.items
    var open by remember { mutableStateOf<Item?>(null) }
    var recap by rememberSaveable { mutableStateOf<YearMonth?>(null) }
    val cloud = app.cloud; val hasAccounts = cloud.neon != null
    var signingIn by rememberSaveable { mutableStateOf(false) }
    // Longest since worn first. Only pieces rested for two weeks, or never worn.
    val waiting = items.filter { (it.lastWorn ?: 0) < System.currentTimeMillis() - 14 * 86_400_000L }.sortedBy { it.lastWorn ?: 0 }.take(3)
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(start = Space.Screen, end = Space.Screen, top = Space.S, bottom = Space.Screen),
        Arrangement.spacedBy(Space.M),
    ) {
        ScreenHeader("You", subtitle = app.cloud.user?.email ?: if (hasAccounts) "Sign in to back up your closet" else "Your closet lives on this phone") {
            if (hasAccounts && !app.cloud.isSignedIn) PillButton("Sign in", { signingIn = true }, dark = true)
        }
        RecapRows(app) { recap = it }
        if (waiting.isNotEmpty()) Card("Waiting for a turn", if (waiting.all { it.lastWorn == null }) "Not worn yet" else "Not worn lately") {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (i in 0 until 3) Box(Modifier.weight(1f).height(112.dp)) {
                    waiting.getOrNull(i)?.let { p ->
                        Cabinet(Modifier.fillMaxSize().press { open = p }.semantics { contentDescription = p.name }, radius = Radius.Card) {
                            Garment(p, Modifier.fillMaxSize().padding(start = 10.dp, end = 10.dp, top = 17.dp, bottom = 10.dp), small = true)
                        }
                    }
                }
            }
        }
        Card("Campus week", "Edit", Modifier.press(sink = ROW) { onOpen(Page.Campus) }) {
            CapText(1.2f) {
                Row(horizontalArrangement = Arrangement.spacedBy(Space.Xs)) {
                    for ((i, name) in week) {
                        val code = DressCode.at(i, data.codes); val color = if (code == DressCode.Uniform) CloColor.Cream else CloColor.Ink
                        Column(
                            Modifier.weight(1f).heightIn(min = 46.dp).background(
                                when (code) { DressCode.Uniform -> CloColor.Walnut; DressCode.Campus -> CloColor.Tan.copy(alpha = 0.45f); DressCode.Free -> CloColor.Cream }, RoundedCornerShape(Radius.Small),
                            ).clearAndSetSemantics { contentDescription = "$name, ${code.title}" },
                            Arrangement.Center, Alignment.CenterHorizontally,
                        ) {
                            CloText(name.take(3), CloType.Small.semibold, color, lines = 1)
                            CloText(code.short, CloType.Small, color, Modifier.padding(horizontal = 1.dp), lines = 1, shrink = 0.6f)
                        }
                    }
                }
            }
        }
        Column(Modifier.clip(RoundedCornerShape(Radius.Cabinet)).background(CloColor.Beige.copy(alpha = 0.6f)).padding(horizontal = Space.L)) {
            SettingRow("Morning outfit", if (data.morning.on) clock(data.morning.minutes) else "Off") { onOpen(Page.Morning) }
            Line()
            val locate = rememberLocate(app)
            Menu(weatherModes(app) + MenuItem("Use my location", R.drawable.ic_location, onClick = locate), Modifier.fillMaxWidth()) { tap ->
                val place = data.sky.live?.place.takeIf { data.sky.mode == WeatherMode.Auto }
                SettingRow("Weather", listOfNotNull(data.sky.mode.title, place).joinToString(", "), tap)
            }
            Line()
            SettingRow("Pieces", "${items.size} of ${Data.FREE_LIMIT}", null)
            Line()
            if (hasAccounts) {
                SettingRow("Backup", when {
                    cloud.isBackingUp -> "Backing up…"
                    !cloud.isSignedIn -> "Off"
                    cloud.question != null -> "Choose a closet"
                    else -> cloud.lastBackup?.let { if (System.currentTimeMillis() - it < 60_000) "Just now" else DateUtils.getRelativeTimeSpanString(it, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS).toString() } ?: "Back up now"
                }) {
                    if (!cloud.isSignedIn) signingIn = true
                    else app.scope.launch { app.tell { if (cloud.connect() > 0) BACK else SAVED }; cloud.listen() }
                }
                Line()
            }
            SettingRow(if (cloud.isSignedIn) "Account and privacy" else "Privacy and data", "") { onOpen(Page.Privacy) }
        }
    }
    open?.let { ItemSheet(app, it.id) { open = null } }
    recap?.let { RecapSheet(app, it) { recap = null } }
    if (signingIn) SignInSheet(app) { signingIn = false }
    else if (open == null && recap == null && app.screen == Screen.You) ClosetQuestion(app)
}

@Composable
private fun Card(title: String, detail: String, modifier: Modifier = Modifier, content: @Composable () -> Unit) = Column(
    modifier.fillMaxWidth().background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Cabinet)).padding(14.dp), Arrangement.spacedBy(10.dp),
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        CloText(title, CloType.Button, modifier = Modifier.weight(1f))
        CloText(detail, CloType.Caption.medium, CloColor.Oak)
    }
    content()
}

@Composable
private fun SettingRow(title: String, value: String, onClick: (() -> Unit)?) = Row(
    (if (onClick != null) Modifier.press(sink = ROW, onClick = onClick) else Modifier).fillMaxWidth().heightIn(min = 50.dp).padding(vertical = Space.Xs).semantics(mergeDescendants = true) {},
    Arrangement.spacedBy(Space.S), Alignment.CenterVertically,
) {
    CloText(title, CloType.Body.medium)
    CloText(value, CloType.Label.normal.copy(textAlign = TextAlign.End), CloColor.Oak, Modifier.weight(1f))
    if (onClick != null) CloIcon(R.drawable.ic_forward, CloColor.Oak, 16.dp)
}

/** "6:30 AM", or "06:30" on a phone set to 24 hours. */
@Composable
private fun clock(minutes: Int): String =
    LocalTime.of(minutes / 60, minutes % 60).format(DateTimeFormatter.ofPattern(if (DateFormat.is24HourFormat(LocalContext.current)) "HH:mm" else "h:mm a", Locale.ENGLISH))

/** Seven rows, Monday first, plus two quick presets. */
@Composable
fun DressCodeEditor(closet: Closet) = Column {
    val codes = closet.data.codes
    fun set(edit: String.() -> String) = closet.change { copy(codes = this.codes.edit()) }
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(bottom = Space.S), Arrangement.spacedBy(Space.S)) {
        Chip("Mon–Fri campus rules", false, { set { (1..5).fold(this) { raw, i -> DressCode.set(DressCode.Campus, i, raw) } } })
        Chip("All free dress", false, { set { DressCode.STANDARD } })
    }
    for ((i, name) in week) {
        val code = DressCode.at(i, codes)
        Menu(DressCode.entries.map { c -> MenuItem(c.title, selected = c == code) { set { DressCode.set(c, i, this) } } }, Modifier.fillMaxWidth()) { open ->
            Row(
                Modifier.fillMaxWidth().press(label = "Change", sink = ROW, onClick = open).heightIn(min = 50.dp),
                Arrangement.spacedBy(Space.Xs), Alignment.CenterVertically,
            ) {
                CloText(name, CloType.Button.normal, modifier = Modifier.weight(1f))
                CloText(code.title, CloType.Body.medium, if (code == DressCode.Free) CloColor.Oak else CloColor.Walnut)
                CloIcon(R.drawable.ic_up_down, if (code == DressCode.Free) CloColor.Oak else CloColor.Walnut, 16.dp)
            }
        }
        Line(0.5f)
    }
    CloText("${DressCode.Campus.title}: ${DressCode.CAMPUS_DETAIL}", CloType.Caption, CloColor.Oak, Modifier.padding(top = 10.dp))
}

@Composable
private fun Privacy(app: AppModel) {
    var wiping by remember { mutableStateOf(false) }
    Column(Modifier.clip(RoundedCornerShape(Radius.Cabinet)).background(CloColor.Beige.copy(alpha = 0.6f)).padding(horizontal = Space.M)) {
        TextButton("Add the sample pieces", {
            app.scope.launch {
                val added = app.addSamples(Sample.pieces)
                app.toast = Toast(if (added == null) AppModel.NO_SPACE else if (added == 0) "Your closet is full." else "${count(added, "piece")} added.")
            }
        }, Modifier.heightIn(min = 54.dp))
        Line()
        TextButton("Delete everything on this phone", { wiping = true }, Modifier.heightIn(min = 54.dp), CloColor.Danger)
    }
    CloText("Photos stay on this phone unless you sign in to back them up. You can delete them anytime.\n\nLive weather comes from Open-Meteo. CLO sends only a rough location, or Manila if location is off.", CloType.Caption, CloColor.Oak)
    if (wiping) Confirm("Delete all clothes, looks and plans on this phone?", if (app.cloud.isSafe) "You'll be signed out. Your account keeps its backup, so you can sign in to bring it back." else if (app.cloud.isSignedIn) "Not everything here is backed up. What isn't will be gone for good." else "This can't be undone.", "Delete everything", { app.wipe() }) { wiping = false }
}

// Morning outfit

/** The switch, the time and a preview. Used in You and in the first ask. */
@Composable
fun MorningSettings(app: AppModel) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    val context = LocalContext.current; val closet = app.closet; val prefs = closet.data.morning
    var allowed by remember { mutableStateOf(Morning.allowed(context)) }
    var blocked by remember { mutableStateOf(false) }
    // Back from the system's settings, maybe with notifications changed.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { allowed = Morning.allowed(context); if (allowed) blocked = false }
    fun turn(on: Boolean) = closet.change { copy(morning = morning.copy(on = on)) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { yes -> allowed = yes; blocked = !yes; turn(yes) }

    val now = LocalTime.now().let { it.hour * 60 + it.minute }
    val next = app.week.find { !it.uniform && !it.worn && it.isOutfit && (it.date > app.today || prefs.minutes > now) } ?: app.week.find { it.isOutfit }
    if (next != null) Row(
        Modifier.fillMaxWidth().background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Cabinet)).padding(Space.M)
            .clearAndSetSemantics { contentDescription = "Preview: ${next.reason} ${next.names}" },
        Arrangement.spacedBy(Space.M), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(40.dp).background(CloColor.Cream, RoundedCornerShape(Radius.Small)), Alignment.Center) { Logo(26.dp) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(Space.Xxs)) {
            CloText(next.reason, CloType.Body.semibold, lines = 2)
            CloText(next.names, CloType.Label.normal, lines = 2)
        }
        Cabinet(Modifier.size(48.dp, 56.dp), radius = Radius.Small) { MiniLook(closet.data.items.pick(next.outfit.values.toList()), Modifier.fillMaxSize()) }
    }
    val on = prefs.on && allowed
    Column(Modifier.background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Cabinet)).padding(horizontal = Space.L)) {
        Toggle("Send my outfit", on, { wanted ->
            if (!wanted || allowed) turn(wanted)
            else if (Build.VERSION.SDK_INT >= 33) ask.launch(Manifest.permission.POST_NOTIFICATIONS) else blocked = true
        })
        if (on) {
            Line()
            Row(
                Modifier.fillMaxWidth().press(label = "Change", sink = ROW) {
                    TimePickerDialog(context, { _, h, m -> closet.change { copy(morning = morning.copy(minutes = h * 60 + m)) } }, prefs.minutes / 60, prefs.minutes % 60, DateFormat.is24HourFormat(context)).show()
                }.heightIn(min = 54.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                CloText("Time", CloType.Body.medium, modifier = Modifier.weight(1f))
                CloText(clock(prefs.minutes), CloType.Body.semibold, CloColor.Walnut)
            }
        }
    }
    if (blocked || prefs.on && !allowed) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.S)) {
        CloText("Notifications are off for CLO.", CloType.Label.normal, modifier = Modifier.weight(1f))
        PillButton("Open Settings", { context.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)) })
    }
    CloText("Tap Wearing it on the reminder to log the outfit.\n\nUniform days stay quiet. If you stop opening CLO, the reminders stop after a week.", CloType.Caption, CloColor.Oak)
}

/** Asked once, after the first outfit is worn. */
@Composable
fun MorningAsk(app: AppModel, onClose: () -> Unit) = Sheet("Wake up to your outfit", onClose, full = false) { close ->
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.Screen), Arrangement.spacedBy(Space.L)) {
        ScreenlessTitle("Wake up to your outfit", "CLO can send tomorrow's outfit before you get up.")
        MorningSettings(app)
        OutlineButton(if (app.closet.data.morning.on) "Done" else "Not now", close)
    }
}
