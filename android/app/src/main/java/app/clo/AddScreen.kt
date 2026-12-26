package app.clo

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia.ImageOnly
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import app.clo.kit.*
import java.io.File
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** A piece on its way into the closet. */
data class Draft(
    /** The photo it came from, shared by the pieces found in it. */
    val source: File,
    /** The photo as one piece, to undo the split. */
    val whole: Tagger.Result? = null,
    val result: Tagger.Result? = null,
    val failed: Boolean = false,
    val useCutout: Boolean = true,
    val name: String = "",
    /** Null until guessed or chosen; the row asks for it. */
    val category: Category? = null,
    val color: String = "",
    val warmth: Warmth = Warmth.Medium,
    val closed: Boolean = true,
    val campusOK: Boolean = true,
    val id: String = UUID.randomUUID().toString(),
) {
    val picture get() = result?.let { if (useCutout) it.cutout ?: it.original else it.original }
    val ready get() = result != null && category != null

    fun fill(r: Tagger.Result) = copy(result = r, failed = false, category = category ?: r.category, color = r.color ?: color, useCutout = true).named()

    /** "Grey hoodie" is theirs to type. "Grey jacket" is a start. */
    fun named() = if (name.isNotEmpty() || category == null) this else copy(name = "${color.ifEmpty { "New" }} ${category.singular.lowercase()}")
}

/** The review list's work. It belongs to the app, so it carries on while another tab is open. */
class Drafts(private val app: AppModel) {
    private val context get() = app.context
    private val reading = Mutex()
    /** Discarding moves on, so waiting photos don't come back. */
    private var batch = 0
    /** Photos with a piece already in the closet. Using one of those whole would add that piece twice. */
    val used = mutableSetOf<File>()

    // The camera can outlive CLO on a small phone, so a photo just taken stays.
    init { Tagger.folder(context).listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 3_600_000 }?.forEach { it.delete() } }

    fun edit(id: String, change: Draft.() -> Draft) {
        val i = app.drafts.indexOfFirst { it.id == id }
        if (i >= 0) app.drafts[i] = app.drafts[i].change()
    }

    fun newFile() = File(Tagger.folder(context), "${UUID.randomUUID()}.photo").also { it.parentFile?.mkdirs() }

    /** Photos are read one at a time. */
    fun read(uris: List<Uri>) = app.scope.launch {
        val mine = batch
        for (uri in uris) reading.withLock {
            if (mine != batch) return@launch
            val file = newFile()
            withContext(Dispatchers.IO) {
                try { context.contentResolver.openInputStream(uri)?.use { i -> file.outputStream().use { i.copyTo(it) } } } catch (_: Exception) { }
            }
            if (mine == batch) analyze(file)
        }
    }

    fun read(photo: File) = app.scope.launch { reading.withLock { analyze(photo) } }

    fun retry(d: Draft) = app.scope.launch {
        edit(d.id) { copy(failed = false, result = null) }
        reading.withLock { run(d.id, d.source) }
    }

    private suspend fun analyze(file: File) {
        val d = Draft(file, category = app.addCategory)
        app.drafts += d
        run(d.id, file)
    }

    private suspend fun run(id: String, source: File) {
        val photo = Tagger.analyze(context, source)
        val i = app.drafts.indexOfFirst { it.id == id }
        if (i < 0) return
        if (photo == null) return edit(id) { copy(failed = true) }
        if (photo.parts.size < 2) return edit(id) { fill(photo.whole) }
        // The kind chosen before the photo was for one piece, so each part keeps its own guess.
        app.drafts.removeAt(i)
        app.drafts.addAll(i, photo.parts.map { Draft(source, whole = photo.whole).fill(it) })
    }

    fun remove(d: Draft) { app.drafts.removeAll { it.id == d.id } }

    /** Cuts out what is under a point of the photo instead. False when nothing is there. */
    suspend fun cut(d: Draft, x: Float, y: Float): Boolean {
        val r = Tagger.tapped(context, d.source, x, y)?.takeIf { it.cutout != null } ?: return false
        // Another piece, so another guess, unless the name was theirs.
        edit(d.id) { copy(category = r.category ?: category, name = if (name == Draft(source, color = color, category = category).named().name) "" else name).fill(r) }
        return true
    }

    fun merge(source: File) {
        val i = app.drafts.indexOfFirst { it.source == source }
        val whole = app.drafts.getOrNull(i)?.whole ?: return
        app.drafts.removeAll { it.source == source }
        app.drafts.add(i, Draft(source).fill(whole))
    }

    /** False when the closet is full. */
    fun add(d: Draft): Boolean {
        val picture = d.picture ?: return true
        val category = d.category ?: return true
        if (!app.closet.data.hasRoom) return false
        val file = try { app.closet.savePicture(picture.readBytes(), picture.extension) } catch (_: java.io.IOException) {
            app.toast = Toast("Couldn't save. Your phone is out of space.")
            return true
        }
        app.closet.change {
            copy(items = items + Item(d.name.ifBlank { category.singular }, category, d.color, d.warmth, d.closed, file, campusOK = d.campusOK))
        }
        used += d.source
        app.drafts.removeAll { it.id == d.id }
        if (app.drafts.isEmpty()) app.addCategory = null
        return true
    }

    fun addAll() {
        val before = app.closet.data.items.size
        val fits = app.drafts.filter { it.ready }.all(::add)
        val added = app.closet.data.items.size - before
        app.toast = if (!fits) Toast(FULL) else if (added > 0) Toast("${count(added, "piece")} added.") else return
    }

    fun discard() {
        batch++
        app.drafts.clear()
        app.scope.launch { reading.withLock { if (app.drafts.isEmpty()) withContext(Dispatchers.IO) { Tagger.folder(context).deleteRecursively() } } }
    }

    companion object { const val FULL = "Your closet is full at ${Data.FREE_LIMIT} pieces." }
}

@Composable
fun AddScreen(app: AppModel) {
    val drafts = app.drafts; val work = app.adding
    var editing by remember { mutableStateOf<kotlin.Pair<String, Boolean>?>(null) }
    val choose = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(20)) { if (it.isNotEmpty()) work.read(it) }
    val onChoose = { choose.launch(PickVisualMediaRequest(ImageOnly)) }
    Column(Modifier.fillMaxSize().padding(horizontal = Space.Screen).padding(top = Space.S, bottom = Space.M), Arrangement.spacedBy(14.dp)) {
        ScreenHeader("Add pieces", subtitle = if (drafts.isEmpty()) "${app.closet.data.items.size} in your closet" else "Check each one, then add") {
            if (drafts.any { it.ready }) PillButton("Add all", work::addAll, dark = true)
        }
        if (drafts.isEmpty()) return@Column Landing(app, onChoose)
        LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.M)) {
            itemsIndexed(drafts, key = { _, d -> d.id }) { i, d ->
                Column(verticalArrangement = Arrangement.spacedBy(Space.S)) {
                    if (d.whole != null && drafts.getOrNull(i - 1)?.source != d.source) SplitNote(drafts.count { it.source == d.source }, (d.source !in work.used)) { work.merge(d.source) }
                    DraftRow(d, work, { editing = d.id to false }, { editing = d.id to true }) {
                        if (!work.add(d)) app.toast = Toast(Drafts.FULL) else if (drafts.isEmpty()) app.toast = Toast("Added to your closet.")
                    }
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlineButton("More photos", onChoose, Modifier.weight(1f), icon = R.drawable.ic_plus)
            OutlineButton("Discard all", work::discard, Modifier.weight(1f))
        }
    }
    editing?.let { (id, picking) -> drafts.find { it.id == id }?.let { DraftSheet(it, work, picking) { editing = null } } }
}

@Composable
private fun Landing(app: AppModel, onChoose: () -> Unit) {
    var shot by rememberSaveable { mutableStateOf<String?>(null) }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok -> shot?.let { if (ok) app.adding.read(File(it)) }; shot = null }
    val left = Data.FREE_LIMIT - app.closet.data.items.size
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(vertical = 6.dp), Arrangement.spacedBy(14.dp)) {
        Demo()
        Column(verticalArrangement = Arrangement.spacedBy(Space.Xs)) {
            CloText("Snap it. CLO cuts it out.", CloType.Heading, CloColor.Walnut)
            CloText("One piece or a few at once. Lay them flat with space between them.", CloType.Body, CloColor.Oak)
        }
        CloText("What are you adding?", CloType.Body.semibold)
        Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(Space.S)) {
            Chip("Not sure", app.addCategory == null, { app.addCategory = null })
            for (c in Category.entries) Chip(c.singular, app.addCategory == c, { app.addCategory = c })
        }
        Column(Modifier.fillMaxWidth().padding(top = Space.Xs), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            if (left <= 5) CloText(if (left > 0) "${count(left, "spot")} left in your closet." else "${Drafts.FULL} Delete one to add another.", CloType.Label)
            if (left > 0) {
                FilledButton("Take a photo", {
                    val file = app.adding.newFile()
                    shot = file.path
                    try { camera.launch(FileProvider.getUriForFile(app.context, "${app.context.packageName}.share", file)) }
                    catch (_: android.content.ActivityNotFoundException) { app.toast = Toast("No camera app on this phone.") }
                }, icon = R.drawable.ic_camera)
                OutlineButton("Choose from photos", onChoose, icon = R.drawable.ic_photos)
            }
            CloText("Photos stay on this phone.", CloType.Caption, CloColor.Oak)
        }
    }
}

/** Three pieces laid out in one photo on the left, hung up on the right. */
@Composable
private fun Demo() = Row(Modifier.fillMaxWidth().height(208.dp).clearAndSetSemantics {}, Arrangement.spacedBy(Space.M), Alignment.CenterVertically) {
    @Composable fun art(id: Int, modifier: Modifier) = Image(painterResource(id), null, modifier)
    Column(
        Modifier.weight(1f).fillMaxHeight().rotate(-2f).background(Brush.linearGradient(listOf(CloColor.Cream, CloColor.Beige, CloColor.Tan.copy(alpha = 0.6f))), RoundedCornerShape(Radius.Cabinet)).padding(14.dp),
        Arrangement.spacedBy(Space.S), Alignment.CenterHorizontally,
    ) {
        Row(Modifier.weight(1f), Arrangement.spacedBy(10.dp)) {
            art(R.drawable.sample_knit, Modifier.weight(1f).fillMaxHeight().rotate(-5f))
            art(R.drawable.sample_jeans, Modifier.weight(1f).fillMaxHeight().rotate(4f))
        }
        art(R.drawable.sample_sneakers, Modifier.height(62.dp).rotate(3f))
    }
    CloIcon(R.drawable.ic_arrow, CloColor.Oak, 24.dp)
    Cabinet(Modifier.weight(1f).fillMaxHeight()) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.weight(1f)) {
                Rail(Modifier.padding(top = 18.dp))
                Row(Modifier.padding(start = 10.dp, end = 10.dp, top = 14.dp), Arrangement.spacedBy(Space.Xs)) {
                    for (id in listOf(R.drawable.sample_knit, R.drawable.sample_jeans)) Box(Modifier.weight(1f)) {
                        Hanger(Modifier.align(Alignment.TopCenter).size(50.dp, 22.dp))
                        Image(painterResource(id), null, Modifier.fillMaxSize().padding(top = 14.dp), Alignment.TopCenter)
                    }
                }
            }
            art(R.drawable.sample_sneakers, Modifier.height(48.dp))
            Shelf()
        }
    }
}

/** Above the first piece of a photo that was split. */
@Composable
private fun SplitNote(pieces: Int, canMerge: Boolean, onMerge: () -> Unit) = Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
    CloText(if (pieces == 1) "1 piece left from this photo" else "$pieces pieces from one photo", CloType.Body.semibold, CloColor.Walnut, Modifier.weight(1f))
    if (canMerge) TextButton("Use as one piece", onMerge)
}

@Composable
private fun DraftRow(d: Draft, work: Drafts, onOpen: () -> Unit, onPick: () -> Unit, onAdd: () -> Unit) = Row(
    Modifier.fillMaxWidth().background(CloColor.Beige.copy(alpha = 0.35f), RoundedCornerShape(Radius.Button)).padding(10.dp), Arrangement.spacedBy(Space.M),
) {
    Cabinet(Modifier.size(96.dp, 118.dp).clickable(enabled = d.result != null, role = Role.Button, onClick = onOpen).semantics { contentDescription = "Edit details" }, radius = Radius.Small) {
        val picture = d.picture
        when {
            picture != null -> Garment(picture, Modifier.fillMaxSize().padding(start = 10.dp, end = 10.dp, top = 16.dp, bottom = 10.dp), small = true)
            d.failed -> CloIcon(R.drawable.ic_warning, modifier = Modifier.align(Alignment.Center))
            else -> Spinner(Modifier.align(Alignment.Center))
        }
    }
    Column(Modifier.weight(1f), Arrangement.spacedBy(Space.Xs)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Field(d.name, { work.edit(d.id) { copy(name = it) } }, "Name", CloType.Button, Modifier.weight(1f).heightIn(min = 40.dp))
            Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button) { work.remove(d) }.semantics { contentDescription = "Remove" }, Alignment.Center) {
                CloIcon(R.drawable.ic_trash, CloColor.Oak)
            }
        }
        Menu(Category.entries.map { c -> MenuItem(c.singular, selected = c == d.category) { work.edit(d.id) { copy(category = c).named() } } }) { open ->
            Row(
                Modifier.clip(CircleShape).background(CloColor.Beige.copy(alpha = 0.7f)).clickable(role = Role.Button, onClick = open).heightIn(min = 36.dp).padding(horizontal = Space.M),
                Arrangement.spacedBy(Space.Xs), Alignment.CenterVertically,
            ) {
                val color = if (d.category == null) CloColor.Danger else CloColor.Walnut
                CloText(d.category?.singular ?: "Select category", CloType.Label, color)
                CloIcon(R.drawable.ic_up_down, color, 15.dp)
            }
        }
        if (d.failed) CloText("Couldn't read this photo.", CloType.Caption, CloColor.Danger)
        else if (d.result != null && d.result.cutout == null) CloText("Background kept. Tap the piece, or use a plainer photo.", CloType.Small, CloColor.Oak)
        Row(Modifier.padding(top = Space.Xs), Arrangement.spacedBy(Space.S)) {
            if (d.failed) SmallButton("Retry", R.drawable.ic_retry, { work.retry(d) }, false, true)
            else if (d.whole == null && d.result != null) SmallButton("Pick piece", null, onPick, false, true)
            SmallButton("Add", R.drawable.ic_check, onAdd, true, d.ready)
        }
    }
}

@Composable
private fun SmallButton(title: String, icon: Int?, onClick: () -> Unit, dark: Boolean, enabled: Boolean) {
    val color = if (dark) CloColor.Cream else CloColor.Walnut
    Row(
        Modifier.clip(CircleShape).background(if (!dark) CloColor.Cream else if (enabled) CloColor.Walnut else CloColor.Tan).border(1.dp, if (dark) CloColor.Cream.copy(alpha = 0f) else CloColor.Tan, CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick).heightIn(min = 40.dp).padding(horizontal = 14.dp),
        Arrangement.spacedBy(5.dp), Alignment.CenterVertically,
    ) {
        if (icon != null) CloIcon(icon, color, 17.dp)
        CloText(title, CloType.Label.semibold, color, lines = 1)
    }
}

@Composable
fun Spinner(modifier: Modifier = Modifier) {
    val turn by rememberInfiniteTransition().animateFloat(0f, 360f, infiniteRepeatable(tween(900, easing = LinearEasing)))
    Canvas(modifier.size(24.dp).semantics { contentDescription = "Cutting it out" }) { drawArc(CloColor.Walnut, turn, 270f, false, style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round)) }
}

@Composable
private fun DraftSheet(d: Draft, work: Drafts, startPicking: Boolean, onClose: () -> Unit) = Sheet("Details", onClose) { close ->
    var picking by remember { mutableStateOf(startPicking) }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.Screen), Arrangement.spacedBy(14.dp)) {
        ScreenHeader(if (picking) "Tap the piece" else "Details", subtitle = if (picking) "CLO cuts out what you tap." else null) { PillButton("Done", close) }
        if (picking) PickPiece(d, work) { picking = false }
        else {
            Cabinet(Modifier.fillMaxWidth().height(300.dp)) { d.picture?.let { Garment(it, Modifier.fillMaxSize().padding(30.dp)) } }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (d.result?.cutout != null) OutlineButton(if (d.useCutout) "Show original" else "Remove background", { work.edit(d.id) { copy(useCutout = !useCutout) } }, Modifier.weight(1f))
                OutlineButton("Pick piece", { picking = true }, Modifier.weight(1f))
            }
            TagFields(
                d.name, d.category, d.color, d.warmth, d.closed, d.campusOK,
                { work.edit(d.id) { copy(name = it) } }, { work.edit(d.id) { copy(category = it).named() } }, { work.edit(d.id) { copy(color = it) } },
                { work.edit(d.id) { copy(warmth = it) } }, { work.edit(d.id) { copy(closed = it) } }, { work.edit(d.id) { copy(campusOK = it) } },
            )
        }
    }
}

/** The whole photo. A tap cuts out what is under it, for when CLO chose the wrong thing. */
@Composable
private fun PickPiece(d: Draft, work: Drafts, onPicked: () -> Unit) {
    var photo by remember { mutableStateOf<ImageBitmap?>(null) }
    var at by remember { mutableStateOf<Offset?>(null) }
    var missed by remember { mutableStateOf(false) }
    LaunchedEffect(d.source) { photo = withContext(Dispatchers.IO) { Tagger.open(d.source, 1400)?.asImageBitmap() } }
    LaunchedEffect(at) { at?.let { p -> if (work.cut(d, p.x, p.y)) onPicked() else { missed = true; at = null } } }
    photo?.let { p ->
        Box(Modifier.fillMaxWidth(), Alignment.Center) {
            Image(p, "The photo. Tap a piece to cut it out.", Modifier.heightIn(max = 520.dp).clip(RoundedCornerShape(Radius.Card)).pointerInput(p) {
                detectTapGestures { if (at == null) { missed = false; at = Offset(it.x / size.width, it.y / size.height) } }
            })
            if (at != null) Box(Modifier.background(CloColor.Cream, CircleShape).padding(Space.M)) { Spinner() }
        }
    }
    if (missed) CloText("Nothing to cut out there. Try the middle of the piece.", CloType.Label.normal, CloColor.Danger)
}
