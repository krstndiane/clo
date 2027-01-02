package app.clo

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.net.HttpURLConnection
import java.net.URL
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.Locale
import kotlin.coroutines.resume
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject

data class Weather(
    val tempC: Double,
    val feelsC: Double,
    val humidity: Double = 0.0,
    /** First hour today with a 50%+ chance of rain. */
    val rainAt: Long? = null,
    val place: String? = null,
    val fetched: Long = System.currentTimeMillis(),
    /** Forecast days have no hour, just "rain likely". */
    val rainLikely: Boolean = false,
) {
    // ponytail: thresholds are guesses for Metro Manila, same as iOS; tune after interviews.
    val isHot get() = feelsC >= 30
    val isCool get() = feelsC < 22

    val rainText: String?
        get() = when {
            rainLikely -> "Rain likely"
            rainAt == null -> null
            rainAt <= System.currentTimeMillis() -> "Rain now"
            else -> "Rain at ${rainAt.time("h a")}"
        }

    val degrees get() = "${tempC.roundToInt()}°"
    val feelsText get() = "Feels like ${feelsC.roundToInt()}°"
    val summary get() = listOfNotNull(degrees, feelsText, "Humid".takeIf { humidity >= 70 }, rainText, place).joinToString(" · ")
    val symbol get() = when { rainText != null -> "rain"; isHot -> "sun"; isCool -> "cloud"; else -> "cloud_sun" }

    fun json(): JSONObject = JSONObject().put("tempC", tempC).put("feelsC", feelsC).put("humidity", humidity)
        .put("rainAt", rainAt).put("place", place).put("fetched", fetched).put("rainLikely", rainLikely)

    companion object {
        fun of(j: JSONObject) = Weather(
            j.getDouble("tempC"), j.getDouble("feelsC"), j.getDouble("humidity"), if (j.has("rainAt")) j.getLong("rainAt") else null,
            if (j.has("place")) j.getString("place") else null, j.getLong("fetched"), j.getBoolean("rainLikely"),
        )
    }
}

enum class WeatherMode(val title: String) { Auto("Live"), Hot("Hot"), Rainy("Rainy"), Mild("Mild") }

/** What the closet file keeps about the weather. */
data class Sky(
    val mode: WeatherMode = WeatherMode.Auto,
    val live: Weather? = null,
    /** Next 7 days and the last 2, for the planner. */
    val days: Map<LocalDate, Weather> = emptyMap(),
    val usesLocation: Boolean = false,
) {
    val current: Weather?
        get() = when (mode) {
            // Yesterday's "Rain at 4 PM" isn't about today. Offline, the forecast for the day is.
            WeatherMode.Auto -> LocalDate.now().let { today -> if (live?.fetched?.localDate == today) live else days[today] }
            WeatherMode.Hot -> Weather(33.0, 39.0, 75.0, place = "Set by you")
            WeatherMode.Rainy -> Weather(27.0, 30.0, 90.0, LocalDate.now().millis + 16 * 3_600_000, "Set by you")
            WeatherMode.Mild -> Weather(25.0, 25.0, 60.0, place = "Set by you")
        }

    /** Today uses live weather; other days use the daily forecast, or the manual override. */
    fun on(day: LocalDate): Weather? = when {
        day == LocalDate.now() -> current
        // A weather picked by hand is not about yesterday.
        mode == WeatherMode.Auto || day < LocalDate.now() -> days[day]
        // "Rain at 4 PM" is about today.
        else -> current?.let { if (it.rainAt != null) it.copy(rainAt = null, rainLikely = true) else it }
    }
}

/** Open-Meteo: free, no key. */
object Forecast {
    var loading by mutableStateOf(false)
        private set

    /** Manila until the person opts in to location; the target users are there. */
    suspend fun refresh(context: Context, closet: Closet, askedForLocation: Boolean = false) {
        val live = closet.data.sky.live; val wipes = closet.wipes
        if (!askedForLocation && live != null && System.currentTimeMillis() - live.fetched < 30 * 60_000) return
        loading = true
        try {
            var lat = 14.5995; var lon = 120.9842; var place: String? = "Manila"; var here: Location? = null
            val wanted = askedForLocation || closet.data.sky.usesLocation
            if (wanted) here = locate(context)
            here?.let { lat = it.latitude; lon = it.longitude; place = null }
            val (now, days) = withContext(Dispatchers.IO) { read(fetch(lat, lon), place) }
            // Asked before everything was deleted, so it isn't wanted any more.
            if (closet.wipes == wipes) closet.change { copy(sky = sky.copy(live = now, days = days, usesLocation = here != null)) }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // Offline: the last forecast stays.
        } finally {
            loading = false
        }
    }

    /** Coordinates are rounded to about 1 km before they leave the phone. */
    fun url(lat: Double, lon: Double) = "https://api.open-meteo.com/v1/forecast?latitude=%.2f&longitude=%.2f".format(Locale.ROOT, lat, lon) +
        "&current=temperature_2m,apparent_temperature,relative_humidity_2m&hourly=precipitation_probability" +
        "&daily=temperature_2m_max,apparent_temperature_max,precipitation_probability_max&forecast_days=7&past_days=2&timezone=auto"

    private fun fetch(lat: Double, lon: Double): String {
        val c = URL(url(lat, lon)).openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 10_000
        try { return c.inputStream.bufferedReader().readText() } finally { c.disconnect() }
    }

    fun read(text: String, place: String?, now: Long = System.currentTimeMillis()): kotlin.Pair<Weather, Map<LocalDate, Weather>> {
        val f = JSONObject(text)
        val zone = ZoneOffset.ofTotalSeconds(f.getInt("utc_offset_seconds"))
        val hours = f.getJSONObject("hourly")
        val times = hours.getJSONArray("time"); val chance = hours.getJSONArray("precipitation_probability")
        val endOfToday = now.localDate.plusDays(1).millis
        val rainAt = (0 until times.length()).firstNotNullOfOrNull { i ->
            LocalDateTime.parse(times.getString(i)).toInstant(zone).toEpochMilli()
                .takeIf { it > now - 3_600_000 && it < endOfToday && chance.optInt(i, 0) >= 50 }
        }
        val d = f.getJSONObject("daily")
        val dates = d.getJSONArray("time"); val max = d.getJSONArray("temperature_2m_max")
        val feels = d.getJSONArray("apparent_temperature_max"); val rain = d.getJSONArray("precipitation_probability_max")
        val days = (0 until dates.length()).filter { !max.isNull(it) && !feels.isNull(it) }.associate { i ->
            LocalDate.parse(dates.getString(i)) to Weather(max.getDouble(i), feels.getDouble(i), place = place, fetched = now, rainLikely = rain.optInt(i, 0) >= 50)
        }
        val c = f.getJSONObject("current")
        return Weather(c.getDouble("temperature_2m"), c.getDouble("apparent_temperature"), c.getDouble("relative_humidity_2m"), rainAt, place, now) to days
    }

    fun mayLocate(context: Context) = context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission")
    private suspend fun locate(context: Context): Location? {
        if (!mayLocate(context)) return null
        val manager = context.getSystemService(LocationManager::class.java)
        val providers = manager.getProviders(true)
        // A place from the last few hours is close enough for a forecast.
        providers.mapNotNull { manager.getLastKnownLocation(it) }.filter { System.currentTimeMillis() - it.time < 3 * 3_600_000 }.maxByOrNull { it.time }?.let { return it }
        val provider = listOf("fused", LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER).find { it in providers } ?: return null
        return withTimeoutOrNull(10_000) {
            suspendCancellableCoroutine { done ->
                val listener = object : LocationListener {
                    override fun onLocationChanged(l: Location) { manager.removeUpdates(this); if (done.isActive) done.resume(l) }
                    // Called on Android 9 and 10, where it has no default.
                    @Deprecated("Deprecated in Java") override fun onStatusChanged(p: String?, s: Int, e: Bundle?) {}
                    override fun onProviderEnabled(p: String) {}
                    override fun onProviderDisabled(p: String) {}
                }
                manager.requestLocationUpdates(provider, 0, 0f, listener, Looper.getMainLooper())
                done.invokeOnCancellation { manager.removeUpdates(listener) }
            }
        }
    }
}

fun Long.time(pattern: String): String =
    java.time.format.DateTimeFormatter.ofPattern(pattern, Locale.ENGLISH).format(java.time.Instant.ofEpochMilli(this).atZone(ZoneId.systemDefault()))
