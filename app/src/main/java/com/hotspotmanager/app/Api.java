package com.hotspotmanager.app;

import android.app.NotificationManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.PowerManager;
import android.provider.Settings;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.EncodeHintType;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;

import org.json.JSONArray;
import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/** Everything the screen asks for (runs off the UI thread). */
public final class Api {
    private Api() {}

    private static long lastT, lastRx = -1, lastTx = -1;
    private static double rateDown, rateUp;

    public static JSONObject handle(Context c, String m, JSONObject a) throws Exception {
        switch (m) {
            case "status": return status(c);
            case "devices": return Devices.list(c);
            case "setHotspot": {
                String e = Hotspot.setOn(c, a.optBoolean("on"));
                if ("NO_ACCESS".equals(e)) return new JSONObject().put("noAccess", true);
                return res(e, null);
            }
            case "saveConfig": return saveConfig(c, a);
            case "block": return res(Devices.setBlocked(c, a.getString("mac"), a.optBoolean("on")), null);
            case "rename": {
                JSONObject n = Store.obj(c, "names");
                String v = a.optString("name").trim();
                if (v.isEmpty()) n.remove(a.getString("mac")); else n.put(a.getString("mac"), v);
                Store.put(c, "names", n);
                return ok();
            }
            case "devLimit": {
                JSONObject l = Store.obj(c, "devLimit");
                long mb = a.optLong("mb", 0);
                if (mb <= 0) l.remove(a.getString("mac")); else l.put(a.getString("mac"), mb);
                Store.put(c, "devLimit", l);
                return ok();
            }
            case "forget": {
                String mac = a.getString("mac");
                for (String k : new String[]{"seen", "lastIp", "names", "devLimit", "devUse"}) {
                    JSONObject o = Store.obj(c, k);
                    o.remove(mac);
                    Store.put(c, k, o);
                }
                return ok();
            }
            case "saveSettings": {
                Store.saveSettings(c, a);
                WatchService.sync(c);
                return ok();
            }
            case "history": return Usage.history(c);
            case "qr": return qr(a.optString("text"));
            case "offload": {
                Priv.Result r = Priv.sh(c, "settings put global tether_offload_disabled " + (a.optBoolean("disabled") ? 1 : 0));
                return res(r.ok() ? null : r.out.trim(), "Restart the hotspot for this to take effect.");
            }
            case "grantUsage": {
                Priv.Result r = Priv.sh(c, "appops set " + c.getPackageName() + " GET_USAGE_STATS allow");
                return res(Usage.hasAccess(c) ? null : (r.out.trim().isEmpty() ? "Could not grant it." : r.out.trim()), null);
            }
            case "enableRoot": {
                boolean on = a.optBoolean("on", true);
                Store.prefs(c).edit().putBoolean("rootAllowed", on).apply();
                Priv.resetRoot();
                if (!on) return ok();
                if (!Priv.hasRoot(c)) {
                    Store.prefs(c).edit().putBoolean("rootAllowed", false).apply();
                    Priv.resetRoot();
                    return err("Root isn't available, or the request was denied in your root app.");
                }
                Priv.sh(c, "appops set " + c.getPackageName() + " GET_USAGE_STATS allow");
                return ok();
            }
        }
        throw new IllegalArgumentException("Unknown request: " + m);
    }

    private static JSONObject status(Context c) throws Exception {
        Hotspot.Snapshot s = Hotspot.snapshot(c);
        Usage.account(c, s);
        JSONObject o = new JSONObject();
        o.put("sdk", Build.VERSION.SDK_INT);
        o.put("android", Build.VERSION.RELEASE);
        o.put("model", Build.MANUFACTURER + " " + Build.MODEL);

        JSONObject acc = new JSONObject();
        acc.put("shizukuInstalled", installed(c, "moe.shizuku.privileged.api"));
        acc.put("shizukuRunning", Priv.shizukuRunning());
        acc.put("shizukuGranted", Priv.shizukuGranted());
        acc.put("shizukuUid", Priv.shizukuUid());
        acc.put("rootAllowed", Priv.rootAllowed(c));
        acc.put("root", Priv.canRoot(c));
        acc.put("shell", s.privileged);
        acc.put("api", SysApi.available());
        acc.put("usage", Usage.hasAccess(c));
        NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
        acc.put("notif", nm != null && nm.areNotificationsEnabled());
        PowerManager pm = (PowerManager) c.getSystemService(Context.POWER_SERVICE);
        acc.put("battery", pm != null && pm.isIgnoringBatteryOptimizations(c.getPackageName()));
        o.put("access", acc);

        synchronized (Api.class) {
            if (s.rx >= 0 && lastRx >= 0 && s.time > lastT) {
                double dt = (s.time - lastT) / 1000.0;
                rateDown = Math.max(0, (s.tx - lastTx) / dt);
                rateUp = Math.max(0, (s.rx - lastRx) / dt);
            } else if (s.rx < 0) { rateDown = 0; rateUp = 0; }
            if (s.time > lastT) { lastT = s.time; lastRx = s.rx; lastTx = s.tx; }
        }
        JSONObject ap = new JSONObject();
        ap.put("on", s.on);
        ap.put("state", s.apState);
        ap.put("ifaces", new JSONArray(s.ifaces));
        ap.put("clients", s.clients.size());
        ap.put("exact", s.exact);
        ap.put("session", s.rx >= 0 ? s.rx + s.tx : -1);
        ap.put("down", rateDown);
        ap.put("up", rateUp);
        o.put("ap", ap);
        o.put("usage", Usage.summary(c));
        o.put("config", config(c));
        o.put("settings", Store.settings(c));
        o.put("watch", WatchService.running);
        int off = 0;
        try { off = Settings.Global.getInt(c.getContentResolver(), "tether_offload_disabled", 0); } catch (Throwable ignored) {}
        o.put("offloadDisabled", off == 1);
        return o;
    }

    static JSONObject config(Context c) throws Exception {
        if (SysApi.available()) {
            try { return SysApi.describe(SysApi.getConfig()); } catch (Throwable ignored) {}
        }
        JSONObject o = new JSONObject();
        o.put("ssid", Store.prefs(c).getString("ssid", ""));
        o.put("pass", Store.prefs(c).getString("pass", ""));
        o.put("security", Store.prefs(c).getInt("security", SysApi.SEC_WPA2));
        o.put("src", "saved");
        return o;
    }

    private static JSONObject saveConfig(Context c, JSONObject a) throws Exception {
        String ssid = a.optString("ssid").trim(), pass = a.optString("pass");
        int sec = a.optInt("security", SysApi.SEC_WPA2);
        int len = ssid.getBytes(StandardCharsets.UTF_8).length;
        if (len < 1 || len > 32) return err("The name must be 1 to 32 characters.");
        if (sec != SysApi.SEC_OPEN && (pass.length() < 8 || pass.length() > 63))
            return err("The password must be 8 to 63 characters.");
        Store.prefs(c).edit().putString("ssid", ssid).putString("pass", pass).putInt("security", sec).apply();

        if (SysApi.available()) {
            Map<String, Object> ch = new HashMap<>();
            ch.put("ssid", ssid);
            ch.put("pass", pass);
            ch.put("security", sec);
            if (a.has("hidden")) ch.put("hidden", a.optBoolean("hidden"));
            if (a.has("band") && a.optInt("band") > 0) ch.put("band", a.optInt("band"));
            if (a.has("maxClients")) ch.put("maxClients", Math.max(0, a.optInt("maxClients")));
            SysApi.setConfig(ch);
            return res(null, "Saved in Android. Devices need to reconnect if you changed the name or password.");
        }
        if (Priv.canShell(c)) {
            Hotspot.Snapshot s = Hotspot.snapshot(c, 0);
            if (s.on) {
                Priv.sh(c, "cmd wifi stop-softap");
                Thread.sleep(1500);
                String e = Hotspot.setOn(c, true);
                if (e != null && !"NO_ACCESS".equals(e)) return res(null, "Saved, but restarting the hotspot failed: " + e);
            }
            return res(null, "Saved. The app uses these when it turns the hotspot on. Android's Settings may still show the old name.");
        }
        return res(null, "Saved in the app (used for the join QR code). To change the real hotspot, connect Shizuku or root, or edit it in Android settings.");
    }

    static boolean installed(Context c, String pkg) {
        try { c.getPackageManager().getPackageInfo(pkg, 0); return true; }
        catch (PackageManager.NameNotFoundException e) { return false; }
    }

    private static JSONObject qr(String text) throws Exception {
        Map<EncodeHintType, Object> h = new HashMap<>();
        h.put(EncodeHintType.MARGIN, 1);
        h.put(EncodeHintType.CHARACTER_SET, "UTF-8");
        BitMatrix m = new QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 0, 0, h);
        int w = m.getWidth();
        StringBuilder sb = new StringBuilder(w * w);
        for (int y = 0; y < w; y++) for (int x = 0; x < w; x++) sb.append(m.get(x, y) ? '1' : '0');
        return new JSONObject().put("size", w).put("bits", sb.toString());
    }

    static JSONObject ok() throws Exception { return new JSONObject().put("ok", true); }

    static JSONObject err(String m) throws Exception { return new JSONObject().put("error", m); }

    static JSONObject res(String error, String msg) throws Exception {
        if (error != null) return err(error);
        JSONObject o = ok();
        if (msg != null) o.put("msg", msg);
        return o;
    }
}
