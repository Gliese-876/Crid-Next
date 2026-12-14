package cn.crid.next

import android.animation.ValueAnimator
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.view.ViewTreeObserver
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.core.content.IntentCompat
import androidx.core.view.doOnPreDraw
import cn.crid.next.data.AppRepository
import cn.crid.next.platform.PlatformCoordinator
import cn.crid.next.ui.AppMotionHost
import cn.crid.next.ui.CridApp
import cn.crid.next.ui.LocalWindowGlassOrientation
import cn.crid.next.ui.WindowGlassOrientation
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private var repository by mutableStateOf<AppRepository?>(null)
    private lateinit var orientation: WindowGlassOrientation
    private var hasShownContent = false
    private var incoming by mutableStateOf<Uri?>(null)
    private var route by mutableStateOf("today")
    private var incomingDate by mutableStateOf<String?>(null)
    private var navigationToken by mutableIntStateOf(0)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        orientation = WindowGlassOrientation(this)
        lifecycleScope.launch {
            val loaded = AppRepository.load(applicationContext)
            repository = loaded
            // A cancelled first traversal may be waiting for an explicit draw request.
            window.decorView.postInvalidateOnAnimation()
            if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) warmGlass(loaded)
        }
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
        )
        window.isNavigationBarContrastEnforced = false
        if (savedInstanceState == null) receive(intent)
        else {
            route = savedInstanceState.getString("route") ?: "today"
            navigationToken = savedInstanceState.getInt("navigationToken")
            incoming = savedInstanceState.getString("incoming")?.let(Uri::parse)
            incomingDate = savedInstanceState.getString("incomingDate")
        }
        setContent {
            val view = LocalView.current
            val loaded = repository
            if (loaded == null) {
                // Window and Compose initialization overlap the disk read. Keep the system
                // starting window until we can draw the user's actual theme and timetable.
                DisposableEffect(view) {
                    val observer = view.viewTreeObserver
                    // The load itself releases the gate, even when the framework waits for
                    // the first frame before scheduling another composition.
                    val waiting = ViewTreeObserver.OnPreDrawListener { repository != null }
                    observer.addOnPreDrawListener(waiting)
                    onDispose {
                        val current = if (observer.isAlive) observer else view.viewTreeObserver
                        if (current.isAlive) current.removeOnPreDrawListener(waiting)
                        view.postInvalidateOnAnimation()
                    }
                }
            } else {
                CompositionLocalProvider(LocalWindowGlassOrientation provides orientation) {
                    AppMotionHost {
                        CridApp(loaded, incoming, {
                            incoming = null
                            // A handled share must not reopen its preview after configuration recreation.
                            setIntent(Intent(this, MainActivity::class.java).setAction(Intent.ACTION_MAIN).putExtra("route", route))
                        }, route, navigationToken, incomingDate)
                    }
                }
                DisposableEffect(view, loaded) {
                    val firstDraw = view.doOnPreDraw {
                        view.post {
                            if (!isDestroyed && !hasShownContent) {
                                hasShownContent = true
                                lifecycleScope.launch { runCatching { loaded.refreshHolidays() } }
                                PlatformCoordinator.refresh(this@MainActivity)
                            }
                        }
                    }
                    onDispose { firstDraw.removeListener() }
                }
            }
        }
    }
    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); setIntent(intent); navigationToken++; receive(intent) }
    override fun onSaveInstanceState(outState: Bundle) {
        outState.putString("route", route)
        outState.putInt("navigationToken", navigationToken)
        outState.putString("incoming", incoming?.toString())
        outState.putString("incomingDate", incomingDate)
        super.onSaveInstanceState(outState)
    }
    override fun onResume() {
        super.onResume()
        repository?.let(::warmGlass)
        if (hasShownContent) {
            PlatformCoordinator.refresh(this)
            lifecycleScope.launch { runCatching { repository?.refreshHolidays() } }
        }
    }
    private fun warmGlass(loaded: AppRepository) {
        if (loaded.state.value.settings.liquidGlassEnabled && ValueAnimator.areAnimatorsEnabled()) {
            orientation.start(lifecycleScope, display)
        }
    }
    override fun onPause() {
        orientation.stop()
        super.onPause()
    }
    private fun receive(intent: Intent) {
        route = intent.getStringExtra("route") ?: "today"
        incomingDate = intent.getStringExtra("date")
        val candidate = when(intent.action) {
            Intent.ACTION_SEND -> IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java) ?: intent.clipData?.getItemAt(0)?.uri
            Intent.ACTION_VIEW -> intent.data
            else -> null
        }
        // Only local content-provider files; an external URL never initiates an upload or download.
        incoming = candidate?.takeIf { it.scheme == "content" }
    }
}
