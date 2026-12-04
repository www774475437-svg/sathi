// سطحي — نسخة الأندرويد: سطح مكتب للمواقع، تفتح داخل التطبيق ويستمر صوتها في الخلفية.
// تطوير: أبو عبد الرحمن الأثري
package com.abualathari.sathi;

import android.Manifest;
import android.app.Activity;
import android.app.DownloadManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.PermissionRequest;
import android.webkit.URLUtil;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public class MainActivity extends Activity {
    private static final String DESKTOP_UA =
            "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
    private static final int MAX_LIVE = 4;
    private static final int BG = Color.rgb(13, 15, 20);
    private static final int REQ_FILE = 1, REQ_PERM = 2;

    /** يجعل الصفحة تظن أنها ظاهرة دائماً، فلا توقف الفيديو عند إطفاء الشاشة. */
    private static final String KEEP_JS = "(function(){try{if(window.__sathi)return;window.__sathi=1;var d=document;"
            + "['hidden','webkitHidden'].forEach(function(k){try{Object.defineProperty(d,k,{get:function(){return false},configurable:true})}catch(e){}});"
            + "['visibilityState','webkitVisibilityState'].forEach(function(k){try{Object.defineProperty(d,k,{get:function(){return 'visible'},configurable:true})}catch(e){}});"
            + "['visibilitychange','webkitvisibilitychange'].forEach(function(n){d.addEventListener(n,function(e){e.stopImmediatePropagation()},true);"
            + "window.addEventListener(n,function(e){e.stopImmediatePropagation()},true);});}catch(e){}})();";

    /** WebView لا يُبلَّغ بأنه اختفى، فيستمر الصوت في الخلفية. */
    static class KeepWebView extends WebView {
        KeepWebView(Context c) { super(c); }
        @Override protected void onWindowVisibilityChanged(int visibility) {
            super.onWindowVisibilityChanged(View.VISIBLE);
        }
        @Override protected void onVisibilityChanged(View changedView, int visibility) {
            super.onVisibilityChanged(changedView, View.VISIBLE);
        }
    }

    private FrameLayout root, holder;
    private LinearLayout panel;
    private ProgressBar progress;
    private WebView home;
    private final LinkedHashMap<String, WebView> live = new LinkedHashMap<>();
    private String current;
    private View customView;
    private WebChromeClient.CustomViewCallback customCb;
    private ValueCallback<Uri[]> fileCb;
    private PermissionRequest pendingPerm;
    private boolean askedNotify;

    @Override protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        root = new FrameLayout(this);
        root.setBackgroundColor(BG);
        root.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
        setContentView(root);

        // الصفحة الرئيسية (سطح المكتب) من ملفات التطبيق
        home = new WebView(this);
        home.setBackgroundColor(BG);
        WebSettings hs = home.getSettings();
        hs.setJavaScriptEnabled(true);
        hs.setDomStorageEnabled(true);
        home.addJavascriptInterface(new Bridge(), "SathiApp");
        home.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri u = request.getUrl();
                if ("file".equals(u.getScheme())) return false;
                try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception ignored) { }
                return true;
            }
        });
        home.loadUrl("file:///android_asset/index.html");
        root.addView(home, match());

        // لوحة الموقع: الموقع فوق، وشريط الأزرار تحت
        panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setBackgroundColor(BG);
        panel.setVisibility(View.GONE);

        progress = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progress.setMax(100);
        panel.addView(progress, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3)));

        holder = new FrameLayout(this);
        panel.addView(holder, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setBackgroundColor(Color.rgb(20, 23, 31));
        bar.addView(button("الرئيسية", v -> showHome()));
        bar.addView(button("رجوع", v -> { WebView w = cur(); if (w != null && w.canGoBack()) w.goBack(); }));
        bar.addView(button("تقدّم", v -> { WebView w = cur(); if (w != null && w.canGoForward()) w.goForward(); }));
        bar.addView(button("تحديث", v -> { WebView w = cur(); if (w != null) w.reload(); }));
        panel.addView(bar, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(50)));

        root.addView(panel, match());
        CookieManager.getInstance().setAcceptCookie(true);
    }

    private FrameLayout.LayoutParams match() {
        return new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
    }

    private int dp(int v) {
        return (int) TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics());
    }

    private TextView button(String text, View.OnClickListener l) {
        TextView t = new TextView(this);
        t.setText(text);
        t.setTextColor(Color.WHITE);
        t.setTextSize(15);
        t.setGravity(Gravity.CENTER);
        t.setOnClickListener(l);
        t.setLayoutParams(new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f));
        TypedValue tv = new TypedValue();
        getTheme().resolveAttribute(android.R.attr.selectableItemBackground, tv, true);
        t.setBackgroundResource(tv.resourceId);
        return t;
    }

    private WebView cur() { return current == null ? null : live.get(current); }

    private void toast(String s) { Toast.makeText(this, s, Toast.LENGTH_SHORT).show(); }

    // MARK: الجسر مع الصفحة الرئيسية
    class Bridge {
        @JavascriptInterface public void open(final String name, final String url, final boolean desktop) {
            runOnUiThread(() -> openSite(url, desktop));
        }

        @JavascriptInterface public void close(final String url) {
            runOnUiThread(() -> closeSite(url));
        }
    }

    // MARK: فتح المواقع وإغلاقها
    private void openSite(String url, boolean desktop) {
        if (url == null || !(url.startsWith("http://") || url.startsWith("https://"))) return;
        WebView w = live.remove(url);
        if (w == null) {
            w = makeSiteView(desktop);
            holder.addView(w, match());
            w.loadUrl(url);
        }
        live.put(url, w);                       // الأحدث في الآخر
        for (WebView o : live.values()) o.setVisibility(o == w ? View.VISIBLE : View.INVISIBLE);
        current = url;
        progress.setProgress(w.getProgress());
        progress.setVisibility(w.getProgress() >= 100 ? View.INVISIBLE : View.VISIBLE);
        panel.setVisibility(View.VISIBLE);
        while (live.size() > MAX_LIVE) {
            Iterator<Map.Entry<String, WebView>> it = live.entrySet().iterator();
            Map.Entry<String, WebView> oldest = it.next();
            it.remove();
            destroy(oldest.getValue());
        }
        startKeep();
    }

    private void closeSite(String url) {
        WebView w = live.remove(url);
        if (w != null) destroy(w);
        if (url != null && url.equals(current)) showHome();
        if (live.isEmpty()) stopService(new Intent(this, KeepService.class));
    }

    private void destroy(WebView w) {
        holder.removeView(w);
        w.stopLoading();
        w.loadUrl("about:blank");
        w.destroy();
    }

    private void showHome() {
        panel.setVisibility(View.GONE);
        current = null;
    }

    private void startKeep() {
        if (Build.VERSION.SDK_INT >= 33 && !askedNotify
                && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            askedNotify = true;
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 3);
        }
        try {
            Intent i = new Intent(this, KeepService.class);
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(i); else startService(i);
        } catch (Exception ignored) { }
    }

    private WebView makeSiteView(boolean desktop) {
        final WebView w = new KeepWebView(this);
        w.setBackgroundColor(BG);
        w.setLayoutDirection(View.LAYOUT_DIRECTION_LTR);
        WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setLoadWithOverviewMode(true);
        s.setUseWideViewPort(true);
        s.setBuiltInZoomControls(true);
        s.setDisplayZoomControls(false);
        s.setSupportMultipleWindows(false);
        s.setJavaScriptCanOpenWindowsAutomatically(true);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE);
        // إخفاء علامة «wv» حتى يقبل جوجل تسجيل الدخول
        String ua = s.getUserAgentString().replace("; wv", "").replaceAll("Version/\\d+\\.\\d+ ", "");
        s.setUserAgentString(desktop ? DESKTOP_UA : ua);
        CookieManager.getInstance().setAcceptThirdPartyCookies(w, true);

        w.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri u = request.getUrl();
                String scheme = u.getScheme() == null ? "" : u.getScheme().toLowerCase();
                if (scheme.equals("http") || scheme.equals("https") || scheme.equals("about") || scheme.equals("blob") || scheme.equals("data")) return false;
                // روابط التطبيقات الأخرى تُفتح فقط إذا ضغطها المستخدم بنفسه
                if (request.hasGesture()) {
                    try {
                        Intent i = Intent.parseUri(u.toString(), Intent.URI_INTENT_SCHEME);
                        i.addCategory(Intent.CATEGORY_BROWSABLE);
                        i.setComponent(null);
                        i.setSelector(null);
                        try {
                            startActivity(i);
                        } catch (Exception e) {
                            String fallback = i.getStringExtra("browser_fallback_url");
                            if (fallback != null && fallback.startsWith("http")) view.loadUrl(fallback);
                        }
                    } catch (Exception ignored) { }
                }
                return true;
            }

            @Override public void onPageStarted(WebView view, String url, Bitmap favicon) {
                view.evaluateJavascript(KEEP_JS, null);
            }

            @Override public void onPageFinished(WebView view, String url) {
                view.evaluateJavascript(KEEP_JS, null);
                CookieManager.getInstance().flush();
            }
        });

        w.setWebChromeClient(new WebChromeClient() {
            @Override public void onProgressChanged(WebView view, int p) {
                if (view == cur()) {
                    progress.setProgress(p);
                    progress.setVisibility(p >= 100 ? View.INVISIBLE : View.VISIBLE);
                }
            }

            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> cb, FileChooserParams params) {
                if (fileCb != null) fileCb.onReceiveValue(null);
                fileCb = cb;
                try {
                    startActivityForResult(params.createIntent(), REQ_FILE);
                } catch (Exception e) {
                    fileCb = null;
                    cb.onReceiveValue(null);
                }
                return true;
            }

            @Override public void onPermissionRequest(PermissionRequest request) {
                List<String> need = new ArrayList<>();
                for (String r : request.getResources()) {
                    if (PermissionRequest.RESOURCE_AUDIO_CAPTURE.equals(r)) need.add(Manifest.permission.RECORD_AUDIO);
                    if (PermissionRequest.RESOURCE_VIDEO_CAPTURE.equals(r)) need.add(Manifest.permission.CAMERA);
                }
                List<String> missing = new ArrayList<>();
                for (String p : need) if (checkSelfPermission(p) != PackageManager.PERMISSION_GRANTED) missing.add(p);
                if (missing.isEmpty()) {
                    request.grant(request.getResources());
                } else {
                    if (pendingPerm != null) pendingPerm.deny();
                    pendingPerm = request;
                    requestPermissions(missing.toArray(new String[0]), REQ_PERM);
                }
            }

            @Override public void onShowCustomView(View view, CustomViewCallback callback) {
                if (customView != null) { callback.onCustomViewHidden(); return; }
                customView = view;
                customCb = callback;
                view.setBackgroundColor(Color.BLACK);
                root.addView(view, match());
                getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN
                        | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
            }

            @Override public void onHideCustomView() { hideCustom(); }
        });

        w.setDownloadListener((url, userAgent, contentDisposition, mime, length) -> {
            if (url == null || !url.startsWith("http")) { toast("هذا الملف لا يُنزَّل من هنا"); return; }
            try {
                DownloadManager.Request r = new DownloadManager.Request(Uri.parse(url));
                String name = URLUtil.guessFileName(url, contentDisposition, mime);
                r.setMimeType(mime);
                r.addRequestHeader("User-Agent", userAgent);
                String cookie = CookieManager.getInstance().getCookie(url);
                if (cookie != null) r.addRequestHeader("Cookie", cookie);
                r.setTitle(name);
                r.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
                r.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name);
                ((DownloadManager) getSystemService(DOWNLOAD_SERVICE)).enqueue(r);
                toast("بدأ التنزيل — تجده في «التنزيلات»");
            } catch (Exception e) {
                toast("تعذّر التنزيل");
            }
        });
        return w;
    }

    private void hideCustom() {
        if (customView == null) return;
        root.removeView(customView);
        customView = null;
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_VISIBLE);
        if (customCb != null) customCb.onCustomViewHidden();
        customCb = null;
    }

    // MARK: نتائج الأذونات واختيار الملفات
    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQ_FILE && fileCb != null) {
            fileCb.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(resultCode, data));
            fileCb = null;
        }
    }

    @Override public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == REQ_PERM && pendingPerm != null) {
            boolean ok = grantResults.length > 0;
            for (int g : grantResults) if (g != PackageManager.PERMISSION_GRANTED) ok = false;
            if (ok) pendingPerm.grant(pendingPerm.getResources()); else pendingPerm.deny();
            pendingPerm = null;
        }
    }

    // MARK: زر الرجوع ودورة الحياة
    @Override public void onBackPressed() {
        if (customView != null) { hideCustom(); return; }
        WebView w = cur();
        if (w != null) {
            if (w.canGoBack()) w.goBack(); else showHome();
            return;
        }
        // لا نغلق التطبيق حتى لا ينقطع الصوت؛ نرسله إلى الخلفية فقط
        moveTaskToBack(true);
    }

    @Override protected void onDestroy() {
        for (WebView w : live.values()) { holder.removeView(w); w.destroy(); }
        live.clear();
        stopService(new Intent(this, KeepService.class));
        super.onDestroy();
    }
}
