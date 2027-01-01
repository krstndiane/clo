package app.clo

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.PagerDefaults
import androidx.compose.foundation.pager.PagerSnapDistance
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.clo.kit.*
import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** One day's rack: what shows, what is held, and what the dress code allows. */
private class Rack(val outfit: Worn, val choice: Choice, val choices: List<Item>, val onlyBlocked: Boolean = false) {
    val ids: Outfit = outfit.mapValues { it.value.id }
    fun options(c: Category): List<Item> {
        val mine = choices.filter { it.category == c }
        val current = outfit[c]
        return if (current == null || mine.any { it.id == current.id }) mine else listOf(current) + mine
    }
}

@Composable
fun TodayScreen(app: AppModel) {
    val closet = app.closet; val data = closet.data; val items = data.items
    val today = app.today; val selected = app.rackDay; val isToday = selected == today
    // Changes to a later day that aren't planned yet. Null shows the plan, or CLO's idea.
    var draft by remember(selected) { mutableStateOf<Choice?>(null) }
    var draftShuffle by remember(selected) { mutableIntStateOf(0) }
    /** The piece the person swiped to last. Changing the shoes holds CLO's top too, so the choice alone can't tell. */
    var swiped by remember(selected) { mutableStateOf<String?>(null) }
    var anyway by remember(selected) { mutableStateOf(false) }
    var planning by remember { mutableStateOf(false) }
    var ask by remember { mutableStateOf(false) }
    var askNext by remember { mutableStateOf(false) }
    /** Goes up with every outfit put on, and the clothes swing. */
    var worn by remember { mutableIntStateOf(0) }
    val touch = LocalHapticFeedback.current
    val news = remember(data.wears, data.items, data.recapSeen, today) { Recap.fresh(data, today) }
    var recap by rememberSaveable { mutableStateOf<YearMonth?>(null) }

    // Yesterday or the day before, to log what was worn.
    val isPast = selected < today; val isYesterday = selected == today.minusDays(1)
    val logged = if (isPast) data.wears.filter { it.day == selected } else emptyList()
    // What was worn was worn, whatever the rules said.
    val code = DressCode.of(selected, data.codes).let { if (anyway || isPast && it == DressCode.Campus) DressCode.Free else it }
    val plan = data.plans.find { it.day == selected }
    val showsPlan = selected > today && draft == null && plan != null
    val weather = data.sky.on(selected)

    fun rackFor(wanted: Choice?, shuffle: Int): Rack {
        val choices = Stylist.allowed(items, code)
        if (showsPlan && wanted == null && code != DressCode.Uniform) {
            val planned = plan!!.pieces(items)
            if (planned.isNotEmpty()) {
                // Shown as planned even if the dress code will skip a piece. The caption says so.
                val c = Choice.wearing(planned)
                return Rack(Stylist.pick(items, weather, c, date = selected, today = today, taste = data.taste).outfit, c, choices)
            }
        }
        // A later day shows what the reminder will say, until it is changed here.
        val idea = if (isPast) plan?.pieces(items)?.let(::held) else if (isToday || draft != null || !data.morning.promised) null else app.week.find { it.date == selected }?.let { Choice.showing(it.outfit) }
        val choice = (wanted ?: if (isToday) data.choice else draft ?: idea ?: Choice()).only(choices)
        val r = Stylist.pick(items, weather, choice, shuffle, selected, today, code, data.taste)
        return Rack(r.outfit, choice, choices, r.onlyBlocked)
    }

    val shuffles = if (isToday) data.shuffles else draftShuffle
    val rack = remember(data, app.week, selected, today, draft, draftShuffle, anyway) { rackFor(null, shuffles) }
    val outfit = rack.outfit

    fun settle(c: Choice) { if (isToday) closet.change { copy(choice = c) } else draft = c }
    /** Holds what is showing first, or matching colours to the new piece would move the other rows. */
    fun change(edit: Choice.() -> Choice) = settle(rack.choice.show(rack.ids).edit())
    fun remember() { if (isToday) app.history += rack.ids to rack.choice.without }

    fun shuffle() {
        val c = (if (showsPlan) Choice() else rack.choice).shuffle()
        swiped = null
        var n = shuffles
        // Skips shuffles that would land on the outfit already showing.
        for (i in 0 until 4) { n++; if (rackFor(c, n).ids != rack.ids) break }
        remember()
        touch.performHapticFeedback(HapticFeedbackType.ContextClick)
        if (isToday) closet.change { copy(choice = c, shuffles = n) } else { draft = c; draftShuffle = n }
    }

    fun choose(item: Item) {
        if (rack.ids[item.category] == item.id) return
        remember()
        if (item.category == Category.Top || item.category == Category.Dress) swiped = item.id
        change { pick(item.category, item.id) }
    }

    fun leaveOut(c: Category) {
        if (c !in outfit) return
        remember()
        change { this.leaveOut(c) }
    }

    /** Between a dress and a top with a bottom. Says so when that lets go of something kept. */
    fun switchDress() {
        val toDress = Category.Dress !in outfit
        val separates = listOf(Category.Top, Category.Bottom); val dress = listOf(Category.Dress)
        val gone = if (toDress) separates else dress; val wanted = if (toDress) dress else separates
        val next = Stylist.pick(rack.choices.filter { it.category !in gone }, weather, date = selected, today = today, taste = data.taste).outfit
        if (wanted.none { it in next }) return
        val before = rack.choice
        val released = gone.firstNotNullOfOrNull { c -> items.find { it.id == before.kept[c] } }
        remember()
        change { wanted.fold(this) { c, w -> next[w]?.let { c.pick(w, it.id) } ?: c } }
        if (isToday && released != null) app.toast = Toast("Let go of the ${released.name.lowerFirst}.") {
            app.history.removeLastOrNull()
            settle(before)
        }
    }

    fun skip(a: Item, b: Item) {
        val before = rack.choice; val planned = draft; val pair = Pair.of(a.id, b.id)
        closet.change { copy(clashes = clashes + pair) }
        // Let go of one of the two: the one that isn't kept, else the later one.
        change { drop(if (a.category !in kept && b.category in kept) a.category else b.category, listOf(a.category, b.category)) }
        app.toast = Toast("CLO will skip that pair.") {
            closet.change { copy(clashes = clashes - pair) }
            if (isToday) settle(before) else draft = planned
        }
    }

    fun wear() {
        // Midnight passed with Today open: this is yesterday's outfit.
        if (LocalDate.now() != today) return app.rollDay()
        val before = closet.data; val ids = Category.entries.mapNotNull { outfit[it]?.id }
        closet.change { wearing(ids, weather?.rainText != null) }
        val after = closet.data
        touch.performHapticFeedback(HapticFeedbackType.Confirm)
        worn++
        // Waits for the toast, so its Undo isn't covered.
        askNext = !data.morning.asked && !data.morning.on
        app.toast = Toast("Have a good day.") {
            askNext = false
            closet.change { unwearing(before, after) }
        }
    }

    val dayName = if (isYesterday) "yesterday" else selected.format("EEEE")

    fun log() {
        val before = closet.data; val pieces = Category.entries.mapNotNull { outfit[it] }
        // Undo comes back to the same outfit.
        draft = held(pieces)
        closet.change { wearing(pieces.map { it.id }, weather?.rainText != null, selected.noon) }
        val after = closet.data
        touch.performHapticFeedback(HapticFeedbackType.Confirm)
        app.toast = Toast("Logged for $dayName.") { closet.change { unwearing(before, after) } }
    }

    fun unlog(wear: Wear) {
        val pieces = items.pick(wear.itemIDs)
        // Stays on the rack: more often one piece was wrong than all of it.
        if (pieces.isNotEmpty()) draft = held(pieces)
        touch.performHapticFeedback(HapticFeedbackType.ToggleOff)
        closet.change { without(wear) }
        app.toast = Toast("Removed from $dayName.", undo = if (pieces.isEmpty()) null else ({ closet.change { wearing(wear.itemIDs, wear.rained, wear.day.noon) } }))
    }

    fun toggleSave() {
        val ids = Category.entries.mapNotNull { rack.ids[it] }
        val existing = data.looks.find { it.itemIDs.toSet() == ids.toSet() }
        touch.performHapticFeedback(if (existing != null) HapticFeedbackType.ToggleOff else HapticFeedbackType.ToggleOn)
        closet.change { copy(looks = if (existing != null) looks - existing else looks + Look(ids)) }
        // A saved look nudges the order Shuffle walks, which would swap the outfit just saved.
        change { this }
        app.toast = Toast(if (existing != null) "Removed from looks." else "Saved to Looks in your closet.")
    }

    LaunchedEffect(app.toast) {
        if (app.toast == null && askNext && app.screen == Screen.Today) {
            askNext = false
            closet.change { copy(morning = morning.copy(asked = true)) }
            ask = true
        }
    }

    val pieces = Category.entries.mapNotNull { outfit[it] }
    val headline = when {
        logged.size > 1 -> "You wore this, and ${logged.size - 1} more."
        logged.isNotEmpty() -> "You wore this."
        code == DressCode.Uniform -> if (isPast) "Nothing to log." else "Nothing to pick. Enjoy the easy morning."
        pieces.isEmpty() && code == DressCode.Campus && items.isNotEmpty() -> "Nothing in your closet is OK for campus yet."
        pieces.isEmpty() -> "Add a top, a bottom and shoes for your first outfit."
        isPast -> "What did you wear?" + if (canShuffle(rack, false)) " Swipe until it matches." else ""
        showsPlan -> pieces.find { p -> rack.choices.none { it.id == p.id } }?.let { "Campus rules: check the ${it.name.lowerFirst}." } ?: ("Planned for ${selected.format("EEEE")}." + (weather?.let { " ${it.rainText ?: it.feelsText}." } ?: ""))
        else -> {
            val picked = swiped != null && swiped == (outfit[Category.Dress] ?: outfit[Category.Top])?.id
            Stylist.reason(outfit, weather, today, code, rack.onlyBlocked, rack.choices, picked, onScreen = true)
        }
    }

    RackColumn(
        top = {
            Column(verticalArrangement = Arrangement.spacedBy(Space.M)) {
                Header(app, code, weather, isToday, headline) { planning = true }
                news?.takeIf { isToday }?.let { n -> RecapNews(n, { recap = n.month }) { closet.change { copy(recapSeen = n.month.toString()) } } }
            }
        },
        rack = {
            Cabinet(Modifier.fillMaxSize()) {
                if (logged.isNotEmpty()) items.pick(logged.last().itemIDs).let { pieces ->
                    if (pieces.isNotEmpty()) MiniLook(pieces, Modifier.fillMaxSize().padding(Space.Xl))
                    else CloText("These clothes were deleted.", CloType.Body, CloColor.Walnut, Modifier.align(Alignment.Center).background(CloColor.Cream, CircleShape).padding(14.dp))
                } else if (code == DressCode.Uniform) UniformDay(isPast) { anyway = true }
                else Rows(rack, isToday, worn, ::choose, { c -> rack.ids[c]?.let { id -> change { if (c in kept) release(c) else keep(c, id) } } }, app::add)
            }
        },
        bottom = {
            if (logged.isNotEmpty()) Column(Modifier.padding(top = Space.M), Arrangement.spacedBy(Space.M)) {
                val entry = logged.last()
                CloText(names(items.pick(entry.itemIDs)), CloType.Label.normal, CloColor.Oak)
                OutlineButton("Remove", { unlog(entry) })
            } else if (code != DressCode.Uniform) Column(Modifier.padding(top = Space.M), Arrangement.spacedBy(Space.M)) {
                // Bags are left out: nobody skips an outfit over a tote.
                val worn = if (isPast) emptyList() else pieces.filter { it.category != Category.Bag }
                val pairs = worn.flatMapIndexed { i, a -> worn.drop(i + 1).map { a to it } }
                val skips = listOf(MenuItem("Skip a pair from now on")) + pairs.map { (a, b) -> MenuItem("${a.name} + ${b.name.lowerFirst}") { skip(a, b) } }
                Strip(
                    outfit, rack.choices, ::switchDress, ::choose, ::leaveOut, if (pairs.isEmpty()) emptyList() else skips, isToday && app.history.isNotEmpty(),
                ) { app.history.removeLastOrNull()?.let { (ids, without) -> settle(data.choice.restore(ids, without)) } }
                if (pieces.isEmpty()) FilledButton(if (items.isEmpty()) "Add your first piece" else "Add pieces", { app.add() })
                else Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    // The icon alone when the word doesn't fit.
                    val narrow = (LocalConfiguration.current.screenWidthDp - if (isToday) 112 else 50) * 0.4f < 54 + 39 * LocalDensity.current.fontScale
                    OutlineButton(if (narrow) "" else "Shuffle", ::shuffle, Modifier.weight(0.4f).semantics { if (narrow) contentDescription = "Shuffle" }, icon = R.drawable.ic_shuffle, enabled = canShuffle(rack, isToday))
                    val main = Modifier.weight(0.6f)
                    when {
                        isPast -> FilledButton("I wore this", ::log, main)
                        isToday && data.wore(rack.ids.values, today) -> FilledButton("Worn today", {}, main, icon = R.drawable.ic_check, enabled = false)
                        isToday -> FilledButton("Wear this", ::wear, main)
                        showsPlan -> FilledButton("Clear plan", {
                            closet.change { copy(plans = plans.filter { it.day != selected }) }
                            app.toast = Toast("Plan cleared.")
                        }, main)
                        else -> FilledButton("Plan this", {
                            closet.change { copy(plans = plans.filter { it.day != selected } + Plan(selected, Category.entries.mapNotNull { rack.ids[it] })) }
                            draft = null
                            app.toast = Toast("Planned for ${selected.format("EEEE")}.")
                        }, main)
                    }
                    if (isToday) SaveButton(data.looks.any { it.itemIDs.toSet() == rack.ids.values.toSet() }, ::toggleSave)
                }
            }
        },
    )
    if (planning) WeekPlanner(app, if (isToday) outfit else emptyMap()) { planning = false }
    if (ask) MorningAsk(app) { ask = false }
    recap?.let { RecapSheet(app, it) { recap = null } }
}

/** These pieces with nothing added, all free to shuffle. */
private fun held(pieces: List<Item>): Choice {
    val ids = pieces.reversed().associate { it.category to it.id }
    return Choice().restore(ids, Category.extras.filter { it !in ids }.toSet())
}

/** Something not kept has another piece to change to. */
private fun canShuffle(rack: Rack, isToday: Boolean): Boolean {
    val kept = if (isToday) rack.choice.kept else emptyMap()
    fun many(c: Category) = c !in kept && rack.choices.count { it.category == c } > 1
    if (many(Category.Shoes)) return true
    if (Category.Dress in kept) return false
    val separates = many(Category.Top) || many(Category.Bottom)
    if (Category.Top in kept || Category.Bottom in kept) return separates
    fun has(c: Category) = rack.choices.any { it.category == c }
    return separates || many(Category.Dress) || has(Category.Top) && has(Category.Bottom) && has(Category.Dress)
}

/** The rack takes the height that is left. On a small phone with large text it keeps a useful size and the screen scrolls. */
@Composable
private fun RackColumn(top: @Composable () -> Unit, rack: @Composable () -> Unit, bottom: @Composable () -> Unit) = BoxWithConstraints(Modifier.fillMaxSize()) {
    val screen = constraints.maxHeight
    Layout(
        { Box { top() }; Box { rack() }; Box { bottom() } },
        Modifier.verticalScroll(rememberScrollState()).padding(start = Space.Screen, end = Space.Screen, top = Space.S, bottom = Space.M),
    ) { m, c ->
        val gap = Space.M.roundToPx(); val pad = (Space.S + Space.M).roundToPx()
        val a = m[0].measure(c.copy(minHeight = 0)); val z = m[2].measure(c.copy(minHeight = 0))
        val r = m[1].measure(c.copy(minHeight = 0).let { it.copy(maxHeight = max((if (fontScale > 1.2f) 300 else 220).dp.roundToPx(), screen - pad - gap - a.height - z.height)) }.let { it.copy(minHeight = it.maxHeight) })
        layout(c.maxWidth, a.height + gap + r.height + z.height) {
            a.place(0, 0); r.place(0, a.height + gap); z.place(0, a.height + gap + r.height)
        }
    }
}

@Composable
private fun Header(app: AppModel, code: DressCode, weather: Weather?, isToday: Boolean, headline: String, onPlan: () -> Unit) {
    val day = app.rackDay
    val isPast = day < app.today; val yesterday = day == app.today.minusDays(1); val large = LocalDensity.current.fontScale > 1.2f
    Column(verticalArrangement = Arrangement.spacedBy(Space.Xxs)) {
        // Short, but a tap just outside still counts.
        Row(Modifier.fillMaxWidth().heightIn(min = 28.dp), Arrangement.spacedBy(Space.S), Alignment.CenterVertically) {
            if (!isToday) Row(
                Modifier.press { app.rackDay = app.today }.background(CloColor.Beige, CircleShape).clearAndSetSemantics { contentDescription = "Back to today" }
                    .heightIn(min = 28.dp).padding(start = Space.S, end = Space.M),
                Arrangement.spacedBy(Space.Xs), Alignment.CenterVertically,
            ) {
                CloIcon(R.drawable.ic_back, CloColor.Walnut, 14.dp)
                CloText("Today", CloType.Caption.semibold, CloColor.Walnut, lines = 1)
            }
            Row(
                (if (isToday) Modifier.weight(1f).press(label = "Open your week", sink = ROW, onClick = onPlan) else Modifier.weight(1f)).clearAndSetSemantics {
                    contentDescription = (if (isToday) "Today, " else "") + day.format("EEEE, MMMM d") + if (isPast) "" else ", ${code.title}"
                }.heightIn(min = 28.dp),
                Arrangement.spacedBy(5.dp), Alignment.CenterVertically,
            ) {
                val date = if (yesterday) "Yesterday, ${day.format("MMM d")}" else day.format(if (isToday) "EEEE, MMM d" else "EEE, MMM d")
                CloText(date + if (isPast) "" else " · ${code.title}", CloType.Label, CloColor.Oak, Modifier.weight(1f, fill = false), lines = if (large) 2 else 1, shrink = 0.7f)
                if (isToday) CloIcon(R.drawable.ic_forward, CloColor.Oak, 14.dp)
            }
            if (!isPast) WeatherChip(app, day, weather)
        }
        // Two lines tall even when one is enough, so the rack doesn't resize with every shuffle.
        Box(Modifier.heightIn(min = with(LocalDensity.current) { if (large) 0.dp else 62.sp.toDp() })) {
            AnimatedContent(headline, transitionSpec = { words() }) {
                CloText(it, CloType.Heading.copy(fontSize = 24.sp), CloColor.Walnut, Modifier.fillMaxWidth().semantics { heading() }, lines = if (large) 4 else 2, shrink = 0.8f)
            }
        }
    }
}

/** Alone beside "Wear this", so the bookmark has to say it all. */
@Composable
private fun SaveButton(saved: Boolean, onClick: () -> Unit) = Box(
    Modifier.size(Height.Button).press(onClick = onClick).border(1.5.dp, CloColor.Tan, RoundedCornerShape(Radius.Button))
        .semantics { contentDescription = if (saved) "Remove from looks" else "Save this look" },
    Alignment.Center,
) {
    AnimatedContent(saved, transitionSpec = { scaleIn(spring(0.4f, 600f), 0.4f) + fadeIn() togetherWith fadeOut(tween(80)) }) {
        CloIcon(if (it) R.drawable.ic_saved_fill else R.drawable.ic_saved, CloColor.Walnut, 22.dp)
    }
}

@Composable
private fun UniformDay(isPast: Boolean, onAnyway: () -> Unit) = Box(Modifier.fillMaxSize().padding(Space.Xl), Alignment.Center) {
    Column(
        Modifier.background(CloColor.Cream, RoundedCornerShape(Radius.Sheet)).padding(Space.Xl),
        Arrangement.spacedBy(Space.S), Alignment.CenterHorizontally,
    ) {
        CloText("Uniform day", CloType.Heading, CloColor.Walnut)
        PillButton(if (isPast) "I wore something else" else "Pick an outfit anyway", onAnyway, Modifier.padding(top = Space.Xs))
    }
}

/** A dress takes the space of a top and a bottom, so shoes stay put. */
@Composable
private fun Rows(rack: Rack, canKeep: Boolean, worn: Int, onPick: (Item) -> Unit, onKeep: (Category) -> Unit, onAdd: (Category) -> Unit) =
    AnimatedContent(Category.Dress in rack.outfit, transitionSpec = { fadeIn() togetherWith fadeOut() }) { dress ->
        Column(Modifier.fillMaxSize()) {
            val rows = if (dress) listOf(Category.Dress to 0.805f, Category.Shoes to 0.195f)
            else listOf(Category.Top to 0.42f, Category.Bottom to 0.385f, Category.Shoes to 0.195f)
            for ((c, share) in rows) key(c) {
                RackRow(c, rack.options(c), rack.outfit[c], if (canKeep) c in rack.choice.kept else null, worn, onPick, { onKeep(c) }, { onAdd(c) }, Modifier.weight(share).fillMaxWidth())
            }
        }
    }

/** One swipeable row of the open closet. The centred piece is the one you wear. */
@Composable
private fun RackRow(
    category: Category, options: List<Item>, current: Item?,
    /** Null hides the Keep button. */
    kept: Boolean?, worn: Int, onPick: (Item) -> Unit, onKeep: () -> Unit, onAdd: () -> Unit, modifier: Modifier,
) = BoxWithConstraints(modifier) {
    val slot = maxWidth * 0.58f; val height = maxHeight; val margin = (maxWidth - slot) / 2
    val hangs = category.hangs; val railTop = if (category == Category.Bottom) 6.dp else 18.dp
    if (hangs) Rail(Modifier.padding(top = railTop)) else Shelf()
    if (options.isEmpty()) {
        AddSlot("Add ${category.addPhrase}", onAdd, Modifier.align(Alignment.TopCenter).padding(top = if (hangs) railTop + 18.dp else 20.dp, bottom = 12.dp).width(slot).fillMaxHeight())
    } else {
        val swing = remember { Animatable(0f) }; val before = remember { worn }
        LaunchedEffect(worn) {
            if (worn == before || !hangs) return@LaunchedEffect
            // Pushed once, then left to hang still. Each row a little after the one above.
            delay(category.ordinal * 60L)
            swing.animateTo(0f, spring(0.16f, 130f), 95f)
        }
        Carousel(category, options, current, slot, margin, onPick) { item ->
            Box(Modifier.graphicsLayer { rotationZ = swing.value; transformOrigin = TransformOrigin(0.5f, 0f) }.size(slot, height).padding(start = 6.dp, end = 6.dp, top = if (hangs) railTop - 3.dp else 20.dp, bottom = 8.dp)) {
                if (hangs) Hanger(Modifier.align(Alignment.TopCenter).size(92.dp, 36.dp))
                Garment(item, Modifier.fillMaxSize().padding(top = if (hangs) 23.dp else 0.dp), biasY = if (hangs) -1f else 1f)
            }
        }
    }
    if (kept != null && current != null) CapText(1.4f) {
        val touch = LocalHapticFeedback.current
        val color = if (kept) CloColor.Cream else CloColor.Walnut
        Box(
            Modifier.align(Alignment.BottomEnd).padding(end = 10.dp)
                .press(sink = 0.88f) { touch.performHapticFeedback(if (kept) HapticFeedbackType.ToggleOff else HapticFeedbackType.ToggleOn); onKeep() }
                .clearAndSetSemantics { contentDescription = "Keep ${current.name.lowerFirst}"; selected = kept }
                .heightIn(min = 48.dp),
            Alignment.Center,
        ) {
            Row(
                Modifier.background(animateColorAsState(if (kept) CloColor.Walnut else CloColor.Cream).value, CircleShape).heightIn(min = 30.dp).padding(horizontal = 10.dp),
                Arrangement.spacedBy(5.dp), Alignment.CenterVertically,
            ) {
                CloIcon(if (kept) R.drawable.ic_pin_fill else R.drawable.ic_pin, color, 15.dp)
                CloText(if (kept) "Kept" else "Keep", CloType.Small.semibold, color)
            }
        }
    }
}

/** Pieces side by side with one in the middle. */
@Composable
private fun Carousel(category: Category, options: List<Item>, current: Item?, slot: Dp, margin: Dp, onPick: (Item) -> Unit, content: @Composable (Item) -> Unit) {
    val index = options.indexOfFirst { it.id == current?.id }.coerceAtLeast(0)
    val state = rememberPagerState(index) { options.size }
    val latest by rememberUpdatedState(Triple(options, current, onPick))
    // Only a finger picks. The row also comes to rest after CLO moves it.
    var swiped by remember { mutableStateOf(false) }
    LaunchedEffect(state) { state.interactionSource.interactions.collect { if (it is DragInteraction.Start) swiped = true } }
    LaunchedEffect(state) {
        snapshotFlow { state.isScrollInProgress }.collect { moving ->
            if (moving || !swiped) return@collect
            swiped = false
            val (all, now, pick) = latest
            all.getOrNull(state.currentPage)?.let { if (it.id != now?.id) pick(it) }
        }
    }
    LaunchedEffect(options.map { it.id }, current?.id) {
        swiped = false
        if (state.currentPage != index || state.currentPageOffsetFraction != 0f) state.animateScrollToPage(index)
    }
    val touch = LocalHapticFeedback.current
    LaunchedEffect(state) { snapshotFlow { state.currentPage }.collect { if (swiped) touch.performHapticFeedback(HapticFeedbackType.SegmentTick) } }
    HorizontalPager(
        state,
        Modifier.fillMaxSize().clearAndSetSemantics {
            contentDescription = category.singular
            stateDescription = current?.name ?: "None"
            progressBarRangeInfo = ProgressBarRangeInfo(index.toFloat(), 0f..(options.size - 1).coerceAtLeast(1).toFloat(), (options.size - 2).coerceAtLeast(0))
            setProgress { v -> options.getOrNull(v.roundToInt())?.takeIf { it.id != current?.id }?.let { onPick(it); true } ?: false }
        },
        contentPadding = PaddingValues(horizontal = margin), pageSize = PageSize.Fixed(slot), beyondViewportPageCount = 1,
        key = { options[it].id }, flingBehavior = PagerDefaults.flingBehavior(state, PagerSnapDistance.atMost(4)),
    ) { page ->
        Box(
            Modifier.graphicsLayer { alpha = 1 - abs(state.currentPage - page + state.currentPageOffsetFraction).coerceAtMost(0.65f) }
                .clickable(null, null) { onPick(options[page]) },
        ) { content(options[page]) }
    }
}

/** Under the rack: switch to a dress, or add a jacket and a bag, if the person owns them. Then Undo and the pairs to skip. */
@Composable
private fun Strip(
    outfit: Worn, choices: List<Item>, onDress: () -> Unit, onPick: (Item) -> Unit, onLeaveOut: (Category) -> Unit,
    skips: List<MenuItem>, undo: Boolean, onUndo: () -> Unit,
) {
    fun has(c: Category) = c in outfit || choices.any { it.category == c }
    val dress = has(Category.Dress) && (has(Category.Top) || has(Category.Bottom)); val extras = Category.extras.filter(::has)
    val pills = extras.size + if (dress) 1 else 0
    if (pills > 0 || skips.isNotEmpty() || undo) CapText(1.2f) {
        // A full closet gives up Undo's word, then the names of pieces that have a picture.
        val scale = LocalDensity.current.fontScale
        val room = LocalConfiguration.current.screenWidthDp - 40 - if (skips.isEmpty()) 0 else 58
        fun each(undoWidth: Float) = if (pills == 0) 999f else (room - undoWidth) / pills - 8
        // The same with Undo gone, so its word doesn't pop in as it leaves.
        val words = each(50 + 48 * scale) >= 62 + 44 * scale
        val left = each(if (!undo) 0f else if (words) 50 + 48 * scale else 56f); val names = left >= 62 + 44 * scale; val plus = left >= 45 + 44 * scale
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(Space.S), Alignment.CenterVertically) {
            if (dress) {
                val on = Category.Dress in outfit
                StripPill("Dress", on, onDress, if (on) "Switches to a top and bottom" else "Switches to a dress", Modifier.weight(1f))
            }
            for (c in extras) {
                val current = outfit[c]
                val mine = choices.filter { it.category == c || it.id == current?.id }
                Menu(
                    listOf(MenuItem("No ${c.singular.lowercase()}", selected = current == null) { onLeaveOut(c) }) + mine.map { MenuItem(it.name, selected = it.id == current?.id) { onPick(it) } },
                    Modifier.weight(1f),
                ) { open ->
                    StripPill(
                        if (current == null || names) c.singular else "", false, open, "Changes it",
                        Modifier.fillMaxWidth().semantics { stateDescription = current?.name ?: "None"; if (current != null && !names) contentDescription = c.singular },
                    ) {
                        if (current != null) Garment(current, Modifier.size(28.dp, 34.dp), small = true) else if (plus) CloIcon(R.drawable.ic_plus, CloColor.Walnut, 15.dp)
                    }
                }
            }
            if (pills == 0) {
                if (skips.isNotEmpty()) Menu(skips) { open -> PillButton("Skip a pair", open) }
                Spacer(Modifier.weight(1f))
            }
            AnimatedVisibility(undo, enter = scaleIn() + fadeIn(), exit = scaleOut() + fadeOut()) {
                PillButton(if (words) "Undo" else "", onUndo, label = "Previous outfit") { CloIcon(R.drawable.ic_undo, CloColor.Walnut, 18.dp) }
            }
            if (pills > 0 && skips.isNotEmpty()) Menu(skips) { open -> PillButton("", open, label = "Skip a pair") { CloIcon(R.drawable.ic_more, CloColor.Walnut, 20.dp) } }
        }
    }
}

@Composable
private fun StripPill(title: String, on: Boolean, onClick: () -> Unit, hint: String, modifier: Modifier, icon: @Composable () -> Unit = {}) = Row(
    modifier.press(label = hint, onClick = onClick).background(animateColorAsState(if (on) CloColor.Walnut else CloColor.Beige.copy(alpha = 0.6f)).value, CircleShape)
        .semantics { if (on) selected = true }
        .heightIn(min = Height.Tap).padding(horizontal = Space.M),
    Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), Alignment.CenterVertically,
) {
    icon()
    if (title.isNotEmpty()) CloText(title, CloType.Label.semibold, if (on) CloColor.Cream else CloColor.Walnut, lines = 1, shrink = 0.7f)
}

@Composable
private fun WeatherChip(app: AppModel, day: LocalDate, w: Weather?) {
    val sky = app.closet.data.sky
    val locate = rememberLocate(app)
    val next = (1L..6L).mapNotNull { i ->
        val d = app.today.plusDays(i)
        sky.days[d]?.let { MenuItem("${d.format("EEE")}  ${it.degrees}${if (it.rainLikely) " · Rain likely" else ""}", weatherIcon(it.symbol)) }
    }
    val items = (if (next.isEmpty()) next else listOf(MenuItem("Next days")) + next) + MenuItem("Use my location", R.drawable.ic_location, onClick = locate) + weatherModes(app)
    Menu(items) { open ->
        CapText(1.2f) {
            Row(
                Modifier.press(onClick = open).clearAndSetSemantics { contentDescription = "Weather: ${w?.summary ?: "not set"}. Change" }.heightIn(min = 28.dp),
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
            ) {
                CloIcon(weatherIcon(w?.symbol), CloColor.Walnut, 20.dp)
                CloText(w?.degrees ?: if (Forecast.loading) "…" else "Set weather", CloType.Button, CloColor.Walnut, lines = 1)
            }
        }
    }
}

fun weatherModes(app: AppModel) = WeatherMode.entries.map { m ->
    MenuItem(m.title, selected = app.closet.data.sky.mode == m) { app.closet.change { copy(sky = sky.copy(mode = m)) } }
}

fun weatherIcon(symbol: String?) = when (symbol) {
    "rain" -> R.drawable.ic_rain; "sun" -> R.drawable.ic_sun; "cloud" -> R.drawable.ic_cloud; else -> R.drawable.ic_cloud_sun
}

/** The next seven days. Tap one to plan it on the rack. */
@Composable
private fun WeekPlanner(app: AppModel, today: Worn, onClose: () -> Unit) = Sheet("Your week", onClose) { close ->
    var editing by rememberSaveable { mutableStateOf(false) }
    val data = app.closet.data
    ScreenHeader("Your week", Modifier.padding(horizontal = Space.Screen), "Tap a day to plan or log it") { PillButton("Done", close) }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen, vertical = Space.S)) {
        for (i in -2L..6L) {
            val day = app.today.plusDays(i); val isToday = i == 0L; val isPast = i < 0
            val worn = if (isPast) data.wears.filter { it.day == day } else emptyList()
            // A uniform day with an outfit logged wasn't one.
            val code = if (worn.isNotEmpty()) DressCode.Free else DressCode.of(day, data.codes)
            val planned = data.plans.find { it.day == day }?.pieces(data.items).orEmpty()
            val pieces = if (isPast) data.items.pick(worn.lastOrNull()?.itemIDs.orEmpty()) else if (isToday && today.isNotEmpty()) Category.entries.mapNotNull { today[it] } else planned
            val uniform = code == DressCode.Uniform
            val title = when {
                uniform -> "Uniform day"
                isPast && worn.isEmpty() -> "What did you wear?"
                pieces.isEmpty() -> if (isPast) "Pieces deleted" else "CLO will pick"
                else -> shortName(pieces)
            }
            val detail = when {
                worn.size > 1 -> "Worn, and ${worn.size - 1} more"
                worn.isNotEmpty() -> "Worn"
                isPast -> if (uniform) "Nothing to log" else "Tap to log it"
                else -> if (uniform) "Nothing to pick" else code.title
            }
            Row(
                Modifier.fillMaxWidth().press(sink = ROW) { app.rackDay = day; close() }
                    .semantics(mergeDescendants = true) { contentDescription = "${day.format("EEEE, MMMM d")}, $title, $detail" }.padding(vertical = Space.S),
                Arrangement.spacedBy(Space.M), Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(0.2f).clearAndSetSemantics {}, Arrangement.spacedBy(Space.Xxs)) {
                    CloText(if (isToday) "Today" else day.format("EEE d"), CloType.Body.semibold, if (isPast) CloColor.Oak else CloColor.Ink, lines = 1, shrink = 0.7f)
                    data.sky.on(day)?.let {
                        Row(horizontalArrangement = Arrangement.spacedBy(Space.Xs), verticalAlignment = Alignment.CenterVertically) {
                            CloIcon(weatherIcon(it.symbol), CloColor.Oak, 16.dp)
                            CloText(it.degrees, CloType.Caption, CloColor.Oak, lines = 1)
                        }
                    }
                }
                val shape = Modifier.size(136.dp, 82.dp)
                when {
                    uniform -> Box(shape.background(CloColor.Beige.copy(alpha = 0.7f), RoundedCornerShape(Radius.Card)), Alignment.Center) { CloIcon(R.drawable.ic_uniform, CloColor.Oak) }
                    pieces.isEmpty() -> Box(shape.dashed(CloColor.Tan, Radius.Card), Alignment.Center) { CloIcon(R.drawable.ic_plus, CloColor.Oak) }
                    else -> Cabinet(shape, radius = Radius.Card) {
                        Row(Modifier.fillMaxSize().padding(start = 5.dp, end = 5.dp, top = 12.dp, bottom = 5.dp), Arrangement.spacedBy(Space.Xxs)) {
                            for (p in pieces) Garment(p, Modifier.weight(1f).fillMaxHeight(), small = true)
                        }
                    }
                }
                Column(Modifier.weight(0.32f).clearAndSetSemantics {}, Arrangement.spacedBy(Space.Xxs)) {
                    CloText(title, CloType.Body.semibold, lines = 3)
                    CloText(detail, CloType.Caption, CloColor.Oak)
                }
            }
            Line()
        }
        OutlineButton("Edit campus week", { editing = true }, Modifier.padding(vertical = Space.L))
    }
    if (editing) Sheet("Campus week", { editing = false }) { done ->
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.Screen), Arrangement.spacedBy(14.dp)) {
            ScreenHeader("Campus week") { PillButton("Done", done) }
            DressCodeEditor(app.closet)
        }
    }
}
