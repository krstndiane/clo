package app.clo

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import app.clo.kit.*
import app.clo.kit.Settled
import app.clo.kit.swap
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT), SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT))
        super.onCreate(savedInstanceState)
        val app = AppModel.of(this)
        // Clears out photos left from last time.
        app.adding
        if (savedInstanceState == null) opened(intent)
        // Back after the system closed CLO.
        else savedInstanceState.getString("screen")?.let { name -> Screen.entries.find { it.name == name }?.let { app.screen = it } }
        if (savedInstanceState?.getBoolean("adding") == true) app.adding.isOpen = true
        setContent { Root(app) }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        AppModel.of(this).run { outState.putString("screen", screen.name); outState.putBoolean("adding", adding.isOpen) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        opened(intent)
    }

    /** Tapping a reminder or the widget always lands on today's outfit. */
    private fun opened(intent: Intent) {
        if (intent.action == TODAY) AppModel.of(this).run { rollDay(); showToday() }
        if (intent.action == Intent.ACTION_VIEW && intent.data?.scheme == "app.clo.signin" && intent.data?.host == "done") AppModel.of(this).finishGoogle(intent.data?.getQueryParameter("code"))
    }

    companion object {
        private const val TODAY = "app.clo.TODAY"
        fun today(context: Context): Intent = Intent(context, MainActivity::class.java).setAction(TODAY).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}

@Composable
private fun Root(app: AppModel) {
    val data = app.closet.data
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        app.rollDay()
        app.scope.launch { Forecast.refresh(app.context, app.closet) }
        // Notifications may have been switched in the system's settings.
        Morning.sync(app)
        app.scope.launch { app.cloud.listen(); app.keepUp() }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { Morning.sync(app); app.keepUp() }
    LaunchedEffect(app.today) { delay(app.today.plusDays(1).millis - System.currentTimeMillis() + 500); app.rollDay() }
    LaunchedEffect(data) { delay(1200); app.rollDay(); Morning.sync(app) }
    LaunchedEffect(app.closet.unsaved) { if (app.closet.unsaved) app.toast = Toast(AppModel.NO_SPACE) }
    CloScreen {
        if (data.onboarded) Tabs(app) else Box(Modifier.safeDrawingPadding()) {
            WelcomeScreen(app)
            ToastView(app.toast, { app.toast = null }, Modifier.align(Alignment.BottomCenter))
        }
        Restoring(app)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Tabs(app: AppModel) {
    val tabs = rememberSaveableStateHolder()
    BackHandler(app.screen != Screen.Today || app.rackDay != app.today) { app.showToday() }
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxWidth().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)).imePadding()) {
            AnimatedContent(app.screen, transitionSpec = { swap() }) { screen -> Settled { tabs.SaveableStateProvider(screen.name) {
                when (screen) {
                    Screen.Today -> TodayScreen(app)
                    Screen.Closet -> ClosetScreen(app)
                    Screen.Community -> CommunityScreen(app)
                    Screen.You -> YouScreen(app)
                }
            } } }
            ToastView(app.toast, { app.toast = null }, Modifier.align(Alignment.BottomCenter))
        }
        // The keyboard covers the bar.
        if (!WindowInsets.isImeVisible) Box(Modifier.background(TagBarColor).navigationBarsPadding()) {
            TagBar(
                listOf(TagEntry("Today", R.drawable.ic_today), TagEntry("Closet", R.drawable.ic_closet), TagEntry("Community", R.drawable.ic_community), TagEntry("You", R.drawable.ic_profile)),
                app.screen.ordinal, { app.screen = Screen.entries[it] }, { app.add() },
            )
        }
    }
    AddFlow(app)
}
