package app.clo

import android.app.DatePickerDialog
import android.content.ClipData
import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import app.clo.kit.*
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun rememberCutout(file: File, small: Boolean): Cutout? {
    var cutout by remember(file) { mutableStateOf(Cutout.cached(file, small)) }
    LaunchedEffect(file) { if (cutout == null) cutout = withContext(Dispatchers.IO) { Cutout.load(file, small) } }
    return cutout
}

/** Named by whatever holds it, so it says nothing itself. */
@Composable
fun Garment(file: File, modifier: Modifier = Modifier, biasX: Float = 0f, biasY: Float = 0f, small: Boolean = false) {
    val cutout = rememberCutout(file, small)
    Canvas(modifier) { cutout?.draw(this, Rect(Offset.Zero, size), biasX, biasY) }
}

@Composable
fun Garment(item: Item, modifier: Modifier = Modifier, biasX: Float = 0f, biasY: Float = 0f, small: Boolean = false) =
    Garment(File(AppModel.of(LocalContext.current).closet.pictures, item.image), modifier, biasX, biasY, small)

@Composable
fun MiniLook(pieces: List<Item>, modifier: Modifier = Modifier) {
    val folder = AppModel.of(LocalContext.current).closet.pictures
    val cutouts = mutableMapOf<Category, Cutout>()
    for (p in pieces) key(p.id) { rememberCutout(File(folder, p.image), small = true)?.let { cutouts[p.category] = it } }
    Canvas(modifier) { look(cutouts) }
}

@Composable
fun ClosetScreen(app: AppModel) {
    val items = app.closet.data.items; val looks = app.closet.data.looks
    var showLooks by rememberSaveable { mutableStateOf(false) }
    var filter by rememberSaveable { mutableStateOf<Category?>(null) }
    var open by remember { mutableStateOf<Item?>(null) }
    // The three every outfit needs, then the others once there is one.
    val shelves = Category.entries.filter { c -> c in Category.core || items.any { it.category == c } }
    if (filter !in shelves) filter = null
    // Longest since worn first. Hidden while it would be the whole closet.
    val waiting = items.filter { (it.lastWorn ?: 0) < System.currentTimeMillis() - 14 * 86_400_000L }.sortedBy { it.lastWorn ?: 0 }.takeIf { it.size < items.size }.orEmpty()
    var resting by rememberSaveable { mutableStateOf(false) }
    if (waiting.isEmpty()) resting = false
    // Shows what was just added, then lets it be.
    var new by remember { mutableStateOf(emptySet<String>()) }
    LaunchedEffect(app.arrived) {
        if (app.arrived.isEmpty()) return@LaunchedEffect
        new = app.arrived; app.arrived = emptySet()
        showLooks = false; filter = null; resting = false
    }
    LaunchedEffect(new) { if (new.isNotEmpty()) { delay(3000); new = emptySet() } }

    Column(Modifier.fillMaxSize().padding(horizontal = Space.Screen).padding(top = Space.S, bottom = Space.M), Arrangement.spacedBy(14.dp)) {
        ScreenHeader("My closet", subtitle = "${count(items.size, "piece")} · ${count(looks.size, "look")}")
        Segments(listOf("Pieces", "Looks"), if (showLooks) 1 else 0, { showLooks = it == 1 })
        AnimatedContent(showLooks, Modifier.weight(1f), { push(targetState) }) { looksOpen -> Settled {
            Column(Modifier.fillMaxSize(), Arrangement.spacedBy(14.dp)) {
                if (looksOpen) return@Column LooksGrid(app)
                LazyRow(horizontalArrangement = Arrangement.spacedBy(Space.S)) {
                    item { Chip("All", filter == null && !resting, { filter = null; resting = false }) }
                    items(shelves) { c -> Chip("${c.raw} ${items.count { it.category == c }}", filter == c, { filter = c; resting = false }) }
                    if (waiting.isNotEmpty()) item { Chip("Not worn lately ${waiting.size}", resting, { filter = null; resting = true }) }
                }
                AnimatedContent(filter to resting, Modifier.weight(1f), { swap() }) { (only, rests) -> Settled {
                    Column(Modifier.fillMaxSize(), Arrangement.spacedBy(14.dp)) {
                        if (!app.adding.isEmpty) Unfinished(app.drafts.size) { app.add() }
                        else if (only == null && !rests && items.size in 1 until 9) Progress(items.size) { app.add() }
                        when {
                            items.isEmpty() -> Cabinet(Modifier.weight(1f).fillMaxWidth()) { EmptyCloset { app.add() } }
                            rests -> PieceGrid(waiting, null, { open = it }, {}, Modifier.weight(1f))
                            only != null -> PieceGrid(items.filter { it.category == only }, only, { open = it }, { app.add(only) }, Modifier.weight(1f))
                            else -> Cabinet(Modifier.weight(1f).fillMaxWidth(), lit = false) {
                                Column(Modifier.verticalScroll(rememberScrollState()).padding(top = 6.dp)) {
                                    val first = shelves.find { c -> items.any { it.category == c && it.id in new } }
                                    for (c in shelves) ShelfRow(items.filter { it.category == c }, c, new, c == first, { open = it }, { app.add(c) })
                                    // "a dress, jacket or bag", for the kinds not owned yet.
                                    val missing = Category.entries - shelves.toSet()
                                    if (missing.isNotEmpty()) {
                                        val words = missing.map { it.singular.lowercase() }
                                        val list = if (words.size == 1) words[0] else words.dropLast(1).joinToString(", ") + " or " + words.last()
                                        AddSlot("Add a $list", { app.add(missing.singleOrNull()) }, Modifier.padding(14.dp).fillMaxWidth().heightIn(min = 66.dp))
                                    }
                                }
                            }
                        }
                    }
                } }
            }
        } }
    }
    open?.let { item -> ItemSheet(app, item.id) { open = null } }
}

@Composable
private fun Progress(pieces: Int, onAdd: () -> Unit) = Banner(R.drawable.ic_plus, onAdd) {
    CloText("Add ${count(9 - pieces, "more piece")} for better ideas", CloType.Label.semibold)
    Bar(pieces / 9f)
}

/** Photos left in the Add sheet. */
@Composable
private fun Unfinished(pieces: Int, onOpen: () -> Unit) = Banner(R.drawable.ic_forward, onOpen) {
    CloText("Continue adding", CloType.Label.semibold)
    if (pieces > 0) CloText("${count(pieces, "piece")} to check", CloType.Caption, CloColor.Oak)
}

@Composable
private fun Banner(icon: Int, onClick: () -> Unit, words: @Composable () -> Unit) = Row(
    Modifier.fillMaxWidth().press(sink = ROW, onClick = onClick)
        .background(CloColor.Beige.copy(alpha = 0.7f), RoundedCornerShape(Radius.Card)).padding(Space.M),
    Arrangement.spacedBy(Space.M), Alignment.CenterVertically,
) {
    Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { words() }
    Box(Modifier.size(28.dp).background(CloColor.Walnut, CircleShape), Alignment.Center) { CloIcon(icon, CloColor.Cream, 18.dp) }
}

@Composable
fun Bar(share: Float, color: Color = CloColor.Oak) = Box(Modifier.fillMaxWidth().height(4.dp).background(CloColor.Tan.copy(alpha = 0.5f), CircleShape)) {
    Box(Modifier.fillMaxWidth(animateFloatAsState(share.coerceIn(0f, 1f), tween(500)).value).height(4.dp).background(color, CircleShape))
}

@Composable
private fun EmptyCloset(onAdd: () -> Unit) = Box(Modifier.fillMaxSize().padding(Space.Xl), Alignment.Center) {
    Column(
        Modifier.background(CloColor.Cream, RoundedCornerShape(Radius.Sheet)).verticalScroll(rememberScrollState()).padding(Space.Xl),
        Arrangement.spacedBy(Space.M), Alignment.CenterHorizontally,
    ) {
        CloText("Your closet is empty", CloType.Subheading, CloColor.Walnut)
        CloText("Add a top, a bottom and shoes to get your first outfit.", CloType.Body.copy(textAlign = TextAlign.Center))
        FilledButton("Add your first piece", onAdd)
    }
}

/** One category, two across, with names. Null is a mix, which has no slot to add one. The cabinet is only as tall as its shelves. */
@Composable
private fun PieceGrid(items: List<Item>, category: Category?, onTap: (Item) -> Unit, onAdd: () -> Unit, modifier: Modifier) = BoxWithConstraints(modifier.fillMaxWidth()) {
    val rows = (items.size + if (category == null) 1 else 2) / 2; val row = 200.dp
    Cabinet(Modifier.fillMaxWidth().height(minOf(row * rows, maxHeight))) {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            for (r in 0 until rows) Box(Modifier.fillMaxWidth().height(row)) {
                Row {
                    for (i in r * 2..r * 2 + 1) Box(Modifier.weight(1f).height(row)) {
                        val item = items.getOrNull(i)
                        if (item != null) Column(
                            Modifier.fillMaxSize().press { onTap(item) }.padding(start = 12.dp, end = 12.dp, top = 20.dp, bottom = 16.dp),
                            Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally,
                        ) {
                            Garment(item, Modifier.weight(1f).fillMaxWidth(), biasY = 1f)
                            CloText(item.name, CloType.Caption.semibold, lines = 1)
                        } else if (i == items.size && category != null) AddSlot("Add ${category.addPhrase}", onAdd, Modifier.fillMaxSize().padding(18.dp))
                    }
                }
                if (r < rows - 1) Shelf(Modifier.align(Alignment.BottomCenter).height(8.dp))
            }
        }
    }
}

/** One lit section: rail and hangers for clothes, a plain shelf for shoes and bags. */
@Composable
private fun ShelfRow(items: List<Item>, category: Category, new: Set<String>, isFirst: Boolean, onTap: (Item) -> Unit, onAdd: () -> Unit) {
    val hangs = category.hangs; val row = rememberLazyListState(); val here = remember { BringIntoViewRequester() }
    LaunchedEffect(new) {
        val i = items.indexOfLast { it.id in new }
        if (i < 0) return@LaunchedEffect
        if (isFirst) launch { here.bringIntoView() }
        row.animateScrollToItem(i)
    }
    Box(Modifier.bringIntoViewRequester(here).fillMaxWidth().height(if (hangs) 160.dp else 112.dp).clip(RoundedCornerShape(0.dp))) {
        LightStrip(inset = 14f)
        if (hangs) Rail(Modifier.padding(horizontal = 10.dp).padding(top = 24.dp))
        if (items.isEmpty()) AddSlot("Add ${category.addPhrase}", onAdd, Modifier.padding(start = 12.dp, top = if (hangs) 50.dp else 26.dp).widthIn(min = 150.dp).height(70.dp))
        else LazyRow(Modifier.padding(top = if (hangs) 20.dp else 26.dp), row, contentPadding = PaddingValues(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            items(items, key = { it.id }) { item ->
                Box(Modifier.size(94.dp, if (hangs) 128.dp else 74.dp).press(sink = 0.92f) { onTap(item) }.semantics { contentDescription = item.name }) {
                    val glow by animateFloatAsState(if (item.id in new) 1f else 0f, tween(500))
                    if (glow > 0) Box(Modifier.matchParentSize().alpha(glow).background(CloColor.WarmLight.copy(alpha = 0.4f), RoundedCornerShape(Radius.Card)).border(2.dp, CloColor.WarmLight, RoundedCornerShape(Radius.Card)))
                    if (hangs) Hanger(Modifier.align(Alignment.TopCenter).size(58.dp, 25.dp))
                    Garment(item, Modifier.fillMaxSize().padding(top = if (hangs) 16.dp else 0.dp), biasY = if (hangs) -1f else 1f, small = true)
                }
            }
        }
        Shelf(Modifier.align(Alignment.BottomCenter))
    }
}

/** The tags of a piece, saved or not yet. Name, colour, kind and warmth, then the two switches. */
@Composable
fun TagFields(
    name: String, category: Category?, color: String, warmth: Warmth, closed: Boolean, campusOK: Boolean,
    onName: (String) -> Unit, onCategory: (Category) -> Unit, onColor: (String) -> Unit, onWarmth: (Warmth) -> Unit, onClosed: (Boolean) -> Unit, onCampus: (Boolean) -> Unit,
) = Column(verticalArrangement = Arrangement.spacedBy(Space.S)) {
    val tone = Tone.parse(color).firstOrNull()
    // "Cream, black" and anything typed on another phone stays.
    val other = if (Tone.all.any { it.name == color }) emptyList() else listOf(MenuItem(color.ifEmpty { "Not set" }, selected = true) {})
    Row(horizontalArrangement = Arrangement.spacedBy(Space.S)) {
        TagCard("Name", Modifier.weight(1f)) { Field(name, onName, "Name", CloType.Body.semibold, Modifier.fillMaxWidth()) }
        TagMenu("Color", color.ifEmpty { "Pick one" }, other + Tone.all.map { t -> MenuItem(t.name, dot = t.cloth, selected = t.name == color) { onColor(t.name) } }, Modifier.weight(1f), tone?.cloth)
    }
    Row(horizontalArrangement = Arrangement.spacedBy(Space.S)) {
        TagMenu("Category", category?.singular ?: "Pick one", Category.entries.map { c -> MenuItem(c.singular, selected = c == category) { onCategory(c) } }, Modifier.weight(1f))
        TagMenu("Warmth", warmth.raw, Warmth.entries.map { w -> MenuItem(w.raw, selected = w == warmth) { onWarmth(w) } }, Modifier.weight(1f))
    }
    Column {
        if (category == Category.Shoes) Toggle("Closed shoes", closed, onClosed)
        Toggle("OK for campus", campusOK, onCampus)
    }
}

private val Tone.cloth get() = Color(0xFF000000 or hex.toLong())

@Composable
private fun TagCard(label: String, modifier: Modifier = Modifier, control: @Composable () -> Unit) = Column(
    modifier.fillMaxWidth().clip(RoundedCornerShape(Radius.Card)).background(CloColor.Beige.copy(alpha = 0.6f)).heightIn(min = 60.dp).padding(horizontal = 14.dp, vertical = 9.dp),
    Arrangement.Center,
) {
    CloText(label, CloType.Small.medium, CloColor.Oak)
    control()
}

@Composable
private fun TagMenu(label: String, value: String, items: List<MenuItem>, modifier: Modifier, dot: Color? = null) = Menu(items, modifier) { open ->
    TagCard(label, Modifier.press(label = "Change", onClick = open).semantics(mergeDescendants = true) {}) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            if (dot != null) Box(Modifier.size(14.dp).background(dot, CircleShape).border(1.dp, CloColor.Tan, CircleShape))
            CloText(value, CloType.Body.semibold, modifier = Modifier.weight(1f), lines = 1)
            CloIcon(R.drawable.ic_up_down, CloColor.Ink, 16.dp)
        }
    }
}

@Composable
fun ItemSheet(app: AppModel, id: String, onClose: () -> Unit) {
    val closet = app.closet; val data = closet.data
    // Gone once it is deleted, while the sheet slides away.
    val item = data.items.find { it.id == id } ?: return LaunchedEffect(Unit) { onClose() }
    var deleting by remember { mutableStateOf(false) }
    var look by remember { mutableStateOf<Look?>(null) }
    fun edit(change: Item.() -> Item) = closet.update(id, change)
    Sheet(item.name, onClose) { close ->
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.M), Arrangement.spacedBy(14.dp)) {
            val times = if (item.wornCount == 1) "once" else "${item.wornCount} times"
            ScreenHeader(item.name.ifEmpty { item.category.singular }, subtitle = item.lastWorn?.let { "Worn $times, last ${it.localDate.ago()}" } ?: "Not worn yet") { PillButton("Done", close) }
            Cabinet(Modifier.fillMaxWidth().height(250.dp)) { Garment(item, Modifier.fillMaxSize().padding(start = 40.dp, end = 40.dp, top = 28.dp, bottom = 20.dp)) }
            TagFields(
                item.name, item.category, item.color, item.warmth, item.closed, item.campusOK,
                { edit { copy(name = it) } }, { edit { copy(category = it) } }, { edit { copy(color = it) } }, { edit { copy(warmth = it) } }, { edit { copy(closed = it) } }, { edit { copy(campusOK = it) } },
            )
            val mine = data.looks.filter { id in it.itemIDs }.sortedByDescending { it.saved }
            if (mine.isNotEmpty()) {
                CloText("Looks with this piece", CloType.Body.semibold, modifier = Modifier.semantics { heading() })
                Row(Modifier.horizontalScroll(rememberScrollState()).padding(bottom = Space.S), Arrangement.spacedBy(10.dp)) {
                    for (l in mine) {
                        val pieces = l.pieces(data.items)
                        Cabinet(Modifier.size(104.dp, 136.dp).press { look = l }.semantics { contentDescription = names(pieces) }, radius = Radius.Card) { MiniLook(pieces, Modifier.fillMaxSize()) }
                    }
                }
            }
            val skipped = data.clashes.filter { it.has(id) }.mapNotNull { c -> data.items.find { it.id == c.other(id) }?.let { c to it } }
            if (skipped.isNotEmpty()) {
                CloText("Never suggested with", CloType.Body.semibold, modifier = Modifier.semantics { heading() })
                for ((pair, other) in skipped) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(Space.M), Alignment.CenterVertically) {
                    Garment(other, Modifier.size(40.dp, 44.dp), small = true)
                    CloText(other.name, CloType.Body.medium, modifier = Modifier.weight(1f), lines = 1)
                    PillButton("Allow", { closet.change { copy(clashes = clashes - pair) } }, label = "Allow with ${other.name.lowerFirst}")
                }
            }
        }
        Row(Modifier.padding(horizontal = Space.Screen, vertical = 10.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            DangerButton("Delete", { deleting = true })
            FilledButton("Build today around this", {
                closet.change { copy(choice = choice.keep(item.category, id)) }
                app.showToday()
                close()
            }, Modifier.weight(1f))
        }
    }
    if (deleting) Confirm("Delete ${item.name.lowerFirst}?", "Saved looks keep the other pieces.", "Delete", { onClose(); closet.delete(listOf(item)) }) { deleting = false }
    // A look opened from here can send the person to Today.
    look?.let { l -> LookSheet(app, l, { if (app.screen == Screen.Today) onClose() }) { look = null } }
}

// Looks

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ColumnScope.LooksGrid(app: AppModel) {
    val data = app.closet.data; val looks = data.looks.sortedByDescending { it.saved }
    var open by remember { mutableStateOf<Look?>(null) }
    if (looks.isEmpty()) Column(
        Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(30.dp), Arrangement.spacedBy(Space.M, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        CloIcon(R.drawable.ic_saved, CloColor.Tan, 30.dp)
        CloText("No saved looks yet", CloType.Subheading)
        CloText("Tap the bookmark on Today to keep an outfit you like.", CloType.Body.copy(textAlign = TextAlign.Center), CloColor.Oak)
        OutlineButton("Go to Today", app::showToday, Modifier.widthIn(max = 260.dp))
    } else LazyVerticalGrid(
        GridCells.Fixed(2), Modifier.weight(1f), contentPadding = PaddingValues(vertical = Space.Xs),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(Space.L),
    ) {
        items(looks, key = { it.id }) { look ->
            val pieces = look.pieces(data.items); val status = lookStatus(look, pieces, data.plans, app.today)
            Column(Modifier.combinedClickable(role = Role.Button, onLongClickLabel = "Remove", onLongClick = { removeLook(app, look) }) { open = look }, Arrangement.spacedBy(3.dp)) {
                Cabinet(Modifier.fillMaxWidth().height(226.dp).padding(bottom = 5.dp), radius = Radius.Button) { MiniLook(pieces, Modifier.fillMaxSize()) }
                CloText(shortName(pieces).ifEmpty { "Look" }, CloType.Body.semibold, lines = 3)
                if (status.planned) CloText(status.text, CloType.Small.semibold, CloColor.Cream, Modifier.background(CloColor.Walnut, CircleShape).padding(horizontal = 9.dp, vertical = 3.dp))
                else CloText(status.text, CloType.Caption, CloColor.Oak, lines = 1)
            }
        }
        item { AddSlot("Make one\non Today", app::showToday, Modifier.fillMaxWidth().height(221.dp)) }
    }
    open?.let { LookSheet(app, it, {}) { open = null } }
}

/** Undo instead of a confirm alert. */
private fun removeLook(app: AppModel, look: Look) {
    app.closet.change { copy(looks = looks - look) }
    app.toast = Toast("Look removed.") { app.closet.change { copy(looks = looks + look) } }
}

@Composable
private fun LookSheet(app: AppModel, look: Look, onWear: () -> Unit, onClose: () -> Unit) {
    val context = LocalContext.current; val closet = app.closet
    val pieces = look.pieces(closet.data.items)
    val scope = rememberCoroutineScope()
    var posting by rememberSaveable { mutableStateOf(false) }
    if (posting) Composer(app, app.feed!!, look) { posting = false }
    Sheet(names(pieces), onClose) { close ->
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.L), Arrangement.spacedBy(14.dp)) {
            Cabinet(Modifier.fillMaxWidth().height(420.dp)) { MiniLook(pieces, Modifier.fillMaxSize().padding(horizontal = 30.dp)) }
            CloText(names(pieces), CloType.Subheading)
            if (pieces.size < look.itemIDs.size) CloText("A piece from this look was deleted.", CloType.Label.normal, CloColor.Oak)
            FilledButton("Wear this today", {
                closet.change { copy(choice = Choice.wearing(pieces)) }
                app.showToday()
                onWear()
                close()
            }, icon = R.drawable.ic_closet, enabled = pieces.isNotEmpty())
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlineButton("Plan", {
                    val start = app.today
                    DatePickerDialog(context, { _, y, m, d ->
                        val day = LocalDate.of(y, m + 1, d)
                        closet.change { copy(plans = plans.filter { it.day != day } + Plan(day, pieces.map { it.id }), day = if (day == start) "" else this.day) }
                        app.rollDay()
                        app.toast = Toast("Planned for ${day.format("EEEE, MMMM d")}.")
                        close()
                    }, start.year, start.monthValue - 1, start.dayOfMonth).apply { datePicker.minDate = start.millis }.show()
                }, Modifier.weight(1f), icon = R.drawable.ic_calendar, enabled = pieces.isNotEmpty())
                OutlineButton("Share", {
                    scope.launch {
                        val file = File(context.cacheDir, "share/look.jpg")
                        try {
                            withContext(Dispatchers.IO) {
                                Closet.write(file, ByteArrayOutputStream().also { Picture.share(context, closet, pieces).compress(Bitmap.CompressFormat.JPEG, 92, it) }.toByteArray())
                            }
                        } catch (_: IOException) {
                            app.toast = Toast(AppModel.NO_SPACE)
                            return@launch close()
                        }
                        val uri = FileProvider.getUriForFile(context, "${context.packageName}.share", file)
                        val send = Intent(Intent.ACTION_SEND).setType("image/jpeg").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        send.clipData = ClipData.newRawUri(null, uri)
                        context.startActivity(Intent.createChooser(send, null))
                    }
                }, Modifier.weight(1f), icon = R.drawable.ic_share, enabled = pieces.isNotEmpty())
            }
            if (app.feed?.isIn == true) OutlineButton("Post to community", { posting = true }, icon = R.drawable.ic_community, enabled = pieces.isNotEmpty())
            TextButton("Remove from looks", { close(); removeLook(app, look) }, Modifier.fillMaxWidth(), CloColor.Danger)
        }
    }
}
