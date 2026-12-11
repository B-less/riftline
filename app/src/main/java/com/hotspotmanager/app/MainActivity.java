package com.hotspotmanager.app;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.View;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import org.json.JSONObject;

import java.util.Arrays;
import java.util.HashSet;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import rikka.shizuku.Shizuku;

public class MainActivity extends Activity {
    private static final String SHIZUKU_PKG = "moe.shizuku.privileged.api";
    private static final Set<String> UI_METHODS = new HashSet<>(Arrays.asList(
            "openHotspotSettings", "openUsageAccess", "requestShizuku", "openShizuku", "notifPerm", "batteryOpt", "share", "openUrl"));

    private WebView web;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ExecutorService pool = Executors.newFixedThreadPool(3);

    private final Shizuku.OnRequestPermissionResultListener permListener = (code, result) -> {
        if (result == PackageManager.PERMISSION_GRANTED)
            pool.execute(() -> Priv.sh(this, "appops set " + getPackageName() + " GET_USAGE_STATS allow"));
        Hotspot.invalidate();
        js("window.onAccessChanged && onAccessChanged()");
    };
    private final Shizuku.OnBinderReceivedListener binderListener = () -> { Hotspot.invalidate(); js("window.onAccessChanged && onAccessChanged()"); };
    private final Shizuku.OnBinderDeadListener deadListener = () -> { Hotspot.invalidate(); js("window.onAccessChanged && onAccessChanged()"); };

    @SuppressLint({"SetJavaScriptEnabled", "AddJavascriptInterface"})
    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        SysApi.bypass();
        getWindow().setStatusBarColor(0xFF0D0F1A);
        getWindow().setNavigationBarColor(0xFF0D0F1A);

        web = new WebView(this);
        web.setBackgroundColor(0xFF0D0F1A);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        web.addJavascriptInterface(new Bridge(), "HSM");
        web.setWebChromeClient(new WebChromeClient());
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                if ("file".equals(u.getScheme())) return false;
                try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception ignored) {}
                return true;
            }
        });
        web.loadUrl("file:///android_asset/index.html");
        setContentView(web);

        try {
            Shizuku.addRequestPermissionResultListener(permListener);
            Shizuku.addBinderReceivedListenerSticky(binderListener);
            Shizuku.addBinderDeadListener(deadListener);
        } catch (Throwable ignored) {}

        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        WatchService.sync(this);
    }

    @Override protected void onDestroy() {
        try {
            Shizuku.removeRequestPermissionResultListener(permListener);
            Shizuku.removeBinderReceivedListener(binderListener);
            Shizuku.removeBinderDeadListener(deadListener);
        } catch (Throwable ignored) {}
        pool.shutdown();
        super.onDestroy();
    }

    @Override protected void onResume() {
        super.onResume();
        Hotspot.invalidate();
        js("window.onResumeApp && onResumeApp()");
    }

    @Override public void onRequestPermissionsResult(int code, String[] p, int[] r) {
        super.onRequestPermissionsResult(code, p, r);
        js("window.onAccessChanged && onAccessChanged()");
    }

    @SuppressWarnings("deprecation")
    @Override public void onBackPressed() {
        web.evaluateJavascript("window.androidBack ? androidBack() : false", v -> {
            if (!"true".equals(v)) finish();
        });
    }

    private void js(String code) {
        ui.post(() -> { if (web != null) web.evaluateJavascript(code, null); });
    }

    private void reply(String id, JSONObject r) {
        js("window.__res(" + JSONObject.quote(id) + "," + r.toString() + ")");
    }

    private static JSONObject error(String m) {
        try { return new JSONObject().put("error", m); } catch (Exception e) { return new JSONObject(); }
    }

    private static JSONObject ok() {
        try { return new JSONObject().put("ok", true); } catch (Exception e) { return new JSONObject(); }
    }

    class Bridge {
        @JavascriptInterface public void call(String id, String method, String args) {
            JSONObject a;
            try { a = new JSONObject(args == null || args.isEmpty() ? "{}" : args); } catch (Exception e) { a = new JSONObject(); }
            final JSONObject fa = a;
            if (UI_METHODS.contains(method)) {
                ui.post(() -> {
                    JSONObject r;
                    try { r = uiCall(method, fa); } catch (Throwable t) { r = error(SysApi.msg(t)); }
                    reply(id, r);
                });
                return;
            }
            pool.execute(() -> {
                JSONObject r;
                try { r = Api.handle(MainActivity.this, method, fa); } catch (Throwable t) { r = error(SysApi.msg(t)); }
                reply(id, r);
            });
        }
    }

    private boolean start(Intent i) {
        try { startActivity(i); return true; } catch (Exception e) { return false; }
    }

    @SuppressLint("BatteryLife")
    private JSONObject uiCall(String m, JSONObject a) throws Exception {
        switch (m) {
            case "openHotspotSettings": {
                Intent i = new Intent(Intent.ACTION_MAIN).setClassName("com.android.settings", "com.android.settings.TetherSettings");
                if (!start(i) && !start(new Intent("android.settings.TETHER_SETTINGS")) && !start(new Intent(Settings.ACTION_WIRELESS_SETTINGS)))
                    return error("Couldn't open hotspot settings.");
                return ok();
            }
            case "openUsageAccess": {
                if (!start(new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS, Uri.parse("package:" + getPackageName()))))
                    start(new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS));
                return ok();
            }
            case "requestShizuku": {
                if (!Priv.shizukuRunning()) return error("Shizuku isn't running. Open Shizuku and start it first.");
                if (Shizuku.isPreV11()) return error("Your Shizuku is too old. Update it from the Play Store.");
                if (Priv.shizukuGranted()) return ok();
                Shizuku.requestPermission(7);
                return new JSONObject().put("pending", true);
            }
            case "openShizuku": {
                Intent launch = getPackageManager().getLaunchIntentForPackage(SHIZUKU_PKG);
                if (launch != null && start(launch)) return ok();
                if (start(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + SHIZUKU_PKG)))) return ok();
                start(new Intent(Intent.ACTION_VIEW, Uri.parse("https://shizuku.rikka.app/download/")));
                return ok();
            }
            case "notifPerm": {
                if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                        && shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) {
                    requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
                } else {
                    start(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName()));
                }
                return ok();
            }
            case "batteryOpt": {
                if (!start(new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + getPackageName()))))
                    start(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
                return ok();
            }
            case "share": {
                Intent i = new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, a.optString("text"));
                start(Intent.createChooser(i, "Share"));
                return ok();
            }
            case "openUrl": {
                start(new Intent(Intent.ACTION_VIEW, Uri.parse(a.optString("url"))));
                return ok();
            }
        }
        return error("Unknown request: " + m);
    }
}
