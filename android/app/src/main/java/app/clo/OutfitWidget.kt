package app.clo

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import java.io.File
import java.time.LocalDate

/** Today's outfit on the home screen, read from the same week as the reminder. */
class OutfitWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = refresh(context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = refresh(context)
    // Sets the midnight alarm, and tells Today to keep to what the widget says.
    override fun onEnabled(context: Context) { Morning.sync(AppModel.of(context)) }
    override fun onDisabled(context: Context) { Morning.sync(AppModel.of(context)) }

    companion object {
        private fun name(context: Context) = ComponentName(context, OutfitWidget::class.java)
        fun count(context: Context) = AppWidgetManager.getInstance(context).getAppWidgetIds(name(context)).size

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(name(context))
            if (ids.isEmpty()) return
            // Nothing for today asks to open CLO.
            val day = MorningStore.load(context).find { it.date == LocalDate.now() && (it.uniform || it.isOutfit) }
            val small = views(context, day, wide = false); val wide = views(context, day, wide = true)
            for (id in ids) {
                val views = if (Build.VERSION.SDK_INT >= 31) RemoteViews(mapOf(SizeF(100f, 100f) to small, SizeF(200f, 100f) to wide))
                else if (manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) >= 200) wide else small
                manager.updateAppWidget(id, views)
            }
        }

        private fun views(context: Context, day: MorningDay?, wide: Boolean) = RemoteViews(context.packageName, R.layout.widget_outfit).apply {
            val look = day?.picture?.let { BitmapFactory.decodeFile(File(MorningStore.folder(context), it).path) }
            setViewVisibility(R.id.art, if (look != null) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.note, if (look == null || wide) View.VISIBLE else View.GONE)
            if (look != null) {
                setImageViewBitmap(R.id.wood, Morning.card(null, 200, 160))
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
