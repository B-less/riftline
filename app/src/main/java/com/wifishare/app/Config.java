package com.wifishare.app;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Environment;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Settings, saved in SharedPreferences as JSON. */
public class Config {
    static class Share {
        final String id; final String path;
        Share(String id, String path) { this.id = id; this.path = path; }
    }

    private static final SecureRandom RND = new SecureRandom();
    private final SharedPreferences prefs;
    int port = 8080;
    String pin;
    boolean requirePin = true;
    boolean allowUpload = false;
    final List<Share> shares = new ArrayList<>();

    Config(Context ctx) {
        prefs = ctx.getSharedPreferences("wifishare", Context.MODE_PRIVATE);
        pin = newPin();
        try {
            String raw = prefs.getString("config", null);
            if (raw != null) {
                JSONObject o = new JSONObject(raw);
                port = o.optInt("port", 8080);
                pin = o.optString("pin", pin);
                requirePin = o.optBoolean("requirePin", true);
                allowUpload = o.optBoolean("allowUpload", false);
                JSONArray a = o.optJSONArray("shares");
                if (a != null) for (int i = 0; i < a.length(); i++) {
                    JSONObject s = a.getJSONObject(i);
                    shares.add(new Share(s.getString("id"), s.getString("path")));
                }
            } else {
                File def = new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "WiFi Share");
                shares.add(new Share(newId(), def.getAbsolutePath()));
            }
        } catch (Exception ignored) {}
        save();
    }

    /** Create the default folder once storage permission exists. */
    void ensureDefaultFolder() {
        for (Share s : shares) {
            File f = new File(s.path);
            if (!f.exists() && f.getName().equals("WiFi Share")) //noinspection ResultOfMethodCallIgnored
                f.mkdirs();
        }
    }

    synchronized Share findShare(String id) {
        for (Share s : shares) if (s.id.equals(id)) return s;
        return null;
    }

    synchronized void save() {
        try {
            JSONObject o = new JSONObject();
            o.put("port", port); o.put("pin", pin); o.put("requirePin", requirePin); o.put("allowUpload", allowUpload);
            JSONArray a = new JSONArray();
            for (Share s : shares) a.put(new JSONObject().put("id", s.id).put("path", s.path));
            o.put("shares", a);
            prefs.edit().putString("config", o.toString()).apply();
        } catch (Exception ignored) {}
    }

    static String newPin() { return String.format(Locale.ROOT, "%06d", RND.nextInt(1000000)); }

    static String newId() {
        byte[] b = new byte[4]; RND.nextBytes(b);
        return HttpServer.hex(b);
    }
}
