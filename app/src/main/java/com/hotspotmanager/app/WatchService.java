package com.hotspotmanager.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.content.pm.ServiceInfo;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.util.Log;

import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;

/** Background watcher: limits, schedules, idle/battery auto-off, new-device alerts, root blocking. */
public class WatchService extends Service {
    static volatile boolean running;
    private static final int ID = 1;
    private HandlerThread thread;
    private Handler handler;
    private long lastActive;
    private boolean wasOn, batteryFired;
    private int nextAlert = 100;
    private long bootDeadline;

    public static void sync(Context c) {
        boolean want = Store.settings(c).optBoolean("watch", true);
        Intent i = new Intent(c, WatchService.class);
        try {
            if (want) {
                if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i); else c.startService(i);
            } else {
                c.stopService(i);
            }
        } catch (Throwable t) {
            Log.w("HSM", "watch start failed", t);
        }
    }

    @Override public void onCreate() {
        super.onCreate();
        SysApi.bypass();
        NotificationManager nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("watch", "Hotspot status", NotificationManager.IMPORTANCE_LOW));
        nm.createNotificationChannel(new NotificationChannel("alerts", "Hotspot alerts", NotificationManager.IMPORTANCE_HIGH));
        Notification n = status("Watching your hotspot");
        if (Build.VERSION.SDK_INT >= 34) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        else startForeground(ID, n);
        running = true;
        if (Store.prefs(this).getBoolean("bootPending", false)) bootDeadline = System.currentTimeMillis() + 180000;
        thread = new HandlerThread("hsm-watch");
        thread.start();
        handler = new Handler(thread.getLooper());
        handler.postDelayed(this::tick, 1500);
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) { return START_STICKY; }

    @Override public void onDestroy() {
        running = false;
        if (thread != null) thread.quitSafely();
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    private PendingIntent openApp() {
        Intent i = new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        return PendingIntent.getActivity(this, 0, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    private Notification status(String text) {
        return new Notification.Builder(this, "watch")
                .setSmallIcon(R.drawable.ic_stat)
                .setContentTitle("Hotspot Manager")
                .setContentText(text)
                .setOngoing(true)
                .setShowWhen(false)
                .setContentIntent(openApp())
                .build();
    }

    private void alert(String title, String text) {
        Notification n = new Notification.Builder(this, "alerts")
                .setSmallIcon(R.drawable.ic_stat)
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text))
                .setAutoCancel(true)
                .setContentIntent(openApp())
                .build();
        try { getSystemService(NotificationManager.class).notify(nextAlert++, n); } catch (Throwable ignored) {}
    }

    private void turnOff(String why) {
        String e = Hotspot.setOn(this, false);
        if (e == null) alert("Hotspot turned off", why);
        else alert(why, "Couldn't turn the hotspot off: " + ("NO_ACCESS".equals(e) ? "connect Shizuku or root in the app." : e));
    }

    private void tick() {
        try { doTick(); } catch (Throwable t) { Log.w("HSM", "tick", t); }
        if (running) handler.postDelayed(this::tick, 15000);
    }

    private void doTick() throws Exception {
        JSONObject set = Store.settings(this);
        if (!set.optBoolean("watch", true)) { stopSelf(); return; }
        SharedPreferences p = Store.prefs(this);
        Hotspot.Snapshot s = Hotspot.snapshot(this, 5000);
        Usage.account(this, s);
        List<String> fresh = Devices.track(this, s, true);
        long now = System.currentTimeMillis();
        String day = Store.today();

        if (s.on && !wasOn) lastActive = now;
        if (!s.clients.isEmpty()) lastActive = now;
        wasOn = s.on;

        // Turn on after restart
        if (bootDeadline > 0) {
            if (!set.optBoolean("bootOn")) { bootDeadline = 0; p.edit().putBoolean("bootPending", false).apply(); }
            else if (s.on) { bootDeadline = 0; p.edit().putBoolean("bootPending", false).apply(); }
            else if (Priv.canShell(this) || now > bootDeadline) {
                bootDeadline = 0;
                p.edit().putBoolean("bootPending", false).apply();
                String e = Hotspot.setOn(this, true);
                if (e != null) alert("Couldn't turn the hotspot on after restart",
                        "NO_ACCESS".equals(e) ? "Shizuku must be started again after every restart (root works automatically)." : e);
                Hotspot.invalidate();
                s = Hotspot.snapshot(this, 0);
            }
        }

        // Schedule
        schedule(set.optString("onAt"), "sOnDay", day, now, () -> {
            if (Hotspot.snapshot(this, 0).on) return;
            String e = Hotspot.setOn(this, true);
            alert(e == null ? "Hotspot turned on" : "Scheduled turn-on failed",
                    e == null ? "Turned on by your schedule." : ("NO_ACCESS".equals(e) ? "Connect Shizuku or root in the app." : e));
        });
        schedule(set.optString("offAt"), "sOffDay", day, now, () -> {
            if (Hotspot.snapshot(this, 0).on) turnOff("Turned off by your schedule.");
        });

        // Idle auto-off
        int idle = set.optInt("idleOffMin");
        if (s.on && idle > 0 && s.privileged && s.clients.isEmpty() && now - lastActive > idle * 60000L) {
            lastActive = now;
            turnOff("No devices were connected for " + idle + " minutes.");
        }

        // Battery auto-off
        int bat = set.optInt("batteryOff");
        if (bat > 0) {
            Intent b = registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
            if (b != null) {
                int level = b.getIntExtra(BatteryManager.EXTRA_LEVEL, -1), scale = b.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
                boolean plugged = b.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0;
                int pct = scale > 0 ? level * 100 / scale : level;
                if (plugged || pct > bat) batteryFired = false;
                else if (s.on && !batteryFired && pct >= 0) {
                    batteryFired = true;
                    turnOff("Battery is at " + pct + "%.");
                }
            }
        }

        // Data limits
        JSONObject u = Usage.summary(this);
        limit(set, u.optLong("today", -1), set.optLong("dayLimitMB") * Store.MB, "day_" + day, "daily", s.on);
        limit(set, u.optLong("cycle", -1), set.optLong("monthLimitMB") * Store.MB, "cyc_" + Store.cycleKey(this), "monthly", s.on);

        // New devices
        if (set.optBoolean("notifyNew", true)) {
            for (String mac : fresh) {
                String ip = "";
                for (Hotspot.Client cl : s.clients) if (cl.mac.equals(mac)) ip = cl.ip;
                alert("New device on your hotspot", Devices.name(this, mac) + (ip.isEmpty() ? "" : " (" + ip + ")")
                        + " just connected. Open the app to rename or block it.");
            }
        }

        // Root extras
        Devices.releaseExpired(this);
        if (Priv.canRoot(this) && Firewall.ensure(this)) {
            for (String mac : Devices.rootTick(this, s))
                alert("Device reached its daily limit", Devices.name(this, mac) + " was blocked until tomorrow.");
        }

        // Status line
        String text;
        if (s.on) {
            long t = u.optLong("today", -1);
            text = "On · " + s.clients.size() + (s.clients.size() == 1 ? " device" : " devices")
                    + (t >= 0 ? " · " + fmt(t) + " today" : "");
        } else {
            text = "Hotspot is off";
        }
        getSystemService(NotificationManager.class).notify(ID, status(text));
    }

    private void schedule(String at, String key, String day, long now, Runnable action) {
        if (at == null || !at.matches("\\d{1,2}:\\d{2}")) return;
        SharedPreferences p = Store.prefs(this);
        if (day.equals(p.getString(key, ""))) return;
        String[] hm = at.split(":");
        Calendar k = Calendar.getInstance();
        k.set(Calendar.HOUR_OF_DAY, Integer.parseInt(hm[0]));
        k.set(Calendar.MINUTE, Integer.parseInt(hm[1]));
        k.set(Calendar.SECOND, 0);
        k.set(Calendar.MILLISECOND, 0);
        long t = k.getTimeInMillis();
        if (now >= t && now - t < 30 * 60000L) {
            p.edit().putString(key, day).apply();
            action.run();
        } else if (now < t) {
            // not yet today
        } else {
            p.edit().putString(key, day).apply(); // missed by more than 30 min (phone was off); skip today
        }
    }

    private void limit(JSONObject set, long used, long limit, String key, String label, boolean on) {
        if (limit <= 0 || used < 0) return;
        SharedPreferences p = Store.prefs(this);
        String k = "lim_" + key;
        int stage = p.getInt(k, 0);
        int warn = set.optInt("warnPct", 80);
        if (used >= limit && stage < 2) {
            p.edit().putInt(k, 2).apply();
            String msg = "You've used " + fmt(used) + " of your " + fmt(limit) + " " + label + " hotspot limit.";
            if ("off".equals(set.optString("limitAction")) && on) {
                String e = Hotspot.setOn(this, false);
                msg += e == null ? " The hotspot was turned off." : " Couldn't turn the hotspot off.";
            }
            alert("Hotspot " + label + " limit reached", msg);
        } else if (warn > 0 && warn < 100 && used >= limit * warn / 100 && stage < 1) {
            p.edit().putInt(k, 1).apply();
            alert("Hotspot data at " + warn + "%", "You've used " + fmt(used) + " of your " + fmt(limit) + " " + label + " limit.");
        }
    }

    static String fmt(long b) {
        if (b < 1024) return b + " B";
        String[] u = {"KB", "MB", "GB", "TB"};
        double v = b;
        int i = -1;
        do { v /= 1024; i++; } while (v >= 1024 && i < 3);
        return String.format(Locale.US, v < 10 ? "%.2f %s" : v < 100 ? "%.1f %s" : "%.0f %s", v, u[i]);
    }

    @SuppressWarnings("unused")
    private static String hm() { return new SimpleDateFormat("HH:mm", Locale.US).format(new java.util.Date()); }
}
