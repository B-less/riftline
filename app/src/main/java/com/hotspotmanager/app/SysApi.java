package com.hotspotmanager.app;

import android.content.Context;
import android.content.ContextWrapper;
import android.net.MacAddress;
import android.net.wifi.SoftApConfiguration;
import android.os.Build;
import android.os.IBinder;

import org.json.JSONArray;
import org.json.JSONObject;
import org.lsposed.hiddenapibypass.HiddenApiBypass;

import java.lang.reflect.Constructor;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executor;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;

import rikka.shizuku.ShizukuBinderWrapper;
import rikka.shizuku.SystemServiceHelper;

/**
 * Android's own hotspot controls (the ones the Settings app uses), called with Shizuku's rights.
 * Needs Android 11+ and Shizuku.
 */
public final class SysApi {
    private SysApi() {}

    public static final int SEC_OPEN = 0, SEC_WPA2 = 1, SEC_WPA3_TRANSITION = 2, SEC_WPA3 = 3;

    private static boolean bypassed;
    private static Object tetheringManager;

    public static synchronized void bypass() {
        if (bypassed) return;
        bypassed = true;
        if (Build.VERSION.SDK_INT >= 28) {
            try { HiddenApiBypass.addHiddenApiExemptions("L"); } catch (Throwable ignored) {}
        }
    }

    public static boolean available() { return Build.VERSION.SDK_INT >= 30 && Priv.shizukuGranted(); }

    public static String msg(Throwable t) {
        while ((t instanceof InvocationTargetException || t instanceof RuntimeException) && t.getCause() != null && t.getCause() != t)
            t = t.getCause();
        String m = t.getMessage();
        return (m == null || m.isEmpty()) ? t.getClass().getSimpleName() : m;
    }

    // ---------------------------------------------------------------- Wi-Fi service

    private static Class<?> iface() throws Exception { return Class.forName("android.net.wifi.IWifiManager"); }

    private static Object wifi() throws Exception {
        bypass();
        IBinder b = SystemServiceHelper.getSystemService("wifi");
        if (b == null) throw new IllegalStateException("Wi-Fi service not found");
        Class<?> stub = Class.forName("android.net.wifi.IWifiManager$Stub");
        return stub.getMethod("asInterface", IBinder.class).invoke(null, new ShizukuBinderWrapper(b));
    }

    private static Method find(Class<?> c, String name, int params) {
        for (Method m : c.getMethods())
            if (m.getName().equals(name) && m.getParameterTypes().length == params) return m;
        for (Method m : c.getDeclaredMethods())
            if (m.getName().equals(name) && m.getParameterTypes().length == params) { m.setAccessible(true); return m; }
        throw new UnsupportedOperationException(name + " is not available on this Android version");
    }

    private static Object call(Object o, String name, Class<?>[] types, Object... args) throws Exception {
        Method m = o.getClass().getMethod(name, types);
        return m.invoke(o, args);
    }

    private static Object get(Object o, String name, Object fallback) {
        try { return o.getClass().getMethod(name).invoke(o); } catch (Throwable t) { return fallback; }
    }

    public static SoftApConfiguration getConfig() throws Exception {
        Object w = wifi();
        return (SoftApConfiguration) find(iface(), "getSoftApConfiguration", 0).invoke(w);
    }

    @SuppressWarnings("deprecation")
    public static String ssid(SoftApConfiguration c) {
        String s = c.getSsid();
        if (s == null && Build.VERSION.SDK_INT >= 33 && c.getWifiSsid() != null) {
            s = c.getWifiSsid().toString();
            if (s.length() >= 2 && s.startsWith("\"") && s.endsWith("\"")) s = s.substring(1, s.length() - 1);
        }
        return s == null ? "" : s;
    }

    @SuppressWarnings("unchecked")
    public static JSONObject describe(SoftApConfiguration c) throws Exception {
        JSONObject o = new JSONObject();
        o.put("ssid", ssid(c));
        o.put("pass", c.getPassphrase() == null ? "" : c.getPassphrase());
        o.put("security", c.getSecurityType());
        o.put("hidden", c.isHiddenSsid());
        o.put("band", get(c, "getBand", 1));
        o.put("maxClients", get(c, "getMaxNumberOfClients", 0));
        o.put("autoOff", get(c, "isAutoShutdownEnabled", true));
        JSONArray bl = new JSONArray();
        Object list = get(c, "getBlockedClientList", null);
        if (list instanceof Collection) for (Object m : (Collection<Object>) list) bl.put(m.toString().toLowerCase(Locale.US));
        o.put("blocked", bl);
        o.put("src", "system");
        return o;
    }

    /** Change some hotspot settings and save them in Android (same as editing them in Settings). */
    public static void setConfig(Map<String, Object> ch) throws Exception {
        SoftApConfiguration cur = getConfig();
        Class<?> bc = Class.forName("android.net.wifi.SoftApConfiguration$Builder");
        Object b = bc.getConstructor(SoftApConfiguration.class).newInstance(cur);
        if (ch.containsKey("ssid")) {
            String s = (String) ch.get("ssid");
            boolean done = false;
            if (Build.VERSION.SDK_INT >= 33) {
                try {
                    android.net.wifi.WifiSsid ws = android.net.wifi.WifiSsid.fromBytes(s.getBytes(StandardCharsets.UTF_8));
                    call(b, "setWifiSsid", new Class[]{android.net.wifi.WifiSsid.class}, ws);
                    done = true;
                } catch (Throwable ignored) {}
            }
            if (!done) call(b, "setSsid", new Class[]{String.class}, s);
        }
        if (ch.containsKey("pass") || ch.containsKey("security")) {
            int sec = ch.containsKey("security") ? (Integer) ch.get("security") : cur.getSecurityType();
            String pass = ch.containsKey("pass") ? (String) ch.get("pass") : cur.getPassphrase();
            call(b, "setPassphrase", new Class[]{String.class, int.class}, sec == SEC_OPEN ? null : pass, sec);
        }
        if (ch.containsKey("hidden")) call(b, "setHiddenSsid", new Class[]{boolean.class}, ch.get("hidden"));
        if (ch.containsKey("band")) call(b, "setBand", new Class[]{int.class}, ch.get("band"));
        if (ch.containsKey("maxClients")) call(b, "setMaxNumberOfClients", new Class[]{int.class}, ch.get("maxClients"));
        if (ch.containsKey("blocked")) call(b, "setBlockedClientList", new Class[]{List.class}, ch.get("blocked"));
        SoftApConfiguration cfg = (SoftApConfiguration) bc.getMethod("build").invoke(b);
        Object w = wifi();
        Object ok = find(iface(), "setSoftApConfiguration", 2).invoke(w, cfg, "com.android.shell");
        if (Boolean.FALSE.equals(ok)) throw new IllegalStateException("Android rejected these hotspot settings.");
    }

    public static void setBlocked(Collection<String> macs) throws Exception {
        List<MacAddress> list = new ArrayList<>();
        for (String m : macs) {
            try { list.add(MacAddress.fromString(m)); } catch (Exception ignored) {}
        }
        java.util.HashMap<String, Object> ch = new java.util.HashMap<>();
        ch.put("blocked", list);
        setConfig(ch);
    }

    // ---------------------------------------------------------------- Tethering (turn on/off)

    private static synchronized Object tm(Context ctx) throws Exception {
        if (tetheringManager != null) return tetheringManager;
        bypass();
        Context sc = new ContextWrapper(ctx.getApplicationContext()) {
            @Override public String getOpPackageName() { return "com.android.shell"; }
            @Override public String getPackageName() { return "com.android.shell"; }
        };
        Class<?> tmc = Class.forName("android.net.TetheringManager");
        Constructor<?> k = tmc.getDeclaredConstructor(Context.class, Supplier.class);
        k.setAccessible(true);
        Supplier<IBinder> sup = () -> new ShizukuBinderWrapper(SystemServiceHelper.getSystemService("tethering"));
        tetheringManager = k.newInstance(sc, sup);
        return tetheringManager;
    }

    public static void setTethering(Context ctx, boolean on) throws Exception {
        try {
            doTethering(ctx, on);
        } catch (Exception first) {
            synchronized (SysApi.class) { tetheringManager = null; } // Shizuku may have restarted; try once more
            doTethering(ctx, on);
        }
    }

    private static void doTethering(Context ctx, boolean on) throws Exception {
        Object tm = tm(ctx);
        Class<?> tmc = tm.getClass();
        if (!on) {
            tmc.getMethod("stopTethering", int.class).invoke(tm, 0 /* TETHERING_WIFI */);
            return;
        }
        Class<?> cbc = Class.forName("android.net.TetheringManager$StartTetheringCallback");
        final CountDownLatch latch = new CountDownLatch(1);
        final int[] err = {-1};
        Object cb = Proxy.newProxyInstance(cbc.getClassLoader(), new Class[]{cbc}, (p, m, a) -> {
            switch (m.getName()) {
                case "onTetheringStarted": err[0] = 0; latch.countDown(); return null;
                case "onTetheringFailed": err[0] = a != null && a.length > 0 ? (Integer) a[0] : 99; latch.countDown(); return null;
                case "hashCode": return System.identityHashCode(p);
                case "equals": return a != null && a.length > 0 && p == a[0];
                case "toString": return "HotspotManagerCallback";
                default: return null;
            }
        });
        Executor ex = Runnable::run;
        Method start = tmc.getMethod("startTethering", int.class, Executor.class, cbc);
        start.invoke(tm, 0 /* TETHERING_WIFI */, ex, cb);
        if (!latch.await(10, TimeUnit.SECONDS)) throw new IllegalStateException("Android did not answer in time.");
        if (err[0] != 0) throw new IllegalStateException(tetherError(err[0]));
    }

    private static String tetherError(int e) {
        switch (e) {
            case 3: return "Hotspot is not supported right now (error 3).";
            case 5: return "Hotspot is not available. Check mobile data and SIM (error 5).";
            case 13: return "Your carrier blocks hotspot on this plan (error 13).";
            case 14: return "No permission to start hotspot (error 14).";
            default: return "Android could not start the hotspot (error " + e + ").";
        }
    }
}
