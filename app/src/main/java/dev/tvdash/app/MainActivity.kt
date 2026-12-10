package dev.tvdash.app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout

/**
 * TV Home: the TV's home screen (docs/home.html) plus the existing dashboards (index.html …),
 * all in one full-screen WebView.
 *
 * Remote keys:
 * - Home: always comes back to home.html.
 * - Back: handled by the page (closes panels). On another page, holding Back ~1s goes home.
 * - Play/Pause: sent to the page as Space.
 */
class MainActivity : Activity() {

    private lateinit var web: WebView
    private lateinit var photo: PhotoSurface
    private lateinit var bridge: HomeBridge
    private val handler = Handler(Looper.getMainLooper())

    private val baseUrl: String = BuildConfig.DASHBOARD_URL.let { if (it.isBlank() || it.endsWith("/")) it else "$it/" }
    private val localBase = "file:///android_asset/"
    private val remoteHost: String? = Uri.parse(baseUrl).host
    private var usingLocal = baseUrl.isBlank()

    /** The home page is reloaded at most this often, so coming back from an app is instant. */
    private val homeReloadMs = 3 * 60 * 60 * 1000L
    private var loadedAt = 0L
    private var backDownAt = 0L

    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // the background photo is drawn at full panel resolution behind a transparent WebView
        photo = PhotoSurface(this)
        web = WebView(this)
        web.setBackgroundColor(Color.TRANSPARENT)
        val root = FrameLayout(this).apply { setBackgroundColor(Color.parseColor("#0B0F1A")) }
        val full = FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
        root.addView(photo, full)
        root.addView(web, FrameLayout.LayoutParams(full))
        setContentView(root)

        bridge = HomeBridge(this, { on -> keepAwake(on) }, { f -> photo.show(f) })
        web.addJavascriptInterface(bridge, "TVHome")

        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = false
            cacheMode = WebSettings.LOAD_DEFAULT
            useWideViewPort = true
            loadWithOverviewMode = true
            // offline copy in the APK reads its JSON files from file:///android_asset/
            allowFileAccess = true
            allowFileAccessFromFileURLs = true
        }

        web.webChromeClient = WebChromeClient()
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                val u = request.url
                if (u.host == HomeBridge.HOST) return bridge.serve(u.path ?: "")
                return null
            }
            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) useLocal()
            }
            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame && response.statusCode >= 400) useLocal()
            }
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val url = request.url
                val allowed = url.scheme == "file" || (remoteHost != null && url.host == remoteHost)
                return !allowed
            }
            override fun onPageFinished(view: WebView, url: String) {
                keepAwake(!isHomePage(url))
                if (!isHomePage(url)) photo.show(null)
            }
        }

        openPage(if (intent?.getStringExtra(EXTRA_VIEW) == "dashboard") "index.html" else "home.html")
        intent?.getStringExtra(EXTRA_VIEW)?.let { v -> handler.postDelayed({ showView(v) }, 1500) }
        web.requestFocus()
    }

    private fun isHomePage(url: String?) = url != null && url.contains("home.html")

    private fun openPage(page: String) {
        loadedAt = SystemClock.elapsedRealtime()
        if (usingLocal) {
            web.loadUrl(localBase + page)
        } else {
            web.loadUrl(baseUrl + page + "?t=" + System.currentTimeMillis() / 60000)
        }
    }

    private fun useLocal() {
        if (usingLocal) return
        usingLocal = true
        val page = Uri.parse(web.url ?: "").lastPathSegment ?: "home.html"
        web.loadUrl(localBase + page)
        // try the online version again later
        handler.postDelayed({ usingLocal = baseUrl.isBlank() }, 10 * 60 * 1000L)
    }

    private fun keepAwake(on: Boolean) {
        if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun showView(view: String) {
        web.evaluateJavascript("window.tvShow && window.tvShow(${org.json.JSONObject.quote(view)});", null)
    }

    private fun goHome(view: String?) {
        if (!isHomePage(web.url) || SystemClock.elapsedRealtime() - loadedAt > homeReloadMs) {
            openPage("home.html")
            if (view != null) handler.postDelayed({ showView(view) }, 1500)
        } else {
            showView(view ?: "home")
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val view = intent.getStringExtra(EXTRA_VIEW)
        if (view == "dashboard") { openPage("index.html"); return }
        val fromHome = intent.hasCategory(Intent.CATEGORY_HOME) || intent.getBooleanExtra(EXTRA_FROM_HOME_KEY, false)
        if (fromHome || view != null) goHome(view)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        when (event.keyCode) {
            KeyEvent.KEYCODE_ESCAPE -> {
                if (event.action == KeyEvent.ACTION_UP) {
                    if (isHomePage(web.url)) web.evaluateJavascript("window.tvBack && window.tvBack();", null)
                    else goHome(null)
                }
                return true
            }

            KeyEvent.KEYCODE_BACK -> {
                when (event.action) {
                    KeyEvent.ACTION_DOWN -> {
                        if (event.repeatCount == 0) backDownAt = SystemClock.elapsedRealtime()
                        if (!isHomePage(web.url) && event.repeatCount > 0 &&
                            SystemClock.elapsedRealtime() - backDownAt > 1000) {
                            backDownAt = Long.MAX_VALUE / 2
                            goHome(null)
                        }
                    }
                    KeyEvent.ACTION_UP -> {
                        val held = SystemClock.elapsedRealtime() - backDownAt
                        if (held in 0..1000) {
                            // On the home page Back never leaves: this app is the home screen.
                            web.evaluateJavascript("window.tvBack && window.tvBack();", null)
                        }
                    }
                }
                return true
            }

            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> {
                web.dispatchKeyEvent(KeyEvent(event.action, KeyEvent.KEYCODE_SPACE))
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    @Suppress("DEPRECATION")
    private fun hideSystemUi() {
        window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                or View.SYSTEM_UI_FLAG_FULLSCREEN
                or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION)
    }

    override fun onResume() {
        super.onResume()
        hideSystemUi()
        web.onResume()
        web.resumeTimers()
        if (SystemClock.elapsedRealtime() - loadedAt > homeReloadMs) {
            openPage(if (isHomePage(web.url)) "home.html" else (Uri.parse(web.url ?: "").lastPathSegment ?: "home.html"))
        } else {
            web.evaluateJavascript("window.tvResume && window.tvResume();", null)
        }
    }

    override fun onPause() {
        web.onPause()
        super.onPause()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        web.destroy()
        photo.release()
        super.onDestroy()
    }

    companion object {
        const val EXTRA_VIEW = "view"
        const val EXTRA_FROM_HOME_KEY = "fromHomeKey"
    }
}
