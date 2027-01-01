package app.clo

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Paint
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.drawscope.inset
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import app.clo.kit.*
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A month of the wear diary, made to share. Never a score, a share of the closet or a streak. The same rules as Recap.swift. */
class Recap(val month: YearMonth, wears: List<Wear>, items: List<Item>, hidden: Set<Set<String>> = emptySet()) {
    data class Outfit(val pieces: List<Item>, val days: Set<LocalDate>) { val id get() = pieces.map { it.id }.toSet() }

    /** Different outfits, in the order the picture shows them. */
    val outfits: List<Outfit>
    val pieces: Int
    /** The piece of clothing worn on the most days. */
    val carried: String?
    val tones: List<Tone>
    val rainyDays: Int

    val isReady get() = outfits.size >= NEEDED
    val shown get() = outfits.take(6)

    init {
        // CLO's own pieces and deleted ones drop out. What is left has to be an outfit by itself.
        val mine = items.filter { !it.sample }.associateBy { it.id }
        val found = mutableListOf<Outfit>(); val rainy = mutableSetOf<LocalDate>()
        for (wear in wears.filter { YearMonth.from(it.day) == month }.sortedWith(compareBy({ it.day }, { it.itemIDs.sorted().joinToString("") }))) {
            val worn = wear.itemIDs.mapNotNull { mine[it] }; val kinds = worn.map { it.category }; val id = worn.map { it.id }.toSet()
            if (Category.Dress !in kinds && !(Category.Top in kinds && Category.Bottom in kinds) || id in hidden) continue
            if (wear.rained) rainy += wear.day
            val i = found.indexOfFirst { it.id == id }
            if (i >= 0) found[i] = found[i].copy(days = found[i].days + wear.day) else found += Outfit(worn, setOf(wear.day))
        }
        val all = found.flatMap { it.pieces }.associateBy { it.id }
        val days = all.keys.associateWith { id -> found.filter { id in it.id }.flatMap { it.days }.toSet().size }
        // Shoes and bags go with everything, so they would win every month.
        carried = all.values.filter { it.category.hangs }.sortedWith(compareBy({ -days.getValue(it.id) }, { it.category }, { it.id })).firstOrNull()?.id?.takeIf { days.getValue(it) > 1 }
        tones = all.values.mapNotNull { p -> p.tones.firstOrNull()?.let { it to days.getValue(p.id) } }.groupBy({ it.first }, { it.second })
            .entries.sortedWith(compareBy({ -it.value.sum() }, { it.key.name })).take(3).map { it.key }
        // The most worn piece first, then whatever shows the most clothes not seen yet.
        val left = found.toMutableList(); val seen = mutableSetOf<String>()
        outfits = buildList {
            while (left.isNotEmpty()) {
                val next = left.maxWith(compareBy({ o -> if (isEmpty()) (if (carried != null && carried in o.id) 1 else 0) else (o.id - seen).size }, { it.days.size }, { -left.indexOf(it) }))
                left -= next; add(next); seen += next.id
            }
        }
        pieces = all.size
        rainyDays = rainy.size
    }

    val name: String get() = month.format(DateTimeFormatter.ofPattern("MMMM", Locale.ENGLISH))
    val title: String get() = month.format(DateTimeFormatter.ofPattern("MMMM yyyy", Locale.ENGLISH))
    /** The pieces are said only when it is something to be proud of. */
    val headline get() = listOf("${outfits.size} outfits", if (outfits.size > pieces) "from $pieces pieces" else "in $name")
    val line: String?
        get() {
            if (rainyDays > 0) return if (rainyDays == 1) "Dressed for a rainy day" else "Dressed for $rainyDays rainy days"
            val names = tones.map { it.name.lowercase() }
            return if (names.isEmpty()) null else "Mostly " + if (names.size == 1) names[0] else names.dropLast(1).joinToString(", ") + " and " + names.last()
        }

    /** For a screen reader: what the picture says, and what it only shows. */
    val spoken: String
        get() {
            val kept = outfits.firstNotNullOfOrNull { o -> o.pieces.find { it.id == carried } }?.let { "${it.name} carried $name" }
            return (listOf(title) + headline + listOfNotNull(line, kept, tones.takeIf { it.isNotEmpty() }?.joinToString(", ", "Colours: ") { it.name })).joinToString(", ")
        }

    /** The first outfit hangs in the middle of a row of three, where its tag has room. */
    val arranged get() = shown.let { if (it.size == 3 || it.size > 4) listOf(it[1], it[0]) + it.drop(2) else it }

    companion object {
        const val NEEDED = 3

        /** The month that just ended, for its first days after. */
        fun fresh(d: Data, today: LocalDate = LocalDate.now()): Recap? {
            if (today.dayOfMonth > 3) return null
            return Recap(YearMonth.from(today).minusMonths(1), d.wears, d.items).takeIf { it.isReady && d.recapSeen < it.month.toString() }
        }

        /** This month first, then finished months that have enough, newest first. */
        fun all(d: Data, today: LocalDate = LocalDate.now()): List<Recap> {
            val now = YearMonth.from(today)
            return listOf(Recap(now, d.wears, d.items)) + d.wears.map { YearMonth.from(it.day) }.filter { it < now }.distinct().sortedDescending().map { Recap(it, d.wears, d.items) }.filter { it.isReady }
        }
    }
}

// Picture

/** Where things are on the 360 x 640 picture. The same numbers as Recap.swift. */
object RecapLayout {
    fun cabinet(n: Int) = Rect(Offset(25f, if (n > 3) 196f else 238f), Size(310f, if (n > 3) 306f else 213f))

    /** One place for each outfit, a row at a time. */
    fun cells(n: Int): List<Rect> {
        val box = cabinet(n).let { Rect(it.left + 12, it.top + 5, it.right - 12, it.bottom - 5) }
        val rows = if (n > 3) listOf((n + 1) / 2, n / 2) else listOf(n); val tall = box.height / rows.size
        return rows.flatMapIndexed { r, count ->
            val wide = box.width / max(count, 2)
            List(count) { Rect(Offset(box.left + it * wide, box.top + r * tall), Size(wide, tall)) }
        }
    }
}

/** Drawn at 3 pixels a unit, so `dp` is the same unit as the layout. */
fun recapPicture(context: Context, closet: Closet, recap: Recap, night: Boolean): Bitmap = Picture.of(360, 640, 3f) {
    fun u(v: Float) = v * density
    fun Rect.px() = Rect(u(left), u(top), u(right), u(bottom))
    val shown = recap.arranged; val cells = RecapLayout.cells(shown.size); val box = RecapLayout.cabinet(shown.size); val frame = box.px()
    val ink = if (night) CloColor.Cream else CloColor.Walnut
    drawRect(if (night) CloColor.Night else CloColor.Cream)
    if (night) drawRect(Brush.radialGradient(listOf(CloColor.NightGlow, CloColor.NightGlow.copy(alpha = 0f)), Offset(size.width / 2, size.height * 0.54f), u(270f)))

    val font = context.resources.getFont(R.font.dm_sans)
    fun paint(sp: Float, weight: Int, color: Color, spacing: Float = 0f) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = font; fontVariationSettings = "'wght' $weight"; textSize = u(sp); this.color = color.toArgb(); letterSpacing = spacing
    }
    fun write(text: String, x: Float, base: Float, p: Paint) = drawIntoCanvas { it.nativeCanvas.drawText(text, u(x), u(base), p) }
    /** Shrinks to fit rather than running off the picture. */
    fun centre(text: String, base: Float, p: Paint, widest: Float = 320f) {
        val w = p.measureText(text) / density
        if (w > widest) p.textSize *= widest / w
        write(text, 180 - p.measureText(text) / density / 2, base, p)
    }
    centre(recap.title, box.top - 110, paint(15f, 600, if (night) CloColor.Brass else CloColor.Oak))
    recap.headline.forEachIndexed { i, t -> centre(t, box.top - 66 + i * 41, paint(35f, 700, ink, -0.04f)) }

    // The cabinet, with its shadow underneath.
    val round = Path().apply { addRoundRect(RoundRect(frame, CornerRadius(Radius.Cabinet.toPx()))) }
    drawIntoCanvas {
        it.nativeCanvas.drawRoundRect(frame.left, frame.top, frame.right, frame.bottom, Radius.Cabinet.toPx(), Radius.Cabinet.toPx(), Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = CloColor.Walnut.toArgb(); setShadowLayer(u(12f), 0f, u(7f), Color.Black.copy(alpha = if (night) 0.5f else 0.25f).toArgb())
        })
    }
    clipPath(round) { inset(frame.left, frame.top, size.width - frame.right, size.height - frame.bottom) { wood(); lightStrip() } }
    val edge = u(5f)
    drawRoundRect(Brush.verticalGradient(WoodTone.Frame, frame.top, frame.bottom), frame.topLeft + Offset(edge / 2, edge / 2), Size(frame.width - edge, frame.height - edge), CornerRadius(Radius.Cabinet.toPx() - edge / 2), style = Stroke(edge))
    // The frame is as dark as the night around it.
    if (night) drawRoundRect(CloColor.Oak.copy(alpha = 0.7f), frame.topLeft, frame.size, CornerRadius(Radius.Cabinet.toPx()), Stroke(u(1.5f)))

    for (y in cells.map { it.top }.distinct()) {
        drawRect(Color.Black.copy(alpha = 0.22f), Offset(u(box.left + 5), u(y + 26)), Size(u(box.width - 10), u(4f)))
        drawRect(Brush.verticalGradient(WoodTone.Rail, u(y + 22), u(y + 27)), Offset(u(box.left + 5), u(y + 22)), Size(u(box.width - 10), u(5f)))
    }
    shown.zip(cells).forEach { (outfit, cell) -> hang(Picture.cutouts(closet, outfit.pieces), Rect(cell.left + 4, cell.top + 22, cell.right - 4, cell.bottom - 2).px()) }

    // On top of everything, above the first outfit that has the piece.
    shown.indexOfFirst { recap.carried in it.id }.takeIf { recap.carried != null && it >= 0 }?.let { i ->
        val p = paint(9f, 600, CloColor.Cream); val text = "Carried ${recap.name}"; val w = p.measureText(text) / density + 14; val x = cells[i].center.x; val y = cells[i].top + 15
        rotate(-3f, Offset(u(x), u(y))) {
            drawIntoCanvas {
                it.nativeCanvas.drawRoundRect(u(x - w / 2), u(y - 10), u(x + w / 2), u(y + 10), u(5f), u(5f), Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = CloColor.Walnut.toArgb(); setShadowLayer(u(3f), 0f, u(2f), Color.Black.copy(alpha = 0.4f).toArgb())
                })
            }
            write(text, x - w / 2 + 7, y + 3.2f, p)
        }
    }

    val line = recap.line; val p = paint(13f, 600, ink); val dots = if (recap.tones.isEmpty()) 0f else 15 + (recap.tones.size - 1) * 11f; val gap = if (dots > 0 && line != null) 9f else 0f
    val room = 320 - dots - gap
    if (line != null) p.measureText(line).let { if (it / density > room) p.textSize *= room / (it / density) }
    var x = 180 - (dots + gap + (line?.let { p.measureText(it) / density } ?: 0f)) / 2; val y = box.bottom + 23
    recap.tones.forEachIndexed { i, t ->
        val at = Offset(u(x + 7.5f + i * 11), u(y))
        drawCircle(Color(0xFF000000 or t.hex.toLong()), u(7.5f), at)
        drawCircle(if (night) CloColor.Oak else CloColor.Tan, u(6.9f), at, style = Stroke(u(1.2f)))
    }
    x += dots + gap
    if (line != null) write(line, x, y + 4.6f, p)

    val mark = BitmapFactory.decodeResource(context.resources, R.drawable.logo_mark); val w = 22f * mark.width / mark.height; val letters = paint(17f, 300, ink, 0.26f)
    // The last letter's spacing would push the pair off centre.
    val from = 180 - (w + 6 + letters.measureText("CLO") / density - 4.4f) / 2; val top = box.bottom + 46
    drawFit(mark, Rect(from, top, from + w, top + 22).px())
    write("CLO", from + w + 6, top + 17, letters)
}

/** One outfit on a hanger, shoes at its feet. */
private fun DrawScope.hang(pieces: Map<Category, Cutout>, area: Rect) {
    fun box(x: Float, y: Float, w: Float, h: Float) = Rect(area.left + x * area.width, area.top + y * area.height, area.left + (x + w) * area.width, area.top + (y + h) * area.height)
    pieces[Category.Jacket]?.draw(this, box(0f, 0.07f, 0.5f, 0.46f), biasY = -1f)
    pieces[Category.Bottom]?.draw(this, box(0.16f, 0.46f, 0.68f, 0.53f), biasY = -1f)
    val w = min(area.width * 0.44f, 46.dp.toPx())
    inset(area.center.x - w / 2, area.top, size.width - area.center.x - w / 2, size.height - area.top - w * 0.38f) { hanger() }
    pieces[Category.Dress]?.draw(this, box(0.12f, 0.08f, 0.76f, 0.91f), biasY = -1f)
    pieces[Category.Top]?.draw(this, box(0.13f, 0.07f, 0.74f, 0.45f), biasY = -1f)
    pieces[Category.Shoes]?.draw(this, box(0.69f, 0.79f, 0.31f, 0.21f), 1f, 1f)
    pieces[Category.Bag]?.draw(this, box(0f, 0.73f, 0.25f, 0.27f), -1f, 1f)
}

// Screens

/** The picture before it is shared. Tapping an outfit leaves it out, and the numbers follow. */
@Composable
fun RecapSheet(app: AppModel, month: YearMonth, onClose: () -> Unit) {
    val context = LocalContext.current; val closet = app.closet; val scope = rememberCoroutineScope(); val touch = LocalHapticFeedback.current
    var day by rememberSaveable { mutableStateOf(false) }
    var hidden by rememberSaveable { mutableStateOf(emptySet<Set<String>>()) }
    val recap = remember(closet.data.wears, closet.data.items, hidden) { Recap(month, closet.data.wears, closet.data.items, hidden) }
    // The picture and what it was drawn from. Taps belong to it, and only one that is up to date can be shared.
    var drawn by remember { mutableStateOf<Triple<Bitmap, Recap, Boolean>?>(null) }
    LaunchedEffect(recap, day) { val light = day; drawn = Triple(withContext(Dispatchers.Default) { recapPicture(context, closet, recap, !light) }, recap, light) }
    val current = drawn?.takeIf { it.second === recap && it.third == day }?.first
    // Only a finished month counts as seen, and never an older one over a newer.
    LaunchedEffect(Unit) { if (month < YearMonth.now()) closet.change { if (month.toString() > recapSeen) copy(recapSeen = month.toString()) else this } }
    fun share(bitmap: Bitmap, close: () -> Unit) = scope.launch {
        // Its own file: an app that reads late must not get a newer picture.
        val folder = File(context.cacheDir, "share"); val now = System.currentTimeMillis(); val file = File(folder, "recap-$now.jpg")
        try {
            withContext(Dispatchers.IO) {
                folder.listFiles()?.filter { it.name.startsWith("recap-") && it.lastModified() < now - 3_600_000 }?.forEach { it.delete() }
                Closet.write(file, ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.JPEG, 94, it) }.toByteArray())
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
    Sheet(recap.name, onClose) { close ->
        Column(Modifier.fillMaxSize().padding(horizontal = Space.Screen).padding(bottom = Space.L), Arrangement.spacedBy(Space.M)) {
            ScreenHeader(recap.name) { PillButton("Done", close) }
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) {
                val k = min(maxWidth.value / 360, maxHeight.value / 640); val shape = RoundedCornerShape(Radius.Cabinet)
                Box(
                    Modifier.size((360 * k).dp, (640 * k).dp).shadow(12.dp, shape).clip(shape).background(if (day) CloColor.Cream else CloColor.Night)
                        .semantics { contentDescription = recap.spoken },
                ) {
                    drawn?.let { Image(it.first.asImageBitmap(), null, Modifier.fillMaxSize()) }
                    drawn?.second?.let { r -> r.arranged.zip(RecapLayout.cells(r.shown.size)) }.orEmpty().forEach { (outfit, cell) ->
                        Box(
                            Modifier.offset((cell.left * k).dp, (cell.top * k).dp).size((cell.width * k).dp, (cell.height * k).dp)
                                .clickable(null, null, current != null && recap.outfits.size > Recap.NEEDED, role = Role.Button) { touch.performHapticFeedback(HapticFeedbackType.ToggleOff); hidden = hidden + setOf(outfit.id) }
                                .semantics { contentDescription = "Leave out ${names(outfit.pieces)}" },
                        )
                    }
                }
            }
            Row(Modifier.fillMaxWidth().heightIn(min = Height.Tap), Arrangement.spacedBy(Space.S), Alignment.CenterVertically) {
                CloText(if (recap.outfits.size > Recap.NEEDED) "Tap an outfit to leave it out." else "A recap needs ${Recap.NEEDED} outfits.", CloType.Label.normal, CloColor.Oak, Modifier.weight(1f))
                if (hidden.isNotEmpty()) PillButton("Show all", { hidden = emptySet() })
            }
            Segments(listOf("Night", "Day"), if (day) 1 else 0, { day = it == 1 })
            FilledButton("Share", { current?.let { share(it, close) } }, icon = R.drawable.ic_share, enabled = current != null && recap.isReady)
        }
    }
}

/** On You: this month once something counts, then the finished ones. [hiding] is a month shown bigger elsewhere. */
@Composable
fun RecapRows(app: AppModel, hiding: YearMonth?, onOpen: (YearMonth) -> Unit) {
    val data = app.closet.data
    val recaps = remember(data.wears, data.items, app.today) { Recap.all(data, app.today) }.filter { it.outfits.isNotEmpty() && it.month != hiding }
    if (recaps.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        CloText("Your months", CloType.Button, modifier = Modifier.semantics { heading() })
        Column(Modifier.background(CloColor.Beige.copy(alpha = 0.6f), RoundedCornerShape(Radius.Cabinet)).padding(horizontal = Space.L)) {
            recaps.forEachIndexed { i, r ->
                if (i > 0) Line()
                Row(
                    (if (r.isReady) Modifier.press(sink = ROW) { onOpen(r.month) } else Modifier).fillMaxWidth().heightIn(min = 50.dp).padding(vertical = Space.Xs).semantics(mergeDescendants = true) {},
                    Arrangement.spacedBy(Space.S), Alignment.CenterVertically,
                ) {
                    CloText(if (r.month == YearMonth.from(app.today)) "${r.name} so far" else if (r.month.year == app.today.year) r.name else r.title, CloType.Body.medium)
                    CloText(if (r.isReady) "${r.outfits.size} outfits" else "${r.outfits.size} of ${Recap.NEEDED} outfits", CloType.Label.normal.copy(textAlign = TextAlign.End), CloColor.Oak, Modifier.weight(1f))
                    if (r.isReady) CloIcon(R.drawable.ic_forward, CloColor.Oak, 16.dp)
                }
            }
        }
    }
}

/** On Today for the first days of a month. */
@Composable
fun RecapNews(recap: Recap, onOpen: () -> Unit, onClose: () -> Unit) = Row(
    Modifier.fillMaxWidth().background(CloColor.Walnut, RoundedCornerShape(Radius.Button)), verticalAlignment = Alignment.CenterVertically,
) {
    Row(Modifier.weight(1f).press(sink = ROW, onClick = onOpen).heightIn(min = Height.Tap).padding(start = Space.L), Arrangement.spacedBy(Space.S), Alignment.CenterVertically) {
        CloText("Your ${recap.name} is ready.", CloType.Body.semibold, CloColor.Cream, Modifier.weight(1f))
        CloText("See it", CloType.Label.semibold, CloColor.Brass)
    }
    Box(Modifier.size(Height.Tap).press(sink = 0.88f, onClick = onClose).semantics { contentDescription = "Dismiss" }, Alignment.Center) { CloText("\u00D7", CloType.Heading, CloColor.Cream) }
}
