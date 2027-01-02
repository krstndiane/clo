package app.clo

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import app.clo.kit.CloColor
import app.clo.kit.lightStrip
import app.clo.kit.wood
import app.clo.kit.Toast
import java.io.File
import java.io.IOException
import java.time.LocalDate
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/** One day's outfit, worked out ahead so the reminder and the widget say the same thing as Today. */
data class MorningDay(
    val date: LocalDate,
    /** "Light top for the heat." */
    val reason: String = "",
    /** "Blue oxford, wide denim, brown loafers" */
    val names: String = "",
    /** "31°" */
    val temperature: String? = null,
    val symbol: String? = null,
    /** Cutouts on clear, a file name in the morning folder. */
    val picture: String? = null,
    val outfit: Outfit = emptyMap(),
    val uniform: Boolean = false,
    val worn: Boolean = false,
) {
    /** Enough to go out in. A closet with only shoes isn't worth a reminder. */
    val isOutfit get() = Category.Dress in outfit || Category.Top in outfit && Category.Bottom in outfit
}

/** The outfit a reminder showed, carried by it so the button logs exactly that. */
data class Promise(val day: LocalDate, val ids: List<String>, val rained: Boolean) {
    constructor(d: MorningDay) : this(d.date, d.outfit.values.toList(), d.symbol == "rain")
}

object MorningStore {
    fun folder(context: Context) = File(context.filesDir, "morning")

    fun load(context: Context): List<MorningDay> =
        try { read(File(folder(context), "days.json").readText()) } catch (_: Exception) { emptyList() }

    /** Pictures first, then the list that names them, then whatever nothing names any more. */
    fun save(context: Context, days: List<MorningDay>) {
        Closet.write(File(folder(context), "days.json"), write(days).encodeToByteArray())
        val used = days.mapNotNull { it.picture } + "days.json"
        folder(context).listFiles()?.filter { it.name !in used }?.forEach { it.delete() }
    }

    fun write(days: List<MorningDay>) = JSONArray(days.map { d ->
        JSONObject().put("date", d.date.toString()).put("reason", d.reason).put("names", d.names).put("temperature", d.temperature).put("symbol", d.symbol)
            .put("picture", d.picture).put("outfit", JSONObject(d.outfit.mapKeys { it.key.raw })).put("uniform", d.uniform).put("worn", d.worn)
    }).toString()

    fun read(text: String) = JSONArray(text).map { getJSONObject(it) }.map { j ->
        fun text(k: String) = if (j.has(k)) j.getString(k) else null
        val o = j.getJSONObject("outfit")
        MorningDay(
            LocalDate.parse(j.getString("date")), j.getString("reason"), j.getString("names"), text("temperature"), text("symbol"), text("picture"),
            o.keys().asSequence().mapNotNull { k -> Category.of(k)?.let { it to o.getString(k) } }.toMap(), j.getBoolean("uniform"), j.getBoolean("worn"),
        )
    }
}

/** Works out the next seven days for the reminder and the widget. Everything stays on the phone. */
object Morning {
    fun days(d: Data, today: LocalDate = LocalDate.now(), weather: (LocalDate) -> Weather? = d.sky::on): List<MorningDay> {
        // Each day wears what it picked, so a week without opening CLO doesn't repeat one outfit.
        var items = d.items
        return (0L..6L).map { i ->
            val date = today.plusDays(i); val isToday = i == 0L
            val code = DressCode.of(date, d.codes); val w = weather(date)
            val day = MorningDay(date, temperature = w?.degrees, symbol = w?.symbol)
            if (code == DressCode.Uniform) return@map day.copy(reason = "Uniform day.", names = "Nothing to pick.", uniform = true)
            // A plan goes through the same dress code as Today will, or the reminder could promise sandals on a campus day.
            val plan = d.plans.find { it.day == date }?.pieces(items).orEmpty()
            val choice = if (isToday) d.choice else if (plan.isEmpty()) Choice() else Choice.wearing(plan)
            val r = Stylist.pick(items, w, choice.only(Stylist.allowed(items, code)), if (isToday) d.shuffles else 0, date, date, code, d.taste)
            val worn = Category.entries.mapNotNull { r.outfit[it] }
            val ids = worn.map { it.id }
            items = items.map { if (it.id in ids) it.copy(lastWorn = date.millis) else it }
            day.copy(
                reason = Stylist.reason(r.outfit, w, date, code, r.onlyBlocked, Stylist.allowed(items, code)), names = names(worn), outfit = r.outfit.mapValues { it.value.id },
                worn = isToday && worn.isNotEmpty() && worn.all { (it.lastWorn ?: 0) >= date.millis },
            )
        }
    }

    /** When each day's reminder is due. Uniform days, worn outfits and times already past stay quiet. */
    fun due(days: List<MorningDay>, minutes: Int, now: Long = System.currentTimeMillis()): List<kotlin.Pair<MorningDay, Long>> =
        days.filter { !it.uniform && !it.worn && it.isOutfit }.map { it to at(it.date, minutes) }.filter { it.second > now }

    private fun at(date: LocalDate, minutes: Int) =
        date.atTime(minutes / 60, minutes % 60).atZone(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()

    private val writing = Mutex()
    private var stuck = false

    /** Writes the week down and sets the alarms. Passes run one after another and each reads the closet as it is then. */
    fun sync(app: AppModel) = app.scope.launch {
        writing.withLock {
            val context = app.context; val d = app.closet.data; val wipes = app.closet.wipes
            if (!d.onboarded) return@withLock withContext(Dispatchers.IO) { erase(context) }.also { app.week = emptyList() }
            // Today rolls the day over first, or this would write yesterday's choice under today.
            if (d.day != LocalDate.now().toString()) return@withLock
            val week = try {
                withContext(Dispatchers.Default) {
                    days(d).map { draw(context, app.closet, d.items, it) }.also { if (it != app.week) MorningStore.save(context, it) }
                }
            } catch (_: IOException) {
                // The week already written down, its pictures and its alarms stay as they are.
                if (!stuck && !app.closet.unsaved) app.toast = Toast("Couldn't update your morning outfits. Your phone is out of space.")
                null
            }
            // Everything was deleted meanwhile. The pass that follows clears up.
            if (app.closet.wipes != wipes) return@withLock
            stuck = week == null
            val changed = week != null && week != app.week
            if (week != null) app.week = week
            val reminds = d.morning.on && allowed(context)
            withContext(Dispatchers.IO) {
                if (changed) OutfitWidget.refresh(context)
                arm(context, app.week, if (reminds) d.morning.minutes else null)
            }
            val promised = reminds || OutfitWidget.count(context) > 0
            app.closet.change { copy(morning = morning.copy(promised = promised)) }
        }
    }

    private fun draw(context: Context, closet: Closet, items: List<Item>, day: MorningDay): MorningDay {
        if (!day.isOutfit) return day
        val pieces = items.pick(Category.entries.mapNotNull { day.outfit[it] })
        val name = Stylist.fnv1a(pieces.joinToString { it.image }).toString(36) + ".png"
        val file = File(MorningStore.folder(context), name)
        if (!file.exists()) {
            val bytes = java.io.ByteArrayOutputStream()
            Picture.of(240, 320, 2f) { look(Picture.cutouts(closet, pieces)) }.compress(Bitmap.CompressFormat.PNG, 100, bytes)
            Closet.write(file, bytes.toByteArray())
        }
        return day.copy(picture = name)
    }

    private fun erase(context: Context) {
        MorningStore.folder(context).deleteRecursively()
        state(context).edit().clear().apply()
        arm(context, emptyList(), null)
        context.getSystemService(NotificationManager::class.java).cancelAll()
        OutfitWidget.refresh(context)
    }

    // Reminder

    private const val CHANNEL = "morning"
    private fun state(context: Context) = context.getSharedPreferences("morning", Context.MODE_PRIVATE)

    fun allowed(context: Context): Boolean {
        val m = context.getSystemService(NotificationManager::class.java)
        return m.areNotificationsEnabled() && m.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun wake(context: Context, code: Int) = PendingIntent.getBroadcast(
        context, code, Intent(context, MorningReceiver::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    /**
     * No exact-alarm permission. A sleeping phone only honours the first alarm, up to an hour late;
     * the second goes off within ten minutes on a phone that is awake, or as soon as it is picked up.
     */
    private fun arm(context: Context, days: List<MorningDay>, minutes: Int?) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        val next = minutes?.let { m -> due(days, m).firstOrNull { it.first.date.toString() != state(context).getString("sent", null) } }?.second
        if (next == null) { alarms.cancel(wake(context, 1)); alarms.cancel(wake(context, 2)) }
        else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, wake(context, 1))
            alarms.setWindow(AlarmManager.RTC_WAKEUP, next, 10 * 60_000, wake(context, 2))
        }
        // The widget moves on at midnight, without waking the phone for it.
        val today = LocalDate.now()
        if (OutfitWidget.count(context) > 0 && days.any { it.date >= today }) alarms.setWindow(AlarmManager.RTC, today.plusDays(1).millis, 10 * 60_000, wake(context, 3))
        else alarms.cancel(wake(context, 3))
    }

    private val claiming = Any()

    /** Both alarms ask before sending, and only the first is told yes. */
    fun claim(day: String, sent: () -> String?, mark: (String) -> Unit): Boolean = synchronized(claiming) {
        if (sent() == day) false else { mark(day); true }
    }

    /** An alarm, a restart, a clock change or a new widget. Sends today's outfit if it is due, then sets the next one. */
    fun woke(context: Context) {
        val prefs = Closet.of(context).data.morning; val days = MorningStore.load(context); val today = LocalDate.now()
        val minutes = prefs.minutes.takeIf { prefs.on && allowed(context) }
        val day = days.find { it.date == today }
        if (minutes != null && day != null && !day.uniform && !day.worn && day.isOutfit) {
            // A phone switched on at noon doesn't need the morning's outfit.
            val late = System.currentTimeMillis() - at(today, minutes)
            val state = state(context)
            if (late in 0..3 * 3_600_000L && claim(today.toString(), { state.getString("sent", null) }, { state.edit().putString("sent", it).commit() })) send(context, day)
        }
        arm(context, days, minutes)
        OutfitWidget.refresh(context)
    }

    private fun send(context: Context, day: MorningDay) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Morning outfit", NotificationManager.IMPORTANCE_DEFAULT))
        val open = PendingIntent.getActivity(context, 0, MainActivity.today(context), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val note = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_closet).setColor(CloColor.Walnut.toArgb())
            .setContentTitle(day.reason).setContentText(day.names).setStyle(Notification.BigTextStyle().bigText(day.names))
            .setContentIntent(open).setAutoCancel(true)
            // Yesterday's outfit is no use tomorrow.
            .setTimeoutAfter(day.date.plusDays(1).millis - System.currentTimeMillis())
        val promise = Promise(day)
        val wear = Intent(context, MorningReceiver::class.java).setAction(WEAR)
            .putExtra("day", promise.day.toString()).putExtra("ids", promise.ids.toTypedArray()).putExtra("rained", promise.rained)
        val tap = PendingIntent.getBroadcast(context, promise.day.toEpochDay().toInt(), wear, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        note.addAction(Notification.Action.Builder(Icon.createWithResource(context, R.drawable.ic_check), "Wearing it", tap).build())
        day.picture?.let { BitmapFactory.decodeFile(File(MorningStore.folder(context), it).path) }?.let { look ->
            val card = card(look, 400, 200)
            note.setLargeIcon(Icon.createWithBitmap(card(look, 96, 96)))
                .setStyle(Notification.BigPictureStyle().bigPicture(card).bigLargeIcon(null as Bitmap?).setSummaryText(day.names))
        }
        manager.notify(1, note.build())
    }

    const val WEAR = "app.clo.WEAR"

    /** The reminder's button. Logs without opening CLO. Call on the main thread. */
    @OptIn(ExperimentalCoroutinesApi::class)
    fun wear(context: Context, intent: Intent): Deferred<Boolean>? {
        val day = intent.getStringExtra("day") ?: return null; val ids = intent.getStringArrayExtra("ids") ?: return null
        val saved = Closet.of(context).change { wearing(Promise(LocalDate.parse(day), ids.toList(), intent.getBooleanExtra("rained", false))) }
        // On a full phone the reminder stays, to try again.
        saved.invokeOnCompletion { if (it == null && saved.getCompleted()) context.getSystemService(NotificationManager::class.java).cancel(1) }
        return saved
    }

    /** The outfit on lit wood. */
    fun card(look: Bitmap?, width: Int, height: Int): Bitmap = Picture.of(width, height, 2f) {
        wood()
        lightStrip()
        look?.let { drawFit(it, Rect(0f, 6.dp.toPx(), size.width, size.height)) }
    }
}

class MorningReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val done = goAsync()
        if (intent.action == Morning.WEAR) {
            val saved = Morning.wear(context.applicationContext, intent)
            if (saved == null) done.finish() else saved.invokeOnCompletion { done.finish() }
            return
        }
        Thread { try { Morning.woke(context.applicationContext) } finally { done.finish() } }.start()
    }
}
