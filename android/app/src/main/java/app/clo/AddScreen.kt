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
import androidx.compose.foundation.gestures.detectTapGestures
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
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import app.clo.kit.*
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.CancellationException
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
    /** Where to copy the photo from, if that hasn't worked yet. */
    val from: Uri? = null,
    /** What went wrong, for the person to read. */
    val problem: String? = null,
    val useCutout: Boolean = true,
    val name: String = "",
    /** Null until guessed or chosen; the row asks for it. */
    val category: Category? = null,
    val color: String = "",
    /** Null until chosen, so it follows the category. */
    val chosenWarmth: Warmth? = null,
    val closed: Boolean = true,
    val campusOK: Boolean = true,
    val id: String = UUID.randomUUID().toString(),
) {
    val picture get() = result?.let { if (useCutout) it.cutout ?: it.original else it.original }
    val warmth get() = chosenWarmth ?: category?.usualWarmth ?: Warmth.Medium
    val ready get() = result != null && category != null
    val files get() = listOfNotNull(source, result?.original, result?.cutout, whole?.original, whole?.cutout)

    fun fill(r: Tagger.Result) = copy(result = r, problem = null, category = category ?: r.category, color = r.color ?: color, useCutout = true).named()

    /** "Grey hoodie" is theirs to type. "Grey jacket" is a start. */
    fun named() = if (name.isNotEmpty() || category == null) this else copy(name = "${color.ifEmpty { "New" }} ${category.singular.lowercase()}")
}

/** The review list's work. It belongs to the app, so closing the Add sheet loses nothing. */
class Drafts(private val app: AppModel) {
    private val context get() = app.context
    private val folder = Tagger.folder(context)
    /** Held while files in the folder are being made or cleared. */
    private val reading = Mutex()
    private val saving = Mutex()
    /** Discarding moves on, so waiting photos don't come back. */
    private var batch = 0
    /** Photos with a piece already in the closet. Using one of those whole would add that piece twice. */
    val used = mutableSetOf<File>()
    /** Camera photos that have come back, or never will. */
    private val settled = mutableSetOf<File>()

    var isOpen by mutableStateOf(false)
    /** Nothing is left to check, so the sheet can go. */
    var isDone by mutableStateOf(false)
        private set
    /** Picked photos that haven't been opened yet. */
    var coming by mutableIntStateOf(0)
        private set
    /** Put in the closet since the sheet opened. */
    private var added = emptySet<String>()
    val isEmpty get() = app.drafts.isEmpty() && coming == 0

    init { tidy() }

    /** Leaves without going to Closet. */
    fun close() {
        added = emptySet()
        isOpen = false; isDone = false
    }

    /** The sheet is down. Closet shows what is new, if anything is. */
    fun land() {
        val new = added
        close()
        if (new.isEmpty()) return
        app.screen = Screen.Closet
        show(new)
    }

    private fun show(new: Set<String>) {
        app.arrived = new
        app.toast = Toast("${count(new.size, "piece")} added.")
    }

    private fun finish() {
        // Saved after the sheet was closed. They may be anywhere by now, so they stay there.
        if (!isOpen && added.isNotEmpty()) { show(added); added = emptySet() }
        if (!isEmpty) return
        app.addCategory = null
        if (added.isNotEmpty()) isDone = true
    }

    fun edit(id: String, change: Draft.() -> Draft) {
        val i = app.drafts.indexOfFirst { it.id == id }
        if (i >= 0) app.drafts[i] = app.drafts[i].change()
    }

    fun shot() = File(folder, "$SHOT${UUID.randomUUID()}.photo").also { it.parentFile?.mkdirs() }

    fun shotDone(photo: File, taken: Boolean) {
        // Settled in the same step as its draft appears, or a sweep in between would take it.
        app.scope.launch { reading.withLock { settled += photo; if (taken) analyze(Draft(photo, category = app.addCategory)) else sweep() } }
    }

    /** Photos are read one at a time. */
    fun read(uris: List<Uri>) = app.scope.launch {
        val mine = batch
        coming += uris.size
        for (uri in uris) reading.withLock {
            if (mine != batch) return@launch
            coming--
            analyze(Draft(File(folder, "${UUID.randomUUID()}.photo"), from = uri, category = app.addCategory))
        }
    }

    fun retry(d: Draft) = app.scope.launch {
        edit(d.id) { copy(problem = null, result = null) }
        reading.withLock { run(d) }
    }

    private suspend fun analyze(d: Draft) {
        app.drafts += d
        run(d)
    }

    private suspend fun run(d: Draft) {
        val photo = try {
            if (d.from != null && !d.source.exists()) copy(d.from, d.source)
            Tagger.analyze(context, d.source)
        } catch (e: Exception) {
            if (e is CancellationException) throw e
            sweep()
            val room = withContext(Dispatchers.IO) { Tagger.hasRoom(context) }
            return edit(d.id) { copy(problem = if (room) UNREADABLE else "Your phone is out of space. Free some up, then retry.") }
        }
        val i = app.drafts.indexOfFirst { it.id == d.id }
        when {
            i < 0 -> {}
            photo == null -> edit(d.id) { copy(problem = UNREADABLE) }
            photo.parts.size < 2 -> edit(d.id) { fill(photo.whole) }
            else -> {
                // The kind chosen before the photo was for one piece, so each part keeps its own guess.
                app.drafts.removeAt(i)
                app.drafts.addAll(i, photo.parts.map { Draft(d.source, whole = photo.whole).fill(it) })
            }
        }
        sweep()
    }

    private suspend fun copy(from: Uri, to: File) = withContext(Dispatchers.IO) {
        val part = File(to.path + ".part")
        folder.mkdirs()
        val source = context.contentResolver.openInputStream(from) ?: throw IOException("Nothing at $from")
        source.use { i -> part.outputStream().use { i.copyTo(it) } }
        if (!part.renameTo(to)) throw IOException("Couldn't keep the photo")
    }

    fun remove(d: Draft) {
        app.drafts.removeAll { it.id == d.id }
        finish()
        tidy()
    }

    /** Cuts out what is under a point of the photo instead. Returns what went wrong, or null. */
    suspend fun cut(d: Draft, x: Float, y: Float): String? = reading.withLock {
        val r = try { Tagger.tapped(context, d.source, x, y) } catch (_: IOException) { return AppModel.NO_SPACE }
        // Another piece, so another guess, unless the name was theirs.
        if (r?.cutout != null) edit(d.id) { copy(category = r.category ?: category, name = if (name == Draft(source, color = color, category = category).named().name) "" else name).fill(r) }
        sweep()
        if (r?.cutout == null) "Nothing to cut out there. Try the middle of the piece." else null
    }

    fun merge(source: File) {
        val i = app.drafts.indexOfFirst { it.source == source }
        val whole = app.drafts.getOrNull(i)?.whole ?: return
        app.drafts.removeAll { it.source == source }
        app.drafts.add(i, Draft(source).fill(whole))
        tidy()
    }

    fun addAll() = add(app.drafts.filter { it.ready }.map { it.id })

    /** A piece leaves the list only once it is in the closet, on disk. */
    fun add(ids: List<String>) = app.scope.launch {
        saving.withLock {
            val mine = batch; val since = app.closet.wipes
            var stop: String? = null
            for (id in ids) {
                val d = app.drafts.find { it.id == id } ?: continue
                val picture = d.picture ?: continue; val category = d.category ?: continue
                val bytes = try { withContext(Dispatchers.IO) { picture.readBytes() } } catch (_: IOException) { edit(id) { copy(problem = UNREADABLE, result = null) }; continue }
                val item = Item(d.name.ifBlank { category.singular }, category, d.color, d.warmth, d.closed, campusOK = d.campusOK)
                val n = app.closet.add(listOf(item to bytes), picture.extension, since)
                if (mine != batch) return@launch
                if (n != 1) { stop = if (n == null) AppModel.NO_SPACE else FULL; break }
                used += d.source
                app.drafts.removeAll { it.id == id }
                added += item.id
            }
            if (stop != null) app.toast = Toast(stop)
            finish()
            tidy()
        }
    }

    fun discard() {
        isDone = isOpen
        batch++
        coming = 0
        app.drafts.clear()
        tidy()
    }

    /** Every photo and cutout, now and again once a photo being read has finished. */
    suspend fun wipe() {
        close()
        app.arrived = emptySet()
        batch++
        coming = 0
        app.drafts.clear()
        withContext(Dispatchers.IO) { folder.deleteRecursively() }
        reading.withLock { withContext(Dispatchers.IO) { folder.deleteRecursively() } }
    }

    private fun tidy() = app.scope.launch { reading.withLock { sweep() } }

    private suspend fun sweep() {
        val wanted = app.drafts.flatMap { it.files }.toSet()
        withContext(Dispatchers.IO) { leftovers(folder, wanted, settled.toSet()).forEach { it.delete() } }
    }

    companion object {
        const val FULL = "Your closet is full at ${Data.FREE_LIMIT} pieces."
        private const val UNREADABLE = "Couldn't read this photo."
        const val SHOT = "shot-"

        /**
         * Files no draft uses. A camera photo gets an hour to come back,
         * because the camera can outlive CLO on a small phone and hand it over after a restart.
         */
        fun leftovers(folder: File, wanted: Set<File>, settled: Set<File>, now: Long = System.currentTimeMillis()): List<File> =
            folder.listFiles().orEmpty().filter { f ->
                f !in wanted && !(f.name.startsWith(SHOT) && f !in settled && f.lastModified() > now - 3_600_000)
            }
    }
}

/** The sheet behind every + in the app. It asks for photos, then grows to check them. Always there, so the camera has something to come back to. */
@Composable
fun AddFlow(app: AppModel) {
    val work = app.adding
    var shot by rememberSaveable { mutableStateOf<String?>(null) }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        shot?.let { work.shotDone(File(it), ok) }
        shot = null
        if (ok) work.isOpen = true
    }
    val choose = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(20)) { if (it.isNotEmpty()) { work.read(it); work.isOpen = true } }
    val onChoose = { choose.launch(PickVisualMediaRequest(ImageOnly)) }
    val onShoot = {
        val file = work.shot()
        shot = file.path
        try { camera.launch(FileProvider.getUriForFile(app.context, "${app.context.packageName}.share", file)) }
        catch (_: android.content.ActivityNotFoundException) { work.shotDone(file, false); app.toast = Toast("No camera app on this phone.") }
    }
    if (work.isOpen) Sheet("Add pieces", work::land, full = !work.isEmpty || work.isDone) { close ->
        LaunchedEffect(work.isDone) { if (work.isDone) close() }
        Box {
            // Stays while the sheet slides away after the last piece.
            if (work.isEmpty && !work.isDone) Ask(app, onShoot, onChoose) else Review(app, onChoose)
            ToastView(app.toast, { app.toast = null }, Modifier.align(Alignment.BottomCenter))
        }
    }
}

@Composable
private fun Ask(app: AppModel, onShoot: () -> Unit, onChoose: () -> Unit) {
    val items = app.closet.data.items; val left = Data.FREE_LIMIT - items.size
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Space.Screen).padding(bottom = Space.L), Arrangement.spacedBy(14.dp)) {
        // Until they have added a piece of their own.
        if (items.none { !it.sample }) Demo()
        Column(verticalArrangement = Arrangement.spacedBy(Space.Xs)) {
            CloText(app.addCategory?.let { "Add ${it.addPhrase}" } ?: "Add pieces", CloType.Heading, CloColor.Walnut, Modifier.semantics { heading() })
            CloText("Lay them flat with space between them. A few at once is fine.", CloType.Body, CloColor.Oak)
        }
        Column(Modifier.fillMaxWidth().padding(top = Space.Xs), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            if (left <= 5) CloText(if (left > 0) "${count(left, "spot")} left in your closet." else "${Drafts.FULL} Delete one to add another.", CloType.Label)
            if (left > 0) {
                FilledButton("Take a photo", onShoot, icon = R.drawable.ic_camera)
                OutlineButton("Choose from photos", onChoose, icon = R.drawable.ic_photos)
            }
            CloText(if (app.cloud.isLinked) "Photos back up to your account." else "Photos stay on this phone.", CloType.Caption, CloColor.Oak)
        }
    }
}

@Composable
private fun Review(app: AppModel, onChoose: () -> Unit) {
    val drafts = app.drafts; val work = app.adding
    var editing by remember { mutableStateOf<kotlin.Pair<String, Boolean>?>(null) }
    Column(Modifier.fillMaxSize().padding(horizontal = Space.Screen).padding(bottom = Space.M), Arrangement.spacedBy(14.dp)) {
        ScreenHeader("Add pieces", subtitle = "Check each one, then add") {
            if (drafts.any { it.ready }) PillButton("Add all", { work.addAll() }, dark = true)
        }
        LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.M)) {
            itemsIndexed(drafts, key = { _, d -> d.id }) { i, d ->
                Column(verticalArrangement = Arrangement.spacedBy(Space.S)) {
                    if (d.whole != null && drafts.getOrNull(i - 1)?.source != d.source) SplitNote(drafts.count { it.source == d.source }, (d.source !in work.used)) { work.merge(d.source) }
                    DraftRow(d, work, { editing = d.id to false }, { editing = d.id to true }) { work.add(listOf(d.id)) }
                }
            }
            if (work.coming > 0) item { CloText("${count(work.coming, "more photo")} to open…", CloType.Label, CloColor.Oak) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlineButton("More photos", onChoose, Modifier.weight(1f), icon = R.drawable.ic_plus)
            OutlineButton("Discard all", work::discard, Modifier.weight(1f))
        }
    }
    editing?.let { (id, picking) -> drafts.find { it.id == id }?.let { DraftSheet(it, work, picking) { editing = null } } }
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
    Cabinet(Modifier.size(96.dp, 118.dp).press(d.result != null, onClick = onOpen).semantics { contentDescription = "Edit details" }, radius = Radius.Small) {
        val picture = d.picture
        when {
            picture != null -> Garment(picture, Modifier.fillMaxSize().padding(start = 10.dp, end = 10.dp, top = 16.dp, bottom = 10.dp), small = true)
            d.problem != null -> CloIcon(R.drawable.ic_warning, modifier = Modifier.align(Alignment.Center))
            else -> Spinner(Modifier.align(Alignment.Center))
        }
    }
    Column(Modifier.weight(1f), Arrangement.spacedBy(Space.Xs)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Field(d.name, { work.edit(d.id) { copy(name = it) } }, "Name", CloType.Button, Modifier.weight(1f).heightIn(min = 40.dp))
            Box(Modifier.size(44.dp).press(sink = 0.88f) { work.remove(d) }.semantics { contentDescription = "Remove" }, Alignment.Center) {
                CloIcon(R.drawable.ic_trash, CloColor.Oak)
            }
        }
        Menu(Category.entries.map { c -> MenuItem(c.singular, selected = c == d.category) { work.edit(d.id) { copy(category = c).named() } } }) { open ->
            Row(
                Modifier.press(onClick = open).background(CloColor.Beige.copy(alpha = 0.7f), CircleShape).heightIn(min = 36.dp).padding(horizontal = Space.M),
                Arrangement.spacedBy(Space.Xs), Alignment.CenterVertically,
            ) {
                val color = if (d.category == null) CloColor.Danger else CloColor.Walnut
                CloText(d.category?.singular ?: "Select category", CloType.Label, color)
                CloIcon(R.drawable.ic_up_down, color, 15.dp)
            }
        }
        if (d.problem != null) CloText(d.problem, CloType.Caption, CloColor.Danger)
        else if (d.result != null && d.result.cutout == null) CloText("Background kept. Tap the piece, or use a plainer photo.", CloType.Small, CloColor.Oak)
        Row(Modifier.padding(top = Space.Xs), Arrangement.spacedBy(Space.S)) {
            if (d.problem != null) SmallButton("Retry", R.drawable.ic_retry, { work.retry(d) }, false, true)
            else if (d.whole == null && d.result != null) SmallButton("Pick piece", null, onPick, false, true)
            SmallButton("Add", R.drawable.ic_check, onAdd, true, d.ready)
        }
    }
}

@Composable
private fun SmallButton(title: String, icon: Int?, onClick: () -> Unit, dark: Boolean, enabled: Boolean) {
    val color = if (dark) CloColor.Cream else CloColor.Walnut
    Row(
        Modifier.press(enabled, onClick = onClick).clip(CircleShape).background(if (!dark) CloColor.Cream else if (enabled) CloColor.Walnut else CloColor.Tan).border(1.dp, if (dark) CloColor.Cream.copy(alpha = 0f) else CloColor.Tan, CircleShape)
            .heightIn(min = 40.dp).padding(horizontal = 14.dp),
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
                { work.edit(d.id) { copy(chosenWarmth = it) } }, { work.edit(d.id) { copy(closed = it) } }, { work.edit(d.id) { copy(campusOK = it) } },
            )
        }
    }
}

/** The whole photo. A tap cuts out what is under it, for when CLO chose the wrong thing. */
@Composable
private fun PickPiece(d: Draft, work: Drafts, onPicked: () -> Unit) {
    var photo by remember { mutableStateOf<ImageBitmap?>(null) }
    var at by remember { mutableStateOf<Offset?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(d.source) { photo = withContext(Dispatchers.IO) { Tagger.open(d.source, 1400)?.asImageBitmap() } }
    LaunchedEffect(at) { at?.let { p -> problem = work.cut(d, p.x, p.y); if (problem == null) onPicked() else at = null } }
    photo?.let { p ->
        Box(Modifier.fillMaxWidth(), Alignment.Center) {
            Image(p, "The photo. Tap a piece to cut it out.", Modifier.heightIn(max = 520.dp).clip(RoundedCornerShape(Radius.Card)).pointerInput(p) {
                detectTapGestures { if (at == null) { problem = null; at = Offset(it.x / size.width, it.y / size.height) } }
            })
            if (at != null) Box(Modifier.background(CloColor.Cream, CircleShape).padding(Space.M)) { Spinner() }
        }
    }
    problem?.let { CloText(it, CloType.Label.normal, CloColor.Danger) }
}
