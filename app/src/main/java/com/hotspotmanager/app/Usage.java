package com.hotspotmanager.app;

import android.app.AppOpsManager;
import android.app.usage.NetworkStats;
import android.app.usage.NetworkStatsManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.net.ConnectivityManager;
import android.os.Build;
import android.os.Process;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Iterator;
import java.util.List;

/** Hotspot data usage: from Android's records (needs Usage access) or counted by the app. */
public final class Usage {
    private Usage() {}

    private static JSONObject cached;
    private static long cachedAt;

    @SuppressWarnings("deprecation")
    public static boolean hasAccess(Context c) {
        try {
            AppOpsManager ops = (AppOpsManager) c.getSystemService(Context.APP_OPS_SERVICE);
            int mode = Build.VERSION.SDK_INT >= 29
                    ? ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.getPackageName())
                    : ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.getPackageName());
            return mode == AppOpsManager.MODE_ALLOWED;
        } catch (Throwable t) { return false; }
    }

    /** Bytes shared through the hotspot between start and end, or -1 if unknown. */
    public static long tether(Context c, long start, long end) {
        if (!hasAccess(c)) return -1;
        NetworkStatsManager nsm = (NetworkStatsManager) c.getSystemService(Context.NETWORK_STATS_SERVICE);
        long total = 0;
        boolean any = false;
        for (int type : new int[]{ConnectivityManager.TYPE_MOBILE, ConnectivityManager.TYPE_WIFI}) {
            try (NetworkStats ns = nsm.querySummary(type, null, start, end)) {
                NetworkStats.Bucket b = new NetworkStats.Bucket();
                while (ns.hasNextBucket()) {
                    ns.getNextBucket(b);
                    if (b.getUid() == NetworkStats.Bucket.UID_TETHERING) total += b.getRxBytes() + b.getTxBytes();
                }
                any = true;
            } catch (Throwable ignored) {}
        }
        return any ? total : -1;
    }

    /** Counts hotspot traffic from the interface counters (used when Usage access is off). */
    public static synchronized void account(Context c, Hotspot.Snapshot s) {
        SharedPreferences p = Store.prefs(c);
        long total = s.rx >= 0 ? s.rx + s.tx : -1;
        long last = p.getLong("lc_last", -2);
        long delta = 0;
        if (total >= 0) {
            if (last >= 0) delta = total >= last ? total - last : total; // counters restart when the hotspot restarts
            else if (last == -1) delta = total;                         // hotspot just came on
        }
        SharedPreferences.Editor e = p.edit().putLong("lc_last", total >= 0 ? total : -1);
        if (delta > 0 && delta < 50L * 1024 * Store.MB) {
            String day = Store.today(), cyc = Store.cycleKey(c);
            long d = day.equals(p.getString("lc_day", "")) ? p.getLong("lc_dayB", 0) : 0;
            long m = cyc.equals(p.getString("lc_cyc", "")) ? p.getLong("lc_cycB", 0) : 0;
            e.putString("lc_day", day).putLong("lc_dayB", d + delta).putString("lc_cyc", cyc).putLong("lc_cycB", m + delta);
            JSONObject hist = Store.obj(c, "hist");
            try {
                hist.put(day, hist.optLong(day, 0) + delta);
                List<String> keys = new ArrayList<>();
                for (Iterator<String> it = hist.keys(); it.hasNext(); ) keys.add(it.next());
                Collections.sort(keys);
                while (keys.size() > 40) hist.remove(keys.remove(0));
            } catch (Exception ignored) {}
            Store.put(c, "hist", hist);
        }
        e.apply();
        if (delta > 0) cachedAt = 0;
    }

    public static synchronized JSONObject summary(Context c) {
        long now = System.currentTimeMillis();
        if (cached != null && now - cachedAt < 20000) return cached;
        JSONObject o = new JSONObject();
        try {
            JSONObject set = Store.settings(c);
            long today = -1, cycle = -1;
            String src = "app";
            if (hasAccess(c)) {
                today = tether(c, Store.dayStart(now), now + 3600000L);
                cycle = tether(c, Store.cycleStart(set.optInt("cycleDay", 1)), now + 3600000L);
                if (today >= 0 && cycle >= 0) src = "system";
            }
            if (!"system".equals(src)) {
                SharedPreferences p = Store.prefs(c);
                today = Store.today().equals(p.getString("lc_day", "")) ? p.getLong("lc_dayB", 0) : 0;
                cycle = Store.cycleKey(c).equals(p.getString("lc_cyc", "")) ? p.getLong("lc_cycB", 0) : 0;
            }
            o.put("today", today);
            o.put("cycle", cycle);
            o.put("src", src);
            o.put("cycleStart", Store.cycleKey(c));
        } catch (Exception ignored) {}
        cached = o;
        cachedAt = now;
        return o;
    }

    /** Last 7 days, oldest first. */
    public static JSONObject history(Context c) throws Exception {
        JSONArray days = new JSONArray(), vals = new JSONArray();
        boolean sys = hasAccess(c);
        JSONObject hist = Store.obj(c, "hist");
        long start = Store.dayStart(System.currentTimeMillis());
        for (int i = 6; i >= 0; i--) {
            java.util.Calendar k = java.util.Calendar.getInstance();
            k.setTimeInMillis(start);
            k.add(java.util.Calendar.DAY_OF_MONTH, -i);
            long a = k.getTimeInMillis();
            k.add(java.util.Calendar.DAY_OF_MONTH, 1);
            long b = k.getTimeInMillis();
            String day = Store.day(a);
            long v = sys ? tether(c, a, b) : hist.optLong(day, 0);
            days.put(day);
            vals.put(Math.max(0, v));
        }
        JSONObject o = new JSONObject();
        o.put("days", days);
        o.put("values", vals);
        o.put("src", sys ? "system" : "app");
        return o;
    }
}
