package dev.tvdash.app

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.provider.Settings
import android.text.TextUtils
import android.webkit.JavascriptInterface
import android.webkit.WebResourceResponse
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream

/**
 * What the home page (docs/home.html) can ask the TV for, as `window.TVHome`:
 * the list of installed apps, opening an app, the photos copied onto the TV, and settings.
 *
 * App pictures and photos are served to the page from the made-up address https://tvhome.local/…
 * (see [serve]), so the page never needs file access.
 */
class HomeBridge(
    private val activity: Activity,
    private val onKeepAwake: (Boolean) -> Unit,
    private val onShowPhoto: (File?) -> Unit,
) {

    private val pm: PackageManager = activity.packageManager
    private val iconCache = HashMap<String, ByteArray>()

    private fun launchables(): List<ResolveInfo> {
        val seen = HashSet<String>()
        val out = ArrayList<ResolveInfo>()
        for (cat in listOf(Intent.CATEGORY_LEANBACK_LAUNCHER, Intent.CATEGORY_LAUNCHER)) {
            val q = Intent(Intent.ACTION_MAIN).addCategory(cat)
            for (ri in pm.queryIntentActivities(q, 0)) {
                val p = ri.activityInfo.packageName
                if (p == activity.packageName || !seen.add(p)) continue
                out.add(ri)
            }
        }
        return out
    }

    /** JSON array of {pkg, label, tv} – tv is true for apps made for TV (they have a banner). */
    @JavascriptInterface
    fun apps(): String {
        val arr = JSONArray()
        for (ri in launchables()) {
            val p = ri.activityInfo.packageName
            val tv = pm.getLeanbackLaunchIntentForPackage(p) != null
            arr.put(JSONObject().put("pkg", p).put("label", ri.loadLabel(pm).toString()).put("tv", tv))
        }
        return arr.toString()
    }

    @JavascriptInterface
    fun launch(pkg: String): Boolean {
        val i = pm.getLeanbackLaunchIntentForPackage(pkg) ?: pm.getLaunchIntentForPackage(pkg) ?: return false
        return start(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    @JavascriptInterface
    fun openSettings(): Boolean = start(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))

    @JavascriptInterface
    fun openAppInfo(pkg: String): Boolean = start(
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$pkg"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    )

    /** Opens the stock Google TV / Xiaomi home screen and leaves it alone for a few minutes. */
    @JavascriptInterface
    fun openStockHome(): Boolean {
        HomeKeyService.allowStockHome(activity, 5)
        for (p in HomeKeyService.STOCK_HOMES) {
            val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).setPackage(p)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (pm.resolveActivity(i, 0) != null && start(i)) return true
        }
        return false
    }

    /** True when the Home-button helper (accessibility service) is switched on. */
    @JavascriptInterface
    fun homeKeyReady(): Boolean {
        val list = Settings.Secure.getString(activity.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
        val me = ComponentName(activity, HomeKeyService::class.java)
        val splitter = TextUtils.SimpleStringSplitter(':').apply { setString(list) }
        return splitter.any { ComponentName.unflattenFromString(it) == me }
    }

    /** URLs of the photos copied to the TV with scripts/tv_setup.sh (Android/data/dev.tvdash.app/files/photos). */
    @JavascriptInterface
    fun photos(): String {
        val arr = JSONArray()
        photoDir()?.listFiles()
            ?.filter { it.isFile && PHOTO_TYPES.containsKey(it.extension.lowercase()) }
            ?.sortedBy { it.name }
            ?.forEach { arr.put("https://$HOST/photo/" + android.net.Uri.encode(it.name)) }
        return arr.toString()
    }

    @JavascriptInterface
    fun keepAwake(on: Boolean) = activity.runOnUiThread { onKeepAwake(on) }

    /**
     * Shows a photo (by its file name, as in [photos]) full-screen at the panel's real resolution,
     * behind the page. An empty name clears it.
     */
    @JavascriptInterface
    fun showPhoto(name: String) {
        val n = android.net.Uri.decode(name.substringAfterLast('/'))
        val f = if (n.isBlank() || n.startsWith(".")) null else photoDir()?.let { File(it, n) }?.takeIf { it.isFile }
        onShowPhoto(f)
    }

    @JavascriptInterface
    fun version(): Int = 3

    private fun photoDir(): File? = activity.getExternalFilesDir("photos")

    private fun start(i: Intent): Boolean = try {
        activity.startActivity(i); true
    } catch (_: Exception) { false }

    /** Answers requests to https://tvhome.local/icon/<pkg> and /photo/<name>. */
    fun serve(path: String): WebResourceResponse? {
        val parts = path.trim('/').split('/', limit = 2)
        if (parts.size != 2) return null
        val name = android.net.Uri.decode(parts[1])
        return when (parts[0]) {
            "icon" -> icon(name)?.let { png(it) }
            "photo" -> {
                if (name.contains('/') || name.startsWith(".")) return null
                val f = File(photoDir() ?: return null, name)
                val type = PHOTO_TYPES[f.extension.lowercase()] ?: return null
                if (!f.isFile) null else WebResourceResponse(type, null, FileInputStream(f)).withCache()
            }
            else -> null
        }
    }

    private fun icon(pkg: String): ByteArray? = synchronized(iconCache) {
        iconCache[pkg]?.let { return it }
        val d: Drawable = try {
            pm.getApplicationBanner(pkg)
                ?: pm.getLeanbackLaunchIntentForPackage(pkg)?.let { pm.getActivityBanner(it) }
                ?: pm.getApplicationIcon(pkg)
        } catch (_: Exception) { return null }
        val isBanner = d.intrinsicWidth > d.intrinsicHeight * 1.3
        val w = if (isBanner) 320 else 192
        val h = if (isBanner) 180 else 192
        val bmp = if (d is BitmapDrawable && d.bitmap != null && d.intrinsicWidth >= w) {
            Bitmap.createScaledBitmap(d.bitmap, w, h, true)
        } else {
            Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also {
                val c = Canvas(it); d.setBounds(0, 0, w, h); d.draw(c)
            }
        }
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        return out.toByteArray().also { iconCache[pkg] = it }
    }

    private fun png(bytes: ByteArray) = WebResourceResponse("image/png", null, ByteArrayInputStream(bytes)).withCache()

    private fun WebResourceResponse.withCache() = apply {
        responseHeaders = mapOf("Cache-Control" to "max-age=86400", "Access-Control-Allow-Origin" to "*")
    }

    companion object {
        const val HOST = "tvhome.local"
        val PHOTO_TYPES = mapOf("jpg" to "image/jpeg", "jpeg" to "image/jpeg", "png" to "image/png", "webp" to "image/webp")
    }
}
