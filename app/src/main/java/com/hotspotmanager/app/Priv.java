package com.hotspotmanager.app;

import android.content.Context;
import android.content.pm.PackageManager;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.lang.reflect.Method;

import rikka.shizuku.Shizuku;

/**
 * Runs privileged shell commands.
 * Shizuku gives "shell" (ADB) rights without root, or root rights if Shizuku was started with root.
 * "su" is used when the user turned on root mode.
 */
public final class Priv {
    private Priv() {}

    public static final class Result {
        public final int code;
        public final String out;
        Result(int c, String o) { code = c; out = o == null ? "" : o; }
        public boolean ok() { return code == 0; }
    }

    private static volatile Boolean root;
    private static volatile long rootCheckedAt;
    private static Method newProcess;

    public static boolean shizukuRunning() {
        try { return Shizuku.pingBinder(); } catch (Throwable t) { return false; }
    }

    public static boolean shizukuGranted() {
        try {
            return Shizuku.pingBinder() && !Shizuku.isPreV11()
                    && Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED;
        } catch (Throwable t) { return false; }
    }

    /** 0 = root, 2000 = shell (ADB), -1 = not available */
    public static int shizukuUid() {
        try { return shizukuGranted() ? Shizuku.getUid() : -1; } catch (Throwable t) { return -1; }
    }

    public static boolean rootAllowed(Context c) { return Store.prefs(c).getBoolean("rootAllowed", false); }

    public static boolean hasRoot(Context c) {
        if (!rootAllowed(c)) return false;
        long now = System.currentTimeMillis();
        Boolean r = root;
        if (r != null && (r || now - rootCheckedAt < 60000)) return r;
        Result res = run(new String[]{"su", "-c", "id"}, 25);
        r = res.out.contains("uid=0");
        root = r;
        rootCheckedAt = now;
        return r;
    }

    public static void resetRoot() { root = null; }

    /** ADB-level rights or better. */
    public static boolean canShell(Context c) { return shizukuGranted() || hasRoot(c); }

    /** Full root rights (needed for the firewall). */
    public static boolean canRoot(Context c) { return shizukuUid() == 0 || hasRoot(c); }

    public static Result sh(Context c, String cmd) {
        if (shizukuGranted()) return shizuku(cmd);
        if (hasRoot(c)) return run(new String[]{"su", "-c", cmd}, 20);
        return new Result(-1, "No Shizuku or root access");
    }

    public static Result rootSh(Context c, String cmd) {
        if (shizukuUid() == 0) return shizuku(cmd);
        if (hasRoot(c)) return run(new String[]{"su", "-c", cmd}, 20);
        return new Result(-1, "Needs root");
    }

    private static Result shizuku(String cmd) {
        try {
            if (newProcess == null) {
                Method m = Shizuku.class.getDeclaredMethod("newProcess", String[].class, String[].class, String.class);
                m.setAccessible(true);
                newProcess = m;
            }
            Process p = (Process) newProcess.invoke(null, new String[]{"sh", "-c", cmd}, null, null);
            return collect(p, 20);
        } catch (Throwable t) {
            return new Result(-1, "Shizuku: " + SysApi.msg(t));
        }
    }

    static Result run(String[] argv, int timeoutSec) {
        try { return collect(Runtime.getRuntime().exec(argv), timeoutSec); }
        catch (Throwable t) { return new Result(-1, String.valueOf(t.getMessage())); }
    }

    private static Result collect(final Process p, int timeoutSec) throws InterruptedException {
        final ByteArrayOutputStream out = new ByteArrayOutputStream();
        Thread a = pump(p.getInputStream(), out), b = pump(p.getErrorStream(), out);
        try { p.getOutputStream().close(); } catch (Exception ignored) {}
        final int[] code = {-2};
        Thread w = new Thread(() -> { try { code[0] = p.waitFor(); } catch (Exception ignored) {} });
        w.setDaemon(true);
        w.start();
        w.join(timeoutSec * 1000L);
        if (w.isAlive()) { try { p.destroy(); } catch (Exception ignored) {} }
        a.join(1500);
        b.join(1500);
        String s;
        synchronized (out) { s = out.toString(); }
        return new Result(code[0], s);
    }

    private static Thread pump(final InputStream in, final ByteArrayOutputStream out) {
        Thread t = new Thread(() -> {
            byte[] buf = new byte[8192];
            int n;
            try {
                while ((n = in.read(buf)) > 0) synchronized (out) { out.write(buf, 0, n); }
            } catch (Exception ignored) {}
        });
        t.setDaemon(true);
        t.start();
        return t;
    }

    /** Single-quote a value for sh. */
    public static String q(String s) { return "'" + (s == null ? "" : s).replace("'", "'\\''") + "'"; }
}
