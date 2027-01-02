package dev.tvdash.learn;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.TextView;

/**
 * Một trang web toàn màn hình (BuildConfig.PAGE). Rời app là app tự đóng để trả bộ nhớ cho TV.
 *
 * Nút Back: trang tự xử lý (đóng thẻ, đóng bảng...). Ở màn hình ngoài cùng thì thoát app.
 */
public class MainActivity extends Activity {

    /** index.html: có gì đang mở để Back đóng lại không? Không có thì Back thoát app. */
    private static final String STARS_BACK =
            "(function(){var c=document.body.classList;"
            + "if(c.contains('mode-vocab')||c.contains('wl-open')||c.contains('news-open')"
            + "||document.querySelector('.reading,dialog[open]')){window.tvBack&&window.tvBack();return true;}"
            + "return false;})()";
    /** video.html: ở màn hình chọn hồ sơ, Back chuyển trang sang './' và leavePage() bắt lại. */
    private static final String VIDEO_BACK =
            "(function(){if(!window.tvBack)return false;window.tvBack();return true;})()";

    private WebView web;
    private TextView message;
    private boolean failed;

    private boolean isStars() { return BuildConfig.PAGE.equals("index.html"); }

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        web = new WebView(this);
        web.setBackgroundColor(Color.parseColor("#0B0F1A"));
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setUseWideViewPort(true);
        s.setLoadWithOverviewMode(true);
        s.setAllowFileAccess(false);

        message = new TextView(this);
        message.setText(R.string.offline);
        message.setTextColor(Color.WHITE);
        message.setTextSize(24);
        message.setGravity(Gravity.CENTER);
        message.setBackgroundColor(Color.parseColor("#0B0F1A"));
        message.setVisibility(View.GONE);

        FrameLayout root = new FrameLayout(this);
        root.addView(web);
        root.addView(message);
        setContentView(root);

        web.setWebChromeClient(new WebChromeClient());
        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                return r.isForMainFrame() && leavePage(r.getUrl());
            }
            @Override
            public void onReceivedError(WebView v, WebResourceRequest r, WebResourceError e) {
                if (r.isForMainFrame()) showOffline();
            }
            @Override
            public void onReceivedHttpError(WebView v, WebResourceRequest r, WebResourceResponse e) {
                if (r.isForMainFrame()) showOffline();
            }
            @Override
            public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) {
                finishAndRemoveTask();   // TV hết bộ nhớ: đóng gọn thay vì báo lỗi
                return true;
            }
        });
        load();
        web.requestFocus();
    }

    private void load() {
        failed = false;
        message.setVisibility(View.GONE);
        web.loadUrl(BuildConfig.BASE_URL + BuildConfig.PAGE + "?t=" + System.currentTimeMillis() / 60000);
    }

    private void showOffline() {
        failed = true;
        message.setVisibility(View.VISIBLE);
    }

    /** App chỉ có một trang: trả về true để chặn mọi lần chuyển sang trang khác. */
    private boolean leavePage(Uri url) {
        String path = url.getPath() == null ? "" : url.getPath();
        boolean sameSite = Uri.parse(BuildConfig.BASE_URL).getHost().equals(url.getHost());
        if (sameSite && path.endsWith("/" + BuildConfig.PAGE)) return false;
        // video.html về "./" nghĩa là bấm Back ở màn hình ngoài cùng
        if (!isStars() && sameSite && path.equals(Uri.parse(BuildConfig.BASE_URL).getPath())) finishAndRemoveTask();
        return true;
    }

    private void back() {
        if (failed) { finishAndRemoveTask(); return; }
        web.evaluateJavascript(isStars() ? STARS_BACK : VIDEO_BACK, handled -> {
            if (!"true".equals(handled)) finishAndRemoveTask();
        });
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        boolean up = e.getAction() == KeyEvent.ACTION_UP;
        switch (e.getKeyCode()) {
            case KeyEvent.KEYCODE_BACK:
            case KeyEvent.KEYCODE_ESCAPE:
                if (up && !e.isCanceled()) back();
                return true;
            case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
                web.dispatchKeyEvent(new KeyEvent(e.getAction(), KeyEvent.KEYCODE_SPACE));
                return true;
            case KeyEvent.KEYCODE_DPAD_CENTER:
            case KeyEvent.KEYCODE_ENTER:
                if (failed) {
                    if (up) load();
                    return true;
                }
        }
        return super.dispatchKeyEvent(e);
    }

    @Override
    public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) getWindow().getDecorView().setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
    }

    @Override
    protected void onResume() {
        super.onResume();
        web.onResume();
    }

    @Override
    protected void onPause() {
        web.onPause();
        super.onPause();
    }

    /** Bấm Home hay mở app khác: đóng hẳn, không để lại gì chạy nền. */
    @Override
    protected void onStop() {
        super.onStop();
        if (!isFinishing()) finishAndRemoveTask();
    }

    @Override
    protected void onDestroy() {
        ((FrameLayout) web.getParent()).removeView(web);
        web.destroy();
        super.onDestroy();
    }
}
