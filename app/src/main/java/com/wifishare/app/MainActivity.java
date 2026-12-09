package com.wifishare.app;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.View;
import android.view.Window;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.List;

public class MainActivity extends Activity {
    private WebView web;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private int tries = 0;

    @SuppressLint({"SetJavaScriptEnabled", "AddJavascriptInterface"})
    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        Window w = getWindow();
        w.setStatusBarColor(0xFF0B1220);
        w.setNavigationBarColor(0xFF0B1220);

        web = new WebView(this);
        web.setBackgroundColor(0xFF0B1220);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        web.addJavascriptInterface(new Bridge(), "AndroidApp");
        web.setWebChromeClient(new WebChromeClient());
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                if ("127.0.0.1".equals(u.getHost())) return false;
                try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception ignored) {}
                return true;
            }
        });
        web.setDownloadListener((url, ua, cd, mime, len) ->
                Toast.makeText(this, "That file is already on this phone. Other devices download it.", Toast.LENGTH_SHORT).show());
        web.loadDataWithBaseURL(null, "<body style='background:#0b1220;color:#8d9ab5;font-family:sans-serif;display:grid;place-items:center;height:90vh'>Starting WiFi Share...</body>", "text/html", "utf-8", null);
        setContentView(web);

        askBasicPermissions();
        ShareService.start(this);
        waitForServer();
    }

    private void askBasicPermissions() {
        List<String> need = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != 0)
            need.add(Manifest.permission.POST_NOTIFICATIONS);
        if (Build.VERSION.SDK_INT < 30 && checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != 0) {
            need.add(Manifest.permission.READ_EXTERNAL_STORAGE);
            need.add(Manifest.permission.WRITE_EXTERNAL_STORAGE);
        }
        if (!need.isEmpty()) requestPermissions(need.toArray(new String[0]), 1);
    }

    @Override public void onRequestPermissionsResult(int code, String[] p, int[] r) {
        super.onRequestPermissionsResult(code, p, r);
        if (Perms.hasStorage(this)) ShareService.config(this).ensureDefaultFolder();
    }

    private void waitForServer() {
        HttpServer s = ShareService.server;
        if (s != null) { web.loadUrl("http://127.0.0.1:" + s.getPort() + "/"); return; }
        if (ShareService.startError != null || ++tries > 50) {
            String m = ShareService.startError != null ? ShareService.startError : "The sharing service did not start.";
            web.loadDataWithBaseURL(null, "<body style='background:#0b1220;color:#f2667a;font-family:sans-serif;padding:30px'>" + m.replace("<", "&lt;") + "</body>", "text/html", "utf-8", null);
            return;
        }
        handler.postDelayed(this::waitForServer, 150);
    }

    @Override protected void onResume() {
        super.onResume();
        if (Perms.hasStorage(this)) ShareService.config(this).ensureDefaultFolder();
        if (ShareService.server == null && tries > 0) { tries = 0; ShareService.start(this); waitForServer(); }
        if (web != null) web.evaluateJavascript("window.refreshHost && refreshHost()", null);
    }

    @Override public void onBackPressed() {
        web.evaluateJavascript("window.androidBack ? androidBack() : false", v -> {
            if (!"true".equals(v)) moveTaskToBack(true); // keep sharing in the background
        });
    }

    /** Called from the web page (window.AndroidApp). */
    class Bridge {
        @JavascriptInterface public void requestStorage() {
            handler.post(() -> {
                try {
                    if (Build.VERSION.SDK_INT >= 30) {
                        try {
                            startActivity(new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:" + getPackageName())));
                        } catch (Exception e) {
                            startActivity(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION));
                        }
                    } else {
                        requestPermissions(new String[]{Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE}, 2);
                    }
                } catch (Exception e) {
                    Toast.makeText(MainActivity.this, "Open Settings > Apps > WiFi Share > Permissions and allow Files.", Toast.LENGTH_LONG).show();
                }
            });
        }

        @SuppressLint("BatteryLife")
        @JavascriptInterface public void requestBattery() {
            handler.post(() -> {
                try {
                    startActivity(new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + getPackageName())));
                } catch (Exception e) {
                    try { startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)); } catch (Exception ignored) {}
                }
            });
        }

        @JavascriptInterface public void hotspotSettings() {
            handler.post(() -> {
                Intent i = new Intent(Intent.ACTION_MAIN);
                i.setClassName("com.android.settings", "com.android.settings.TetherSettings");
                try { startActivity(i); } catch (Exception e) {
                    try { startActivity(new Intent(Settings.ACTION_WIRELESS_SETTINGS)); } catch (Exception ignored) {}
                }
            });
        }

        @JavascriptInterface public void wifiSettings() {
            handler.post(() -> { try { startActivity(new Intent(Settings.ACTION_WIFI_SETTINGS)); } catch (Exception ignored) {} });
        }

        @JavascriptInterface public void shareLink(String url) {
            handler.post(() -> {
                Intent i = new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url);
                startActivity(Intent.createChooser(i, "Send link"));
            });
        }

        @JavascriptInterface public void stopSharing() {
            handler.post(() -> {
                startService(new Intent(MainActivity.this, ShareService.class).setAction(ShareService.ACTION_STOP));
                finishAndRemoveTask();
            });
        }
    }
}
