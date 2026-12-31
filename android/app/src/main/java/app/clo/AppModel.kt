package app.clo

import android.content.Context
import android.net.ConnectivityManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.clo.kit.Toast
import java.io.File
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

enum class Screen { Today, Closet, Community, You }

/** What the app is showing. Outlives the activity, so unsaved drafts survive a text size change. */
class AppModel private constructor(val context: Context) {
    val closet = Closet.of(context)
    val cloud = run {
        val prefs = context.getSharedPreferences("account", Context.MODE_PRIVATE)
        val notes = object : Notes {
            override fun get(key: String) = prefs.getString(key, null)
            override fun set(key: String, value: String?) = prefs.edit().putString(key, value).apply()
        }
        val neon = if (BuildConfig.NEON_AUTH_URL.isEmpty() || BuildConfig.NEON_API_URL.isEmpty()) null else Neon(BuildConfig.NEON_AUTH_URL, BuildConfig.NEON_API_URL, notes)
        Cloud(neon, closet, notes, BackupPhoto) { asset -> context.resources.openRawResource(Sample.pieces.first { it.asset == asset }.art).use { it.readBytes() } }
    }
    val feed = cloud.neon?.let { Feed(this, it) }
    /** Until CLO's own Google key is in, only while testing. */
    val hasGoogle get() = cloud.neon != null && BuildConfig.DEBUG
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    var screen by mutableStateOf(Screen.Today)
    /** Set when a shelf asks for the piece it's missing. */
    var addCategory by mutableStateOf<Category?>(null)
    /** Checked again whenever CLO comes back, so midnight moves everything on. */
    var today: LocalDate by mutableStateOf(LocalDate.now())
        private set
    /** The day on the Today rack. Later days are for planning. */
    var rackDay: LocalDate by mutableStateOf(LocalDate.now())
    /** What the reminder and the widget show for the next seven days. */
    var week by mutableStateOf(emptyList<MorningDay>())
    val drafts = mutableStateListOf<Draft>()
    val adding by lazy { Drafts(this) }
    /** Pieces that just came in, for Closet to show. */
    var arrived by mutableStateOf(emptySet<String>())
    var toast by mutableStateOf<Toast?>(null)
    val history = mutableStateListOf<kotlin.Pair<Outfit, Set<Category>>>()

    init { week = MorningStore.load(context) }

    fun showToday() {
        rackDay = today
        screen = Screen.Today
        adding.close()
    }

    fun add(category: Category? = null) {
        // Photos still being read keep the kind they were picked for.
        if (adding.isEmpty) addCategory = category
        adding.isOpen = true
    }

    /** Starts a new day from its plan, or from what the reminder or the widget already said. */
    fun rollDay() {
        // The reminder's button may have started the day already.
        if (today != LocalDate.now()) {
            history.clear()
            today = LocalDate.now()
            if (rackDay < today) rackDay = today
        }
        val d = closet.data
        if (d.day == today.toString()) return
        val plan = d.plans.find { it.day == today }
        val promised = week.find { it.date == today }?.outfit.orEmpty()
        val choice = when {
            plan != null -> Choice.wearing(plan.pieces(d.items))
            d.morning.promised && promised.isNotEmpty() -> Choice.showing(promised)
            else -> Choice()
        }
        closet.change { copy(day = today.toString(), shuffles = 0, choice = choice) }
    }

    /** Photos go up by themselves only where they are free. */
    fun keepUp() {
        if (!closet.data.onboarded || !cloud.isSignedIn) return
        val free = context.getSystemService(ConnectivityManager::class.java)?.isActiveNetworkMetered == false
        scope.launch { cloud.keepUp(free) }
    }

    /** Right after signing in. If this fails, or needs an answer, Backup in You picks it up. */
    suspend fun arrived() {
        try {
            if (cloud.connect() > 0) {
                rollDay()
                toast = Toast(BACK)
            }
        } catch (_: Exception) {}
    }

    fun finishGoogle(code: String?) = scope.launch {
        try { if (cloud.finishGoogle(code)) arrived() } catch (_: Exception) { toast = Toast("Google sign-in didn't work. Try again, or use a code.") }
    }

    fun wipe() = scope.launch {
        cloud.willWipe()
        if (!closet.wipe()) { toast = Toast("Couldn't delete everything. Try again."); return@launch }
        cloud.didWipe()
        launch { cloud.signOut() }
        week = emptyList()
        history.clear()
        addCategory = null
        toast = null
        showToday()
        withContext(Dispatchers.IO) { File(context.cacheDir, "share").deleteRecursively() }
        Morning.sync(this@AppModel).join()
        adding.wipe()
    }

    /** @return how many were added, or null when the phone is full. */
    suspend fun addSamples(samples: List<Sample>): Int? {
        val since = closet.wipes
        val art = withContext(Dispatchers.IO) { samples.map { s -> Item(s.name, s.category, s.color, s.warmth, sample = true, photoName = s.asset) to context.resources.openRawResource(s.art).use { it.readBytes() } } }
        return closet.add(art, "webp", since)
    }

    companion object {
        const val NO_SPACE = "Couldn't save. Your phone is out of space."
        private var shared: AppModel? = null
        fun of(context: Context) = shared ?: AppModel(context.applicationContext).also { shared = it }
    }
}
