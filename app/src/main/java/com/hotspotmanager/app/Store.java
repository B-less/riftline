package com.hotspotmanager.app;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Date;
import java.util.Iterator;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Set;

/** Small JSON store on top of SharedPreferences. */
public final class Store {
    private Store() {}

    public static final long MB = 1024L * 1024L;

    public static SharedPreferences prefs(Context c) {
        return c.getApplicationContext().getSharedPreferences("hsm", Context.MODE_PRIVATE);
    }

    public static synchronized JSONObject obj(Context c, String key) {
        try { return new JSONObject(prefs(c).getString(key, "{}")); } catch (Exception e) { return new JSONObject(); }
    }

    public static synchronized void put(Context c, String key, JSONObject o) {
        prefs(c).edit().putString(key, o.toString()).apply();
    }

    public static synchronized Set<String> set(Context c, String key) {
        Set<String> s = new LinkedHashSet<>();
        try {
            JSONArray a = new JSONArray(prefs(c).getString(key, "[]"));
            for (int i = 0; i < a.length(); i++) s.add(a.getString(i));
        } catch (Exception ignored) {}
        return s;
    }

    public static synchronized void putSet(Context c, String key, Set<String> s) {
        JSONArray a = new JSONArray();
        for (String v : s) a.put(v);
        prefs(c).edit().putString(key, a.toString()).apply();
    }

    public static JSONObject defaults() {
        JSONObject d = new JSONObject();
        try {
            d.put("dayLimitMB", 0);
            d.put("monthLimitMB", 0);
            d.put("cycleDay", 1);
            d.put("warnPct", 80);
            d.put("limitAction", "notify");
            d.put("onAt", "");
            d.put("offAt", "");
            d.put("idleOffMin", 0);
            d.put("batteryOff", 0);
            d.put("bootOn", false);
            d.put("notifyNew", true);
            d.put("watch", true);
        } catch (Exception ignored) {}
        return d;
    }

    public static JSONObject settings(Context c) {
        JSONObject d = defaults();
        JSONObject s = obj(c, "settings");
        try {
            for (Iterator<String> it = s.keys(); it.hasNext(); ) { String k = it.next(); d.put(k, s.get(k)); }
        } catch (Exception ignored) {}
        return d;
    }

    public static void saveSettings(Context c, JSONObject changes) {
        JSONObject s = settings(c);
        try {
            for (Iterator<String> it = changes.keys(); it.hasNext(); ) { String k = it.next(); s.put(k, changes.get(k)); }
        } catch (Exception ignored) {}
        put(c, "settings", s);
    }

    public static String today() { return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(new Date()); }

    public static String day(long t) { return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(new Date(t)); }

    public static long dayStart(long t) {
        Calendar k = Calendar.getInstance();
        k.setTimeInMillis(t);
        k.set(Calendar.HOUR_OF_DAY, 0);
        k.set(Calendar.MINUTE, 0);
        k.set(Calendar.SECOND, 0);
        k.set(Calendar.MILLISECOND, 0);
        return k.getTimeInMillis();
    }

    /** Start of the current data cycle (the cycle starts on cycleDay each month). */
    public static long cycleStart(int cycleDay) {
        cycleDay = Math.max(1, Math.min(28, cycleDay));
        Calendar k = Calendar.getInstance();
        k.setTimeInMillis(dayStart(System.currentTimeMillis()));
        if (k.get(Calendar.DAY_OF_MONTH) < cycleDay) k.add(Calendar.MONTH, -1);
        k.set(Calendar.DAY_OF_MONTH, cycleDay);
        return k.getTimeInMillis();
    }

    public static int cycleDay(Context c) { return settings(c).optInt("cycleDay", 1); }

    public static String cycleKey(Context c) { return day(cycleStart(cycleDay(c))); }
}
