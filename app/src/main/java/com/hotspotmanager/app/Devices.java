package com.hotspotmanager.app;

import android.content.Context;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/** Names, blocking, last-seen and per-device usage. */
public final class Devices {
    private Devices() {}

    public static Set<String> blocked(Context c) { return Store.set(c, "blocked"); }

    /** Our blocked list plus anything already blocked in Android's hotspot settings. */
    public static Set<String> blockedAll(Context c) {
        Set<String> b = blocked(c);
        if (SysApi.available()) {
            try {
                JSONArray a = SysApi.describe(SysApi.getConfig()).getJSONArray("blocked");
                for (int i = 0; i < a.length(); i++) b.add(a.getString(i));
            } catch (Throwable ignored) {}
        }
        return b;
    }

    /** Returns null on success or a message. */
    public static synchronized String setBlocked(Context c, String mac, boolean on) {
        mac = mac.toLowerCase(Locale.US);
        Set<String> b = blockedAll(c);
        if (on) b.add(mac); else b.remove(mac);
        Store.putSet(c, "blocked", b);
        if (!on) {
            JSONObject lb = Store.obj(c, "limitBlocked");
            lb.remove(mac);
            Store.put(c, "limitBlocked", lb);
        }
        return apply(c, b);
    }

    public static String apply(Context c, Set<String> b) {
        boolean done = false;
        String err = null;
        if (SysApi.available()) {
            try { SysApi.setBlocked(b); done = true; } catch (Throwable t) { err = SysApi.msg(t); }
        }
        if (Priv.canRoot(c) && Firewall.ensure(c)) {
            Firewall.syncBlocks(c, Hotspot.snapshot(c), b);
            done = true;
        }
        Hotspot.invalidate();
        if (done) return null;
        return err != null ? err : "Blocking needs Shizuku (Android 11+) or root. See Setup.";
    }

    /**
     * Updates last-seen times and IPs. When markKnown is true, returns devices never seen before
     * (the first run learns everything silently).
     */
    public static synchronized List<String> track(Context c, Hotspot.Snapshot s, boolean markKnown) {
        List<String> fresh = new ArrayList<>();
        JSONObject seen = Store.obj(c, "seen"), ips = Store.obj(c, "lastIp");
        long now = System.currentTimeMillis();
        try {
            for (Hotspot.Client cl : s.clients) {
                seen.put(cl.mac, now);
                if (!cl.ip.isEmpty()) ips.put(cl.mac, cl.ip);
            }
            List<String> old = new ArrayList<>();
            for (Iterator<String> it = seen.keys(); it.hasNext(); ) {
                String k = it.next();
                if (now - seen.optLong(k) > 30L * 86400000L) old.add(k);
            }
            for (String k : old) { seen.remove(k); ips.remove(k); }
        } catch (Exception ignored) {}
        Store.put(c, "seen", seen);
        Store.put(c, "lastIp", ips);
        if (markKnown) {
            boolean first = !Store.prefs(c).contains("known");
            Set<String> known = Store.set(c, "known");
            boolean changed = first;
            for (Hotspot.Client cl : s.clients) {
                if (known.add(cl.mac)) {
                    changed = true;
                    if (!first) fresh.add(cl.mac);
                }
            }
            if (changed) Store.putSet(c, "known", known);
        }
        return fresh;
    }

    public static String name(Context c, String mac) {
        String n = Store.obj(c, "names").optString(mac, "");
        return n.isEmpty() ? "Device " + mac.substring(Math.max(0, mac.length() - 5)).toUpperCase(Locale.US) : n;
    }

    /** Root: count per-device data and apply per-device daily limits. Returns devices that just hit their limit. */
    public static synchronized List<String> rootTick(Context c, Hotspot.Snapshot s) {
        List<String> hit = new ArrayList<>();
        Map<String, String> ipToMac = new HashMap<>();
        for (Hotspot.Client cl : s.clients) if (!cl.ip.isEmpty()) ipToMac.put(cl.ip, cl.mac);
        Map<String, long[]> acct = Firewall.readAcct(c, s);
        String day = Store.today(), cyc = Store.cycleKey(c);
        JSONObject use = Store.obj(c, "devUse");
        try {
            for (Map.Entry<String, long[]> e : acct.entrySet()) {
                String mac = ipToMac.get(e.getKey());
                if (mac == null) continue;
                long add = e.getValue()[0] + e.getValue()[1];
                if (add <= 0) continue;
                JSONObject u = use.optJSONObject(mac);
                if (u == null) u = new JSONObject();
                if (!day.equals(u.optString("d"))) { u.put("d", day); u.put("db", 0); }
                if (!cyc.equals(u.optString("c"))) { u.put("c", cyc); u.put("cb", 0); }
                u.put("db", u.optLong("db") + add);
                u.put("cb", u.optLong("cb") + add);
                use.put(mac, u);
            }
        } catch (Exception ignored) {}
        Store.put(c, "devUse", use);

        JSONObject lim = Store.obj(c, "devLimit");
        Set<String> blocked = blocked(c);
        JSONObject lb = Store.obj(c, "limitBlocked");
        boolean changed = false;
        for (Iterator<String> it = lim.keys(); it.hasNext(); ) {
            String mac = it.next();
            long limit = lim.optLong(mac) * Store.MB;
            JSONObject u = use.optJSONObject(mac);
            if (limit <= 0 || u == null || !day.equals(u.optString("d"))) continue;
            if (u.optLong("db") >= limit && !blocked.contains(mac)) {
                blocked.add(mac);
                try { lb.put(mac, day); } catch (Exception ignored) {}
                hit.add(mac);
                changed = true;
            }
        }
        if (changed) {
            Store.putSet(c, "blocked", blocked);
            Store.put(c, "limitBlocked", lb);
            apply(c, blocked);
        } else {
            Firewall.syncBlocks(c, s, blocked);
        }
        return hit;
    }

    /** Unblocks devices that were blocked by their daily limit on an earlier day. */
    public static synchronized void releaseExpired(Context c) {
        JSONObject lb = Store.obj(c, "limitBlocked");
        if (lb.length() == 0) return;
        String day = Store.today();
        List<String> free = new ArrayList<>();
        for (Iterator<String> it = lb.keys(); it.hasNext(); ) {
            String mac = it.next();
            if (!day.equals(lb.optString(mac))) free.add(mac);
        }
        if (free.isEmpty()) return;
        Set<String> b = blockedAll(c);
        for (String mac : free) { b.remove(mac); lb.remove(mac); }
        Store.putSet(c, "blocked", b);
        Store.put(c, "limitBlocked", lb);
        apply(c, b);
    }

    public static JSONObject list(Context c) throws Exception {
        Hotspot.Snapshot s = Hotspot.snapshot(c);
        track(c, s, false);
        JSONObject names = Store.obj(c, "names"), lim = Store.obj(c, "devLimit"), use = Store.obj(c, "devUse"),
                seen = Store.obj(c, "seen"), ips = Store.obj(c, "lastIp"), lb = Store.obj(c, "limitBlocked");
        Set<String> blocked = blockedAll(c);
        String day = Store.today(), cyc = Store.cycleKey(c);
        JSONArray list = new JSONArray();
        java.util.HashSet<String> shown = new java.util.HashSet<>();
        for (Hotspot.Client cl : s.clients) {
            list.put(item(cl.mac, cl.ip, cl.state, true, cl.usb, names, lim, use, seen, blocked, lb, day, cyc));
            shown.add(cl.mac);
        }
        List<String> rest = new ArrayList<>(blocked);
        for (Iterator<String> it = seen.keys(); it.hasNext(); ) {
            String k = it.next();
            if (!rest.contains(k) && System.currentTimeMillis() - seen.optLong(k) < 7L * 86400000L) rest.add(k);
        }
        for (String mac : rest) {
            if (shown.contains(mac)) continue;
            list.put(item(mac, ips.optString(mac, ""), "", false, false, names, lim, use, seen, blocked, lb, day, cyc));
            shown.add(mac);
        }
        JSONObject o = new JSONObject();
        o.put("list", list);
        o.put("on", s.on);
        o.put("exact", s.exact);
        o.put("privileged", s.privileged);
        o.put("root", Priv.canRoot(c));
        o.put("api", SysApi.available());
        return o;
    }

    private static JSONObject item(String mac, String ip, String state, boolean connected, boolean usb, JSONObject names,
                                   JSONObject lim, JSONObject use, JSONObject seen, Set<String> blocked, JSONObject lb,
                                   String day, String cyc) throws Exception {
        JSONObject o = new JSONObject();
        o.put("mac", mac);
        o.put("name", names.optString(mac, ""));
        o.put("ip", ip);
        o.put("state", state);
        o.put("connected", connected);
        o.put("usb", usb);
        o.put("private", Hotspot.isPrivateMac(mac));
        o.put("blocked", blocked.contains(mac));
        o.put("limitBlocked", lb.has(mac));
        o.put("limitMB", lim.optLong(mac, 0));
        o.put("seen", seen.optLong(mac, 0));
        JSONObject u = use.optJSONObject(mac);
        o.put("today", u != null && day.equals(u.optString("d")) ? u.optLong("db") : 0);
        o.put("cycle", u != null && cyc.equals(u.optString("c")) ? u.optLong("cb") : 0);
        return o;
    }
}
