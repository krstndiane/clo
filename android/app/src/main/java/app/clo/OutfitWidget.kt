package app.clo

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import java.io.File
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Today's outfit on the home screen, read from the same week as the reminder. */
class OutfitWidget : AppWidgetProvider() {
    /**
     * Added, resized, updated or removed: all the same work, away from the main thread.
     * The week written down last is enough, so a widget added days later still moves on at midnight.
     */
    override fun onReceive(context: Context, intent: Intent) {
        val done = goAsync(); val app = AppModel.of(context)
        app.scope.launch {
            try {
                // Today has to keep to what the widget says.
                if (count(context) > 0 && app.closet.data.onboarded) app.closet.change { copy(morning = morning.copy(promised = true)) }.await()
                withContext(Dispatchers.IO) { Morning.woke(app.context) }
            } finally {
                done.finish()
            }
        }
    }

    companion object {
        private fun name(context: Context) = ComponentName(context, OutfitWidget::class.java)
        fun count(context: Context) = AppWidgetManager.getInstance(context).getAppWidgetIds(name(context)).size

        /** Reads and draws pictures, so never on the main thread. */
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(name(context))
            if (ids.isEmpty()) return
            // Nothing for today asks to open CLO.
            val day = MorningStore.load(context).find { it.date == LocalDate.now() && (it.uniform || it.isOutfit) }
            val look = day?.picture?.let { BitmapFactory.decodeFile(File(MorningStore.folder(context), it).path) }
            val wood = look?.let { Morning.card(null, 200, 160) }
            val small = views(context, day, look, wood, wide = false); val wide = views(context, day, look, wood, wide = true)
            for (id in ids) {
                val views = if (Build.VERSION.SDK_INT >= 31) RemoteViews(mapOf(SizeF(100f, 100f) to small, SizeF(200f, 100f) to wide))
                else if (manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) >= 200) wide else small
                manager.updateAppWidget(id, views)
            }
        }

        private fun views(context: Context, day: MorningDay?, look: Bitmap?, wood: Bitmap?, wide: Boolean) = RemoteViews(context.packageName, R.layout.widget_outfit).apply {
            setViewVisibility(R.id.art, if (look != null) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.note, if (look == null || wide) View.VISIBLE else View.GONE)
            if (look != null) {
                setImageViewBitmap(R.id.wood, wood)
                setImageViewBitmap(R.id.look, look)
            }
            setViewVisibility(R.id.day, if (day != null) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.symbol, if (day?.symbol != null) View.VISIBLE else View.GONE)
            if (day != null) {
                setTextViewText(R.id.weekday, day.date.format("EEEE"))
                setTextViewText(R.id.degrees, day.temperature.orEmpty())
                setImageViewResource(R.id.symbol, weatherIcon(day.symbol))
            }
            setTextViewText(R.id.reason, day?.reason ?: "Open CLO")
            setTextViewText(R.id.names, day?.names ?: "Your next outfits show up here.")
            setContentDescription(android.R.id.background, if (day != null) "${day.reason} ${day.names}" else "Open CLO for your outfit")
            setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(context, 0, MainActivity.today(context), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        }
    }
}
