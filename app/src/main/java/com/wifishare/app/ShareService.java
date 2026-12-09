package com.wifishare.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;

import java.util.List;

/** Keeps the file server running, even with the screen off. */
public class ShareService extends Service {
    static final String CHANNEL = "sharing";
    static final String ACTION_STOP = "com.wifishare.app.STOP";
    static volatile HttpServer server;
    static volatile Config config;
    static volatile String startError;
    private PowerManager.WakeLock wake;
    private WifiManager.WifiLock wifiLock;

    static Config config(Context ctx) {
        if (config == null) config = new Config(ctx.getApplicationContext());
        return config;
    }

    static void start(Context ctx) {
        Intent i = new Intent(ctx, ShareService.class);
        if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i); else ctx.startService(i);
    }

    static void refreshNotification(Context ctx) {
        try {
            NotificationManager nm = (NotificationManager) ctx.getSystemService(NOTIFICATION_SERVICE);
            nm.notify(1, build(ctx));
        } catch (Exception ignored) {}
    }

    @Override public void onCreate() {
        super.onCreate();
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel ch = new NotificationChannel(CHANNEL, "Sharing", NotificationManager.IMPORTANCE_LOW);
            ch.setDescription("Shows while files are being shared");
            ((NotificationManager) getSystemService(NOTIFICATION_SERVICE)).createNotificationChannel(ch);
        }
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && ACTION_STOP.equals(intent.getAction())) {
            stopForeground(true);
            stopSelf();
            return START_NOT_STICKY;
        }
        Notification n = build(this);
        if (Build.VERSION.SDK_INT >= 34) startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        else startForeground(1, n);

        if (server == null) {
            try {
                Config c = config(this);
                if (Perms.hasStorage(this)) c.ensureDefaultFolder();
                HttpServer s = new HttpServer(getApplicationContext(), c);
                s.start();
                server = s;
                startError = null;
            } catch (Exception e) {
                startError = "Could not start: " + e.getMessage();
            }
            refreshNotification(this);
        }
        try {
            if (wake == null) {
                wake = ((PowerManager) getSystemService(POWER_SERVICE)).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "wifishare:server");
                wake.acquire();
            }
            if (wifiLock == null) {
                WifiManager wm = (WifiManager) getApplicationContext().getSystemService(WIFI_SERVICE);
                wifiLock = wm.createWifiLock(Build.VERSION.SDK_INT >= 29 ? WifiManager.WIFI_MODE_FULL_LOW_LATENCY : WifiManager.WIFI_MODE_FULL_HIGH_PERF, "wifishare:wifi");
                wifiLock.acquire();
            }
        } catch (Exception ignored) {}
        return START_STICKY;
    }

    static Notification build(Context ctx) {
        HttpServer s = server;
        Config c = config(ctx);
        String text;
        if (s == null) text = startError != null ? startError : "Starting...";
        else {
            List<Net.Addr> a = Net.addresses(s.getPort());
            text = (a.isEmpty() ? "Connect to Wi-Fi or turn on Hotspot" : "Open " + a.get(0).url)
                    + (c.requirePin ? "  ·  PIN " + c.pin : "");
        }
        int piFlags = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 23 ? PendingIntent.FLAG_IMMUTABLE : 0);
        PendingIntent open = PendingIntent.getActivity(ctx, 0, new Intent(ctx, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), piFlags);
        PendingIntent stop = PendingIntent.getService(ctx, 1, new Intent(ctx, ShareService.class).setAction(ACTION_STOP), piFlags);
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(ctx, CHANNEL) : new Notification.Builder(ctx);
        b.setSmallIcon(R.drawable.ic_stat)
                .setContentTitle("WiFi Share is sharing")
                .setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text))
                .setContentIntent(open)
                .setOngoing(true)
                .addAction(new Notification.Action.Builder(null, "Stop sharing", stop).build());
        return b.build();
    }

    @Override public void onDestroy() {
        HttpServer s = server;
        server = null;
        if (s != null) s.stop();
        try { if (wake != null && wake.isHeld()) wake.release(); } catch (Exception ignored) {}
        try { if (wifiLock != null && wifiLock.isHeld()) wifiLock.release(); } catch (Exception ignored) {}
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }
}
