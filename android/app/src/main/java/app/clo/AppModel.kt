package app.clo

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.clo.kit.Toast
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

enum class Screen { Today, Closet, Add, You }

/** What the app is showing. Outlives the activity, so unsaved drafts survive a text size change. */
class AppModel private constructor(val context: Context) {
    val closet = Closet.of(context)
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    var screen by mutableStateOf(Screen.Today)
    /** Set when another screen sends the person to Add for a missing piece. */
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
    var toast by mutableStateOf<Toast?>(null)
    val history = mutableStateListOf<kotlin.Pair<Outfit, Set<Category>>>()

    init { week = MorningStore.load(context) }

    fun showToday() {
        rackDay = today
        screen = Screen.Today
    }

    fun add(category: Category? = null) {
        addCategory = category
        screen = Screen.Add
    }

    /** Starts a new day from its plan, or from what the reminder or the widget already said. */
    fun rollDay() {
        today = LocalDate.now()
        if (rackDay < today) rackDay = today
        val d = closet.data
        if (d.day == today.toString()) return
        history.clear()
        val plan = d.plans.find { it.day == today }
        val promised = week.find { it.date == today }?.outfit.orEmpty()
        val choice = when {
            plan != null -> Choice.wearing(plan.pieces(d.items))
            d.morning.promised && promised.isNotEmpty() -> Choice.showing(promised)
            else -> Choice()
        }
        closet.change { copy(day = today.toString(), shuffles = 0, choice = choice) }
    }

    fun wipe() {
        closet.wipe()
        adding.discard()
        history.clear()
        addCategory = null
        toast = null
        showToday()
        Morning.sync(this)
    }

    companion object {
        private var shared: AppModel? = null
        fun of(context: Context) = shared ?: AppModel(context.applicationContext).also { shared = it }
    }
}
