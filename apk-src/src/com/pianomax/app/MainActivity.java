package com.pianomax.app;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.DisplayCutout;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONObject;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.util.Locale;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

public class MainActivity extends Activity {
    private static final String AUTH_FILE = "daemon_auth.json";
    private static final String PREFS_NAME = "pm_prefs";
    private static final String PREF_DARK_THEME = "dark_theme";
    private static final int MAX_RETRIES = 35;

    private static final int BG_DARK = Color.parseColor("#06070A");
    private static final int BG_LIGHT = Color.parseColor("#EEF1F6");

    private FrameLayout root;
    private WebView webView;
    private LinearLayout errorBox;
    private TextView errorTitle;
    private TextView errorMsg;
    private final Handler handler = new Handler(Looper.getMainLooper());

    private volatile int currentPort = 0;
    private volatile String currentToken = "";
    private volatile boolean currentDark;
    private volatile int insetTopDp = 0;
    private volatile int insetBottomDp = 0;
    private volatile int insetLeftDp = 0;
    private volatile int insetRightDp = 0;
    private int retryCount = 0;
    private String lastAuthKey = "";
    private boolean pageLoaded = false;
    private boolean mainFrameError = false;

    private static boolean isZhLocale() {
        return Locale.getDefault().getLanguage().startsWith("zh");
    }

    private static String msg(String zh, String en) {
        return isZhLocale() ? zh : en;
    }

    private final Runnable retryTask = new Runnable() {
        @Override
        public void run() {
            if (isFinishing() || isDestroyed()) return;
            retryCount++;
            if (retryCount >= MAX_RETRIES) {
                showError(msg(
                        "未检测到 PianoMax 后台服务。\n请确认模块已在 KernelSU / APatch / Magisk 中启用并重启设备，或点击重试。",
                        "PianoMax background daemon not detected.\nVerify the module is enabled in KernelSU / APatch / Magisk and reboot, or tap Retry."
                ));
                return;
            }
            if (!tryConnectDaemon(false)) {
                showError(msg(
                        "正在等待 PianoMax 后台服务就绪… (" + retryCount + "/" + MAX_RETRIES + ")",
                        "Waiting for PianoMax daemon… (" + retryCount + "/" + MAX_RETRIES + ")"
                ));
                handler.postDelayed(this, 800);
            }
        }
    };

    private boolean isSystemDarkTheme() {
        int mode = getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK;
        return mode == Configuration.UI_MODE_NIGHT_YES;
    }

    private boolean initialDarkTheme() {
        SharedPreferences sp = getSharedPreferences(PREFS_NAME, MODE_PRIVATE);
        if (sp.contains(PREF_DARK_THEME)) {
            return sp.getBoolean(PREF_DARK_THEME, isSystemDarkTheme());
        }
        return isSystemDarkTheme();
    }

    private void enableEdgeToEdge() {
        Window window = getWindow();
        if (window == null) return;
        window.setStatusBarColor(Color.TRANSPARENT);
        window.setNavigationBarColor(Color.TRANSPARENT);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.setNavigationBarContrastEnforced(false);
            window.setStatusBarContrastEnforced(false);
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            WindowManager.LayoutParams lp = window.getAttributes();
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            window.setAttributes(lp);
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false);
        } else if (window.peekDecorView() != null) {
            View decor = window.getDecorView();
            int flags = decor.getSystemUiVisibility()
                    | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION;
            decor.setSystemUiVisibility(flags);
        }
    }

    private void applySystemBarAppearance(boolean dark) {
        currentDark = dark;
        Window window = getWindow();
        if (window == null) return;
        int bg = dark ? BG_DARK : BG_LIGHT;
        if (root != null) root.setBackgroundColor(bg);
        if (webView != null) webView.setBackgroundColor(bg);
        if (errorBox != null) errorBox.setBackgroundColor(bg);
        if (errorTitle != null) errorTitle.setTextColor(dark ? Color.WHITE : Color.parseColor("#111827"));
        if (errorMsg != null) errorMsg.setTextColor(dark ? Color.parseColor("#9CA3AF") : Color.parseColor("#4B5563"));
        window.setStatusBarColor(Color.TRANSPARENT);
        window.setNavigationBarColor(Color.TRANSPARENT);
        if (window.peekDecorView() == null) return;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowInsetsController ctrl = window.getInsetsController();
            if (ctrl != null) {
                int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                ctrl.setSystemBarsAppearance(dark ? 0 : mask, mask);
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            View decor = window.getDecorView();
            int flags = decor.getSystemUiVisibility()
                    | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION;
            if (dark) {
                flags &= ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    flags &= ~View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                }
            } else {
                flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    flags |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                }
            }
            decor.setSystemUiVisibility(flags);
        }
    }

    private void pushInsetsToWeb() {
        if (webView == null) return;
        final String js = "try{var s=document.documentElement.style;"
                + "s.setProperty('--pm-inset-top','" + insetTopDp + "px');"
                + "s.setProperty('--pm-inset-bottom','" + insetBottomDp + "px');"
                + "s.setProperty('--pm-inset-left','" + insetLeftDp + "px');"
                + "s.setProperty('--pm-inset-right','" + insetRightDp + "px');"
                + "}catch(e){}";
        webView.post(() -> {
            if (webView != null) {
                webView.evaluateJavascript(js, null);
            }
        });
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        currentDark = initialDarkTheme();
        int initBg = currentDark ? BG_DARK : BG_LIGHT;

        root = new FrameLayout(this);
        root.setBackgroundColor(initBg);

        // True edge-to-edge: NEVER pad root; push real system bar/cutout insets to WebView CSS vars.
        root.setOnApplyWindowInsetsListener((v, insets) -> {
            float density = getResources().getDisplayMetrics().density;
            if (density <= 0f) density = 1f;
            int topPx = 0, bottomPx = 0, leftPx = 0, rightPx = 0;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                android.graphics.Insets sys = insets.getInsets(
                        WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                topPx = sys.top;
                bottomPx = sys.bottom;
                leftPx = sys.left;
                rightPx = sys.right;
            } else {
                topPx = insets.getSystemWindowInsetTop();
                bottomPx = insets.getSystemWindowInsetBottom();
                leftPx = insets.getSystemWindowInsetLeft();
                rightPx = insets.getSystemWindowInsetRight();
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    DisplayCutout dc = insets.getDisplayCutout();
                    if (dc != null) {
                        topPx = Math.max(topPx, dc.getSafeInsetTop());
                        bottomPx = Math.max(bottomPx, dc.getSafeInsetBottom());
                        leftPx = Math.max(leftPx, dc.getSafeInsetLeft());
                        rightPx = Math.max(rightPx, dc.getSafeInsetRight());
                    }
                }
            }
            insetTopDp = Math.round(topPx / density);
            insetBottomDp = Math.round(bottomPx / density);
            insetLeftDp = Math.round(leftPx / density);
            insetRightDp = Math.round(rightPx / density);
            pushInsetsToWeb();
            return insets;
        });

        webView = new WebView(this);
        webView.setBackgroundColor(initBg);
        WebSettings s = webView.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setCacheMode(WebSettings.LOAD_NO_CACHE);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        s.setUseWideViewPort(true);
        s.setLoadWithOverviewMode(true);
        s.setTextZoom(100);

        webView.addJavascriptInterface(new PmBridge(), "pmApp");
        webView.setWebChromeClient(new WebChromeClient());
        webView.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri uri = request.getUrl();
                if (uri == null) return false;
                String scheme = uri.getScheme();
                String host = uri.getHost();
                if ("http".equalsIgnoreCase(scheme) && "127.0.0.1".equals(host) && uri.getPort() == currentPort && currentPort > 0) {
                    return false;
                }
                if ("https".equalsIgnoreCase(scheme) || "http".equalsIgnoreCase(scheme) || "mailto".equalsIgnoreCase(scheme)) {
                    openExternal(uri);
                }
                return true;
            }

            @Override
            public void onPageStarted(WebView view, String url, Bitmap favicon) {
                mainFrameError = false;
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                if (!mainFrameError && url != null && currentPort > 0 && url.startsWith("http://127.0.0.1:" + currentPort)) {
                    pageLoaded = true;
                    retryCount = 0;
                    hideError();
                    pushInsetsToWeb();
                }
            }

            @Override
            public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                if (request.isForMainFrame()) {
                    mainFrameError = true;
                    pageLoaded = false;
                    handler.removeCallbacks(retryTask);
                    if (retryCount >= MAX_RETRIES) {
                        showError(msg(
                                "未检测到 PianoMax 后台服务。\n请确认模块已在 KernelSU / APatch / Magisk 中启用并重启设备，或点击重试。",
                                "PianoMax background daemon not detected.\nVerify the module is enabled in KernelSU / APatch / Magisk and reboot, or tap Retry."
                        ));
                        return;
                    }
                    showError(msg("正在等待 PianoMax 后台服务响应…", "Waiting for PianoMax daemon response…"));
                    handler.postDelayed(retryTask, 800);
                }
            }

            @Override
            public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse errorResponse) {
                if (request.isForMainFrame() && errorResponse != null && errorResponse.getStatusCode() >= 400) {
                    mainFrameError = true;
                    pageLoaded = false;
                    handler.removeCallbacks(retryTask);
                    if (retryCount >= MAX_RETRIES) {
                        showError(msg(
                                "PianoMax 后台鉴权同步失败。\n请确认模块运行正常后点击重试。",
                                "Failed to sync PianoMax daemon authentication.\nVerify the module is running and tap Retry."
                        ));
                        return;
                    }
                    showError(msg("正在同步 PianoMax 后台鉴权…", "Syncing PianoMax daemon authentication…"));
                    handler.postDelayed(retryTask, 800);
                }
            }
        });

        errorBox = buildErrorView();
        root.addView(webView, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        root.addView(errorBox, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        errorBox.setVisibility(View.GONE);

        setContentView(root);
        enableEdgeToEdge();
        applySystemBarAppearance(currentDark);
        root.requestApplyInsets();

        if (!tryConnectDaemon(true)) {
            showError(msg("正在连接 PianoMax 后台服务…", "Connecting to PianoMax daemon…"));
            retryCount = 0;
            handler.postDelayed(retryTask, 800);
        }
    }

    private LinearLayout buildErrorView() {
        boolean dark = currentDark;
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setPadding(72, 72, 72, 72);
        box.setBackgroundColor(dark ? BG_DARK : BG_LIGHT);

        errorTitle = new TextView(this);
        errorTitle.setText("PianoMax");
        errorTitle.setTextSize(24);
        errorTitle.setTextColor(dark ? Color.WHITE : Color.parseColor("#111827"));
        errorTitle.setGravity(Gravity.CENTER);
        box.addView(errorTitle);

        errorMsg = new TextView(this);
        errorMsg.setTextSize(15);
        errorMsg.setTextColor(dark ? Color.parseColor("#9CA3AF") : Color.parseColor("#4B5563"));
        errorMsg.setGravity(Gravity.CENTER);
        errorMsg.setPadding(0, 28, 0, 44);
        box.addView(errorMsg);

        Button retryBtn = new Button(this);
        retryBtn.setText(msg("重新连接", "Retry"));
        retryBtn.setOnClickListener(v -> {
            retryCount = 0;
            handler.removeCallbacks(retryTask);
            if (!tryConnectDaemon(true)) {
                showError(msg("正在连接 PianoMax 后台服务…", "Connecting to PianoMax daemon…"));
                handler.postDelayed(retryTask, 800);
            }
        });
        box.addView(retryBtn);
        return box;
    }

    private void showError(String msg) {
        if (errorMsg != null) errorMsg.setText(msg);
        if (errorBox != null) errorBox.setVisibility(View.VISIBLE);
        if (webView != null) webView.setVisibility(View.INVISIBLE);
    }

    private void hideError() {
        if (errorBox != null) errorBox.setVisibility(View.GONE);
        if (webView != null) webView.setVisibility(View.VISIBLE);
    }

    private boolean readAuth(int[] outPort, String[] outToken) {
        File f = new File(getFilesDir(), AUTH_FILE);
        if (!f.exists() || !f.canRead()) return false;
        StringBuilder sb = new StringBuilder();
        try (BufferedReader br = new BufferedReader(new FileReader(f))) {
            String line;
            while ((line = br.readLine()) != null) {
                sb.append(line);
            }
            JSONObject obj = new JSONObject(sb.toString());
            int port = obj.optInt("port", 0);
            String token = obj.optString("token", "");
            if (port <= 0 || token.length() < 32) return false;
            outPort[0] = port;
            outToken[0] = token;
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private boolean tryConnectDaemon(boolean force) {
        int[] p = new int[1];
        String[] t = new String[1];
        if (!readAuth(p, t)) return false;
        String authKey = p[0] + ":" + t[0];
        boolean changed = !authKey.equals(lastAuthKey);
        if (changed) {
            lastAuthKey = authKey;
            retryCount = 0;
        }
        currentPort = p[0];
        currentToken = t[0];
        if (force || changed || !pageLoaded) {
            hideError();
            String url = "http://127.0.0.1:" + currentPort + "/?t=" + Uri.encode(currentToken);
            webView.loadUrl(url);
        }
        return true;
    }

    private void openExternal(Uri uri) {
        try {
            Intent intent = new Intent(Intent.ACTION_VIEW, uri);
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(intent);
        } catch (Exception ignored) {
        }
    }

    @Override
    protected void onPause() {
        handler.removeCallbacks(retryTask);
        if (webView != null) {
            webView.onPause();
        }
        super.onPause();
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        if (errorBox != null && errorBox.getVisibility() == View.VISIBLE) {
            boolean sysDark = (newConfig.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
            applySystemBarAppearance(sysDark);
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (webView != null) {
            webView.onResume();
        }
        enableEdgeToEdge();
        applySystemBarAppearance(currentDark);
        if (!tryConnectDaemon(false) && !pageLoaded && retryCount < MAX_RETRIES) {
            handler.removeCallbacks(retryTask);
            handler.postDelayed(retryTask, 800);
        }
    }

    @Override
    protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        if (webView != null) {
            if (root != null) {
                root.removeView(webView);
            }
            webView.stopLoading();
            webView.removeJavascriptInterface("pmApp");
            webView.destroy();
            webView = null;
        }
        super.onDestroy();
    }

    @Override
    public void onBackPressed() {
        if (webView != null && pageLoaded && errorBox != null && errorBox.getVisibility() != View.VISIBLE) {
            webView.evaluateJavascript(
                    "typeof window.__pmHandleBack==='function'?window.__pmHandleBack():false",
                    val -> {
                        if (!"true".equals(val)) {
                            if (webView != null && webView.canGoBack()) {
                                webView.goBack();
                            } else {
                                MainActivity.super.onBackPressed();
                            }
                        }
                    });
        } else if (webView != null && webView.canGoBack()) {
            webView.goBack();
        } else {
            super.onBackPressed();
        }
    }

    public final class PmBridge {
        @JavascriptInterface
        public String getBaseUrl() {
            int p = currentPort;
            return p > 0 ? "http://127.0.0.1:" + p : "";
        }

        @JavascriptInterface
        public String getToken() {
            return currentToken;
        }

        @JavascriptInterface
        public String getInsetsJson() {
            return "{\"top\":" + insetTopDp
                    + ",\"bottom\":" + insetBottomDp
                    + ",\"left\":" + insetLeftDp
                    + ",\"right\":" + insetRightDp + "}";
        }

        @JavascriptInterface
        public void setSystemBarTheme(boolean dark) {
            getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
                    .edit()
                    .putBoolean(PREF_DARK_THEME, dark)
                    .apply();
            handler.post(() -> applySystemBarAppearance(dark));
        }

        @JavascriptInterface
        public void openUrl(String url) {
            if (url == null || url.isEmpty()) return;
            if (url.startsWith("https://") || url.startsWith("http://") || url.startsWith("mailto:")) {
                handler.post(() -> openExternal(Uri.parse(url)));
            }
        }

        @JavascriptInterface
        public void openDownloads() {
            handler.post(() -> {
                try {
                    Intent i = new Intent(android.app.DownloadManager.ACTION_VIEW_DOWNLOADS);
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    startActivity(i);
                } catch (Exception e) {
                    openExternal(Uri.parse("content://com.android.externalstorage.documents/document/primary%3ADownload"));
                }
            });
        }

        @JavascriptInterface
        public boolean copyText(String text) {
            final String value = text == null ? "" : text;
            if (Looper.myLooper() == Looper.getMainLooper()) {
                return copyTextOnMain(value);
            }
            final AtomicBoolean ok = new AtomicBoolean(false);
            final CountDownLatch latch = new CountDownLatch(1);
            handler.post(() -> {
                try {
                    ok.set(copyTextOnMain(value));
                } finally {
                    latch.countDown();
                }
            });
            try {
                latch.await(500, TimeUnit.MILLISECONDS);
            } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            }
            return ok.get();
        }

        private boolean copyTextOnMain(String value) {
            try {
                ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                if (cm == null) return false;
                cm.setPrimaryClip(ClipData.newPlainText("PianoMax", value));
                return true;
            } catch (Exception e) {
                return false;
            }
        }

        @JavascriptInterface
        public boolean shareFile(String path) {
            if (path == null || path.isEmpty()) return false;
            final String name = new File(path).getName();
            final File allowed = LogShareProvider.resolveAllowedFile(name);
            if (allowed == null) return false;
            handler.post(() -> {
                try {
                    Uri uri = new Uri.Builder()
                            .scheme("content")
                            .authority(LogShareProvider.AUTHORITY)
                            .appendPath(allowed.getName())
                            .build();
                    Intent send = new Intent(Intent.ACTION_SEND);
                    send.setType("text/plain");
                    send.putExtra(Intent.EXTRA_STREAM, uri);
                    send.putExtra(Intent.EXTRA_SUBJECT, allowed.getName());
                    send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    Intent chooser = Intent.createChooser(send, msg("分享诊断日志", "Share diagnostic log"));
                    chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    startActivity(chooser);
                } catch (Exception e) {
                    openDownloads();
                }
            });
            return true;
        }

        @JavascriptInterface
        public boolean reloadAuth() {
            handler.post(() -> tryConnectDaemon(true));
            return true;
        }
    }
}
