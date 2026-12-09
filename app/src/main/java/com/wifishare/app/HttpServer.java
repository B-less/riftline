package com.wifishare.app;

import android.content.Context;
import android.os.Build;
import android.os.Environment;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.EncodeHintType;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.net.BindException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Date;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TimeZone;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.zip.Deflater;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/** Small HTTP/1.1 server (one request per connection) that serves the shared files. */
public class HttpServer {
    static final String VERSION = "1.0.0";
    private final Context ctx;
    private final Config cfg;
    private final String indexHtml;
    private ServerSocket server;
    private ExecutorService pool;
    private volatile boolean running;
    private int port;
    private final Set<String> sessions = Collections.newSetFromMap(new ConcurrentHashMap<>());
    private final Map<String, long[]> failures = new ConcurrentHashMap<>(); // ip -> {count, until}
    private final List<JSONObject> activity = Collections.synchronizedList(new ArrayList<>());
    private final SecureRandom rnd = new SecureRandom();

    static class HttpError extends Exception {
        final int status;
        HttpError(int status, String msg) { super(msg); this.status = status; }
    }

    static class Req {
        String method, path, rawQuery, ip;
        Map<String, List<String>> query = new HashMap<>();
        Map<String, String> headers = new HashMap<>();
        InputStream in;
        long contentLength = -1;
        String q(String k) { List<String> v = query.get(k); return v == null || v.isEmpty() ? null : v.get(0); }
        List<String> qAll(String k) { List<String> v = query.get(k); return v == null ? new ArrayList<>() : v; }
        String h(String k) { return headers.get(k); }
    }

    public HttpServer(Context ctx, Config cfg) throws IOException {
        this.ctx = ctx;
        this.cfg = cfg;
        try (InputStream is = ctx.getAssets().open("index.html")) {
            indexHtml = new String(readAll(is, 2_000_000), StandardCharsets.UTF_8);
        }
    }

    public int getPort() { return port; }

    public synchronized void start() throws IOException {
        int p = cfg.port;
        IOException last = null;
        for (int i = 0; i < 15; i++) {
            try {
                ServerSocket s = new ServerSocket();
                s.setReuseAddress(true);
                s.bind(new InetSocketAddress(p + i), 50);
                server = s; port = p + i; last = null; break;
            } catch (BindException e) { last = e; }
        }
        if (last != null) throw last;
        running = true;
        pool = Executors.newCachedThreadPool();
        Thread t = new Thread(() -> {
            while (running) {
                try {
                    Socket sock = server.accept();
                    pool.execute(() -> handle(sock));
                } catch (IOException e) { if (!running) break; }
            }
        }, "wifishare-accept");
        t.setDaemon(true);
        t.start();
    }

    public synchronized void stop() {
        running = false;
        try { if (server != null) server.close(); } catch (IOException ignored) {}
        if (pool != null) pool.shutdownNow();
    }

    // ---------------- request handling ----------------
    private void handle(Socket sock) {
        try {
            sock.setSoTimeout(60000);
            InputStream in = new BufferedInputStream(sock.getInputStream(), 65536);
            OutputStream out = new BufferedOutputStream(sock.getOutputStream(), 65536);
            Req req = parse(in);
            if (req == null) { sock.close(); return; }
            req.ip = sock.getInetAddress().getHostAddress();
            req.in = in;
            sock.setSoTimeout(0);
            try {
                route(req, out);
            } catch (HttpError e) {
                sendJson(out, e.status, err(e.getMessage()), null);
            } catch (IOException e) {
                // client went away
            } catch (Exception e) {
                try { sendJson(out, 500, err(String.valueOf(e.getMessage())), null); } catch (IOException ignored) {}
            }
            out.flush();
        } catch (Exception ignored) {
        } finally {
            try { sock.close(); } catch (IOException ignored) {}
        }
    }

    private Req parse(InputStream in) throws IOException {
        ByteArrayOutputStream buf = new ByteArrayOutputStream();
        int state = 0, c;
        while ((c = in.read()) != -1) {
            buf.write(c);
            if (buf.size() > 32768) return null;
            if (c == '\r' && (state == 0 || state == 2)) state++;
            else if (c == '\n' && (state == 1 || state == 3)) { state++; if (state == 4) break; }
            else state = 0;
        }
        if (state != 4) return null;
        String[] lines = buf.toString("ISO-8859-1").split("\r\n");
        String[] first = lines[0].split(" ");
        if (first.length < 2) return null;
        Req r = new Req();
        r.method = first[0].toUpperCase(Locale.ROOT);
        String target = first[1];
        int qi = target.indexOf('?');
        r.path = dec(qi >= 0 ? target.substring(0, qi) : target);
        r.rawQuery = qi >= 0 ? target.substring(qi + 1) : "";
        for (String part : r.rawQuery.split("&")) {
            if (part.isEmpty()) continue;
            int e = part.indexOf('=');
            String k = dec(e >= 0 ? part.substring(0, e) : part);
            String v = e >= 0 ? dec(part.substring(e + 1)) : "";
            r.query.computeIfAbsent(k, x -> new ArrayList<>()).add(v);
        }
        for (int i = 1; i < lines.length; i++) {
            int col = lines[i].indexOf(':');
            if (col > 0) r.headers.put(lines[i].substring(0, col).trim().toLowerCase(Locale.ROOT), lines[i].substring(col + 1).trim());
        }
        try { if (r.h("content-length") != null) r.contentLength = Long.parseLong(r.h("content-length")); } catch (NumberFormatException ignored) {}
        return r;
    }

    private static String dec(String s) {
        try { return URLDecoder.decode(s.replace("+", "%2B"), "UTF-8"); } catch (Exception e) { return s; }
    }

    private boolean isLocal(Req r) {
        return "127.0.0.1".equals(r.ip) || "::1".equals(r.ip) || "0:0:0:0:0:0:0:1".equals(r.ip) || "::ffff:127.0.0.1".equals(r.ip);
    }

    private boolean isHost(Req r) {
        String host = r.h("host") == null ? "" : r.h("host").replaceAll(":\\d+$", "").replaceAll("^\\[|\\]$", "");
        return isLocal(r) && (host.equals("localhost") || host.equals("127.0.0.1") || host.equals("::1"));
    }

    private String cookie(Req r, String name) {
        String c = r.h("cookie");
        if (c == null) return null;
        for (String p : c.split(";")) {
            int i = p.indexOf('=');
            if (i > 0 && p.substring(0, i).trim().equals(name)) return p.substring(i + 1).trim();
        }
        return null;
    }

    private boolean authed(Req r) {
        if (isHost(r) || !cfg.requirePin) return true;
        String t = cookie(r, "ws_session");
        return t != null && sessions.contains(t);
    }

    private void route(Req r, OutputStream out) throws Exception {
        String p = r.path;
        if (p.equals("/") || p.equals("/index.html")) {
            byte[] b = indexHtml.getBytes(StandardCharsets.UTF_8);
            Map<String, String> h = new LinkedHashMap<>();
            h.put("Content-Type", "text/html; charset=utf-8");
            h.put("Cache-Control", "no-store");
            h.put("X-Frame-Options", "DENY");
            head(out, 200, h, b.length);
            out.write(b);
            return;
        }
        if (p.equals("/favicon.ico")) { head(out, 204, new HashMap<>(), 0); return; }

        if (p.equals("/api/login") && r.method.equals("POST")) { login(r, out); return; }
        if (p.equals("/api/hello")) {
            JSONObject o = new JSONObject();
            o.put("app", "WiFi Share"); o.put("version", VERSION); o.put("computer", deviceName());
            o.put("host", isHost(r)); o.put("authed", authed(r)); o.put("allowUpload", cfg.allowUpload);
            o.put("platform", "android");
            sendJson(out, 200, o, null);
            return;
        }
        if (p.startsWith("/api/admin/")) { sendJson(out, 200, admin(r, p.substring(11)), null); return; }
        if (p.equals("/api/status") && isHost(r)) { sendJson(out, 200, status(), null); return; }
        if (p.equals("/api/qr")) {
            if (!isHost(r)) throw new HttpError(403, "Host only");
            String u = r.q("u");
            if (u == null) { List<Net.Addr> a = Net.addresses(port); u = a.isEmpty() ? "http://127.0.0.1:" + port : a.get(0).url; }
            byte[] b = qrSvg(u).getBytes(StandardCharsets.UTF_8);
            Map<String, String> h = new LinkedHashMap<>();
            h.put("Content-Type", "image/svg+xml"); h.put("Cache-Control", "no-store");
            head(out, 200, h, b.length); out.write(b);
            return;
        }

        if (!authed(r)) throw new HttpError(401, "PIN required");

        if (p.equals("/api/list")) { sendJson(out, 200, list(r.q("path") == null ? "/" : r.q("path")), null); return; }
        if (p.equals("/api/upload") && r.method.equals("POST")) { sendJson(out, 200, upload(r), null); return; }
        if (p.equals("/dl")) {
            Resolved res = resolve(r.q("path"));
            if (res.root) throw new HttpError(400, "Pick something to download");
            if (res.file.isDirectory()) {
                log(r.ip, "zip", res.name);
                List<Resolved> one = new ArrayList<>(); one.add(res);
                sendZip(out, res.name + ".zip", one, Collections.singletonList(res.name));
            } else {
                String range = r.h("range");
                if (range == null || range.startsWith("bytes=0-")) log(r.ip, "download", res.name);
                sendFile(r, out, res);
            }
            return;
        }
        if (p.equals("/zip")) {
            List<String> paths = r.qAll("p");
            if (paths.isEmpty()) throw new HttpError(400, "Nothing selected");
            List<Resolved> items = new ArrayList<>();
            List<String> names = new ArrayList<>();
            Set<String> used = new HashSet<>();
            for (String vp : paths) {
                Resolved res = resolve(vp);
                if (res.root) continue;
                String name = res.name; int n = 1;
                String ext = res.file.isDirectory() ? "" : extOf(res.name);
                String stem = res.name.substring(0, res.name.length() - ext.length());
                while (used.contains(name.toLowerCase(Locale.ROOT))) name = stem + " (" + (n++) + ")" + ext;
                used.add(name.toLowerCase(Locale.ROOT));
                items.add(res); names.add(name);
            }
            String zn = r.q("name") == null ? "WiFi Share" : r.q("name").replaceAll("[\\\\/:*?\"<>|]", "_");
            log(r.ip, "zip", items.size() + " item(s)");
            sendZip(out, zn + ".zip", items, names);
            return;
        }
        throw new HttpError(404, "Not found");
    }

    // ---------------- login ----------------
    private void login(Req r, OutputStream out) throws Exception {
        long now = System.currentTimeMillis();
        long[] f = failures.get(r.ip);
        if (f != null && f[1] > now) throw new HttpError(429, "Too many wrong PINs. Try again in " + ((f[1] - now) / 1000 + 1) + "s.");
        JSONObject body = readJson(r);
        String pin = body.optString("pin", "");
        boolean ok = MessageDigest.isEqual(pin.getBytes(StandardCharsets.UTF_8), cfg.pin.getBytes(StandardCharsets.UTF_8));
        if (!ok) {
            long count = (f == null || (f[1] != 0 && f[1] <= now)) ? 1 : f[0] + 1;
            failures.put(r.ip, new long[]{count, count >= 5 ? now + 60000 : 0});
            throw new HttpError(401, "Wrong PIN");
        }
        failures.remove(r.ip);
        byte[] tb = new byte[24]; rnd.nextBytes(tb);
        String token = hex(tb);
        sessions.add(token);
        log(r.ip, "joined", "");
        Map<String, String> h = new HashMap<>();
        h.put("Set-Cookie", "ws_session=" + token + "; Path=/; HttpOnly; SameSite=Strict; Max-Age=86400");
        JSONObject o = new JSONObject(); o.put("ok", true);
        sendJson(out, 200, o, h);
    }

    // ---------------- paths ----------------
    static class Resolved {
        boolean root; Config.Share share; File file; String name;
    }

    private Resolved resolve(String vpath) throws Exception {
        Resolved res = new Resolved();
        List<String> parts = new ArrayList<>();
        for (String s : (vpath == null ? "" : vpath).split("/")) if (!s.isEmpty()) parts.add(s);
        if (parts.isEmpty()) { res.root = true; return res; }
        for (String s : parts) if (s.equals("..") || s.equals(".") || s.contains("\\") || s.contains("\0")) throw new HttpError(400, "Bad path");
        Config.Share share = cfg.findShare(parts.get(0));
        if (share == null) throw new HttpError(404, "Not shared");
        File base = new File(share.path);
        if (!base.exists()) throw new HttpError(404, "Shared item is missing: " + share.path);
        res.share = share;
        if (!base.isDirectory()) {
            if (parts.size() > 1) throw new HttpError(404, "Not found");
            res.file = base; res.name = base.getName(); return res;
        }
        File target = base;
        for (int i = 1; i < parts.size(); i++) target = new File(target, parts.get(i));
        String baseC = base.getCanonicalPath(), tC = target.getCanonicalPath();
        if (!(tC.equals(baseC) || tC.startsWith(baseC.endsWith("/") ? baseC : baseC + "/"))) throw new HttpError(403, "Outside shared folder");
        if (!target.exists()) throw new HttpError(404, "Not found");
        res.file = target;
        res.name = parts.size() > 1 ? target.getName() : shareName(share);
        return res;
    }

    static String shareName(Config.Share s) {
        String n = new File(s.path).getName();
        return n.isEmpty() ? s.path : n;
    }

    private JSONObject list(String vpath) throws Exception {
        Resolved r = resolve(vpath);
        JSONObject o = new JSONObject();
        JSONArray items = new JSONArray();
        if (r.root) {
            for (Config.Share s : cfg.shares) {
                File f = new File(s.path);
                JSONObject it = new JSONObject();
                it.put("path", "/" + s.id);
                if (f.exists()) {
                    it.put("name", shareName(s)); it.put("dir", f.isDirectory());
                    it.put("size", f.isDirectory() ? JSONObject.NULL : f.length()); it.put("mtime", f.lastModified());
                } else { it.put("name", shareName(s) + " (missing)"); it.put("dir", false); it.put("missing", true); }
                items.put(it);
            }
            o.put("path", "/"); o.put("crumbs", new JSONArray()); o.put("items", items); o.put("canUpload", false);
            return o;
        }
        if (!r.file.isDirectory()) throw new HttpError(400, "Not a folder");
        List<String> parts = new ArrayList<>();
        for (String s : vpath.split("/")) if (!s.isEmpty()) parts.add(s);
        String prefix = "/" + String.join("/", parts);
        File[] kids = r.file.listFiles();
        List<File> list = kids == null ? new ArrayList<>() : new ArrayList<>(Arrays.asList(kids));
        list.sort((a, b) -> {
            if (a.isDirectory() != b.isDirectory()) return a.isDirectory() ? -1 : 1;
            return a.getName().compareToIgnoreCase(b.getName());
        });
        for (File k : list) {
            String n = k.getName();
            if (n.startsWith(".wifishare-") || n.equalsIgnoreCase(".nomedia") || n.equalsIgnoreCase(".thumbnails")) continue;
            JSONObject it = new JSONObject();
            it.put("name", n); it.put("path", prefix + "/" + n); it.put("dir", k.isDirectory());
            it.put("size", k.isDirectory() ? JSONObject.NULL : k.length()); it.put("mtime", k.lastModified());
            items.put(it);
        }
        JSONArray crumbs = new JSONArray();
        crumbs.put(new JSONObject().put("name", shareName(r.share)).put("path", "/" + parts.get(0)));
        for (int i = 1; i < parts.size(); i++)
            crumbs.put(new JSONObject().put("name", parts.get(i)).put("path", "/" + String.join("/", parts.subList(0, i + 1))));
        o.put("path", prefix); o.put("crumbs", crumbs); o.put("items", items); o.put("canUpload", cfg.allowUpload);
        return o;
    }

    // ---------------- downloads ----------------
    private void sendFile(Req r, OutputStream out, Resolved res) throws IOException {
        long size = res.file.length();
        Map<String, String> h = new LinkedHashMap<>();
        h.put("Content-Type", "application/octet-stream");
        h.put("Content-Disposition", dispo(res.name));
        h.put("Accept-Ranges", "bytes");
        h.put("Last-Modified", httpDate(res.file.lastModified()));
        h.put("Cache-Control", "no-store");
        long start = 0, end = size - 1;
        int code = 200;
        String range = r.h("range");
        Matcher m = range == null ? null : Pattern.compile("^bytes=(\\d*)-(\\d*)$").matcher(range.trim());
        if (m != null && m.matches() && size > 0) {
            try {
                if (m.group(1).isEmpty()) start = Math.max(0, size - Long.parseLong(m.group(2)));
                else { start = Long.parseLong(m.group(1)); if (!m.group(2).isEmpty()) end = Math.min(Long.parseLong(m.group(2)), size - 1); }
            } catch (NumberFormatException e) { start = 0; end = size - 1; }
            if (start > end || start >= size) {
                Map<String, String> h2 = new HashMap<>(); h2.put("Content-Range", "bytes */" + size);
                head(out, 416, h2, 0); return;
            }
            code = 206;
            h.put("Content-Range", "bytes " + start + "-" + end + "/" + size);
        }
        long len = size == 0 ? 0 : end - start + 1;
        head(out, code, h, len);
        if (r.method.equals("HEAD") || len == 0) return;
        try (RandomAccessFile raf = new RandomAccessFile(res.file, "r")) {
            raf.seek(start);
            byte[] b = new byte[131072];
            long left = len;
            while (left > 0) {
                int n = raf.read(b, 0, (int) Math.min(b.length, left));
                if (n < 0) break;
                out.write(b, 0, n);
                left -= n;
            }
        }
    }

    private void sendZip(OutputStream out, String zipName, List<Resolved> items, List<String> names) throws IOException {
        Map<String, String> h = new LinkedHashMap<>();
        h.put("Content-Type", "application/zip");
        h.put("Content-Disposition", dispo(zipName));
        h.put("Cache-Control", "no-store");
        head(out, 200, h, -1);
        ZipOutputStream zip = new ZipOutputStream(new NonClosing(out));
        zip.setLevel(Deflater.NO_COMPRESSION);
        byte[] buf = new byte[131072];
        for (int i = 0; i < items.size(); i++) addToZip(zip, items.get(i).file, names.get(i), buf);
        zip.finish();
        zip.flush();
    }

    private void addToZip(ZipOutputStream zip, File f, String name, byte[] buf) throws IOException {
        if (f.isDirectory()) {
            ZipEntry de = new ZipEntry(name + "/");
            de.setTime(f.lastModified());
            zip.putNextEntry(de); zip.closeEntry();
            File[] kids = f.listFiles();
            if (kids == null) return;
            for (File k : kids) {
                if (k.getName().startsWith(".wifishare-")) continue;
                addToZip(zip, k, name + "/" + k.getName(), buf);
            }
            return;
        }
        FileInputStream in;
        try { in = new FileInputStream(f); } catch (IOException e) { return; } // skip unreadable files
        try {
            ZipEntry e = new ZipEntry(name);
            e.setTime(f.lastModified());
            zip.putNextEntry(e);
            int n;
            while ((n = in.read(buf)) > 0) zip.write(buf, 0, n);
            zip.closeEntry();
        } finally { in.close(); }
    }

    static class NonClosing extends java.io.FilterOutputStream {
        NonClosing(OutputStream o) { super(o); }
        @Override public void write(byte[] b, int off, int len) throws IOException { out.write(b, off, len); }
        @Override public void close() throws IOException { flush(); }
    }

    // ---------------- upload ----------------
    private JSONObject upload(Req r) throws Exception {
        if (!cfg.allowUpload) throw new HttpError(403, "Uploads are turned off on the sharing phone.");
        Resolved res = resolve(r.q("path"));
        if (res.root || !res.file.isDirectory()) throw new HttpError(400, "Open a shared folder first, then upload.");
        if (r.contentLength < 0) throw new HttpError(411, "Missing file size");
        String name = r.h("x-filename") == null ? "" : dec(r.h("x-filename"));
        name = name.replace('\\', '/');
        name = name.substring(name.lastIndexOf('/') + 1).replaceAll("[<>:\"|?*\\x00-\\x1f]", "_").trim();
        if (name.isEmpty() || name.equals(".") || name.equals("..")) throw new HttpError(400, "Missing file name");
        byte[] rb = new byte[6]; rnd.nextBytes(rb);
        File tmp = new File(res.file, ".wifishare-" + hex(rb) + ".part");
        long left = r.contentLength;
        try (FileOutputStream fo = new FileOutputStream(tmp)) {
            byte[] b = new byte[131072];
            while (left > 0) {
                int n = r.in.read(b, 0, (int) Math.min(b.length, left));
                if (n < 0) throw new HttpError(400, "Upload cancelled");
                fo.write(b, 0, n);
                left -= n;
            }
        } catch (Exception e) {
            //noinspection ResultOfMethodCallIgnored
            tmp.delete();
            if (e instanceof HttpError) throw e;
            throw new HttpError(500, "Could not save: " + e.getMessage());
        }
        String ext = extOf(name), stem = name.substring(0, name.length() - ext.length());
        File fin = new File(res.file, name);
        int n = 1;
        while (fin.exists()) fin = new File(res.file, stem + " (" + (n++) + ")" + ext);
        if (!tmp.renameTo(fin)) { //noinspection ResultOfMethodCallIgnored
            tmp.delete(); throw new HttpError(500, "Could not save file"); }
        log(r.ip, "upload", fin.getName());
        return new JSONObject().put("ok", true).put("name", fin.getName());
    }

    // ---------------- host (phone owner) ----------------
    private JSONObject status() throws Exception {
        JSONObject o = new JSONObject();
        o.put("version", VERSION); o.put("port", port); o.put("pin", cfg.pin);
        o.put("requirePin", cfg.requirePin); o.put("allowUpload", cfg.allowUpload);
        o.put("autoFixFirewall", false); o.put("computer", deviceName()); o.put("platform", "android");
        o.put("storageOk", Perms.hasStorage(ctx));
        o.put("batteryOk", Perms.ignoringBattery(ctx));
        JSONArray addrs = new JSONArray();
        for (Net.Addr a : Net.addresses(port)) addrs.put(new JSONObject().put("name", a.label).put("ip", a.ip).put("url", a.url).put("wifi", a.wifi));
        o.put("addresses", addrs);
        o.put("firewall", Net.check(ctx, port));
        JSONArray shares = new JSONArray();
        for (Config.Share s : cfg.shares) {
            File f = new File(s.path);
            shares.put(new JSONObject().put("id", s.id).put("path", s.path).put("name", shareName(s)).put("exists", f.exists()).put("dir", f.isDirectory()));
        }
        o.put("shares", shares);
        JSONArray act = new JSONArray();
        synchronized (activity) { for (int i = 0; i < Math.min(40, activity.size()); i++) act.put(activity.get(i)); }
        o.put("activity", act);
        o.put("clients", sessions.size());
        return o;
    }

    private JSONObject admin(Req r, String route) throws Exception {
        if (!isHost(r)) throw new HttpError(403, "Only the sharing phone can change settings.");
        if (!r.method.equals("POST") || !"1".equals(r.h("x-wifishare"))) throw new HttpError(400, "Bad request");
        JSONObject body = readJson(r);
        switch (route) {
            case "settings": {
                if (body.has("requirePin")) { cfg.requirePin = body.getBoolean("requirePin"); if (cfg.requirePin) sessions.clear(); }
                if (body.has("allowUpload")) cfg.allowUpload = body.getBoolean("allowUpload");
                if (body.optBoolean("newPin")) { cfg.pin = Config.newPin(); sessions.clear(); }
                cfg.save();
                ShareService.refreshNotification(ctx);
                return status();
            }
            case "add-share": {
                JSONArray paths = body.optJSONArray("paths");
                JSONArray added = new JSONArray();
                if (paths != null) for (int i = 0; i < paths.length(); i++) {
                    File f = new File(paths.getString(i).trim());
                    if (!f.exists()) throw new HttpError(400, "Not found: " + f.getPath());
                    String cp = f.getCanonicalPath();
                    boolean dup = false;
                    for (Config.Share s : cfg.shares) if (new File(s.path).getCanonicalPath().equals(cp)) dup = true;
                    if (!dup) { cfg.shares.add(new Config.Share(Config.newId(), cp)); added.put(cp); }
                }
                cfg.save();
                return status().put("added", added);
            }
            case "remove-share": {
                String id = body.optString("id");
                for (int i = cfg.shares.size() - 1; i >= 0; i--) if (cfg.shares.get(i).id.equals(id)) cfg.shares.remove(i);
                cfg.save();
                return status();
            }
            case "fs-list": return fsList(body.optString("path", ""));
            case "firewall-check": return status();
            case "firewall-fix": return status().put("result", new JSONObject().put("ok", true).put("message", "Android has no firewall to fix. Make sure the other device is on the same Wi-Fi or hotspot."));
            case "open": return new JSONObject().put("ok", true);
            default: throw new HttpError(404, "Unknown");
        }
    }

    /** Lets the phone owner browse the phone's storage to pick what to share. */
    private JSONObject fsList(String path) throws Exception {
        JSONObject o = new JSONObject();
        JSONArray items = new JSONArray();
        if (path.isEmpty()) {
            File primary = Environment.getExternalStorageDirectory();
            items.put(new JSONObject().put("name", "Phone storage").put("path", primary.getAbsolutePath()).put("dir", true));
            File[] ext = ctx.getExternalFilesDirs(null);
            for (File e : ext) {
                if (e == null) continue;
                String ap = e.getAbsolutePath();
                int idx = ap.indexOf("/Android/data/");
                if (idx < 0) continue;
                String root = ap.substring(0, idx);
                if (root.equals(primary.getAbsolutePath())) continue;
                items.put(new JSONObject().put("name", "SD card (" + new File(root).getName() + ")").put("path", root).put("dir", true));
            }
            o.put("path", ""); o.put("parent", JSONObject.NULL); o.put("items", items);
            return o;
        }
        File dir = new File(path);
        if (!dir.isDirectory()) throw new HttpError(400, "Not a folder");
        File[] kids = dir.listFiles();
        if (kids == null && !Perms.hasStorage(ctx)) throw new HttpError(403, "Allow file access first (tap the yellow banner).");
        List<File> list = kids == null ? new ArrayList<>() : new ArrayList<>(Arrays.asList(kids));
        list.sort((a, b) -> {
            if (a.isDirectory() != b.isDirectory()) return a.isDirectory() ? -1 : 1;
            return a.getName().compareToIgnoreCase(b.getName());
        });
        for (File k : list) {
            if (k.getName().startsWith(".")) continue;
            items.put(new JSONObject().put("name", k.getName()).put("path", k.getAbsolutePath()).put("dir", k.isDirectory()).put("size", k.isDirectory() ? JSONObject.NULL : k.length()));
        }
        String primary = Environment.getExternalStorageDirectory().getAbsolutePath();
        File parent = dir.getParentFile();
        boolean atRoot = dir.getAbsolutePath().equals(primary) || parent == null || !parent.canRead();
        o.put("path", dir.getAbsolutePath());
        o.put("parent", atRoot ? "" : parent.getAbsolutePath());
        o.put("items", items);
        return o;
    }

    // ---------------- helpers ----------------
    private void log(String ip, String action, String what) {
        try {
            JSONObject o = new JSONObject().put("t", System.currentTimeMillis()).put("ip", ip.replace("::ffff:", "")).put("action", action).put("what", what);
            synchronized (activity) { activity.add(0, o); while (activity.size() > 100) activity.remove(activity.size() - 1); }
        } catch (Exception ignored) {}
    }

    private JSONObject readJson(Req r) throws Exception {
        if (r.contentLength <= 0) return new JSONObject();
        if (r.contentLength > 100000) throw new HttpError(413, "Too large");
        byte[] b = new byte[(int) r.contentLength];
        int off = 0;
        while (off < b.length) { int n = r.in.read(b, off, b.length - off); if (n < 0) break; off += n; }
        try { return new JSONObject(new String(b, 0, off, StandardCharsets.UTF_8)); }
        catch (Exception e) { throw new HttpError(400, "Bad JSON"); }
    }

    private static JSONObject err(String m) {
        try { return new JSONObject().put("error", m); } catch (Exception e) { return new JSONObject(); }
    }

    private void sendJson(OutputStream out, int code, JSONObject o, Map<String, String> extra) throws IOException {
        byte[] b = o.toString().getBytes(StandardCharsets.UTF_8);
        Map<String, String> h = new LinkedHashMap<>();
        h.put("Content-Type", "application/json; charset=utf-8");
        h.put("Cache-Control", "no-store");
        h.put("X-Content-Type-Options", "nosniff");
        if (extra != null) h.putAll(extra);
        head(out, code, h, b.length);
        out.write(b);
    }

    private static void head(OutputStream out, int code, Map<String, String> h, long len) throws IOException {
        StringBuilder sb = new StringBuilder("HTTP/1.1 ").append(code).append(' ').append(reason(code)).append("\r\n");
        for (Map.Entry<String, String> e : h.entrySet()) sb.append(e.getKey()).append(": ").append(e.getValue()).append("\r\n");
        if (len >= 0) sb.append("Content-Length: ").append(len).append("\r\n");
        sb.append("Connection: close\r\n\r\n");
        out.write(sb.toString().getBytes(StandardCharsets.UTF_8));
    }

    private static String reason(int c) {
        switch (c) {
            case 200: return "OK"; case 204: return "No Content"; case 206: return "Partial Content";
            case 400: return "Bad Request"; case 401: return "Unauthorized"; case 403: return "Forbidden";
            case 404: return "Not Found"; case 411: return "Length Required"; case 413: return "Payload Too Large";
            case 416: return "Range Not Satisfiable"; case 429: return "Too Many Requests"; default: return "Error";
        }
    }

    static String dispo(String name) {
        String ascii = name.replaceAll("[^\\x20-\\x7e]", "_").replaceAll("[\"\\\\]", "_");
        String enc;
        try { enc = URLEncoder.encode(name, "UTF-8").replace("+", "%20"); } catch (Exception e) { enc = ascii; }
        return "attachment; filename=\"" + ascii + "\"; filename*=UTF-8''" + enc;
    }

    private static String httpDate(long t) {
        SimpleDateFormat f = new SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss 'GMT'", Locale.US);
        f.setTimeZone(TimeZone.getTimeZone("GMT"));
        return f.format(new Date(t));
    }

    static String extOf(String name) {
        int i = name.lastIndexOf('.');
        return i > 0 ? name.substring(i) : "";
    }

    static String hex(byte[] b) {
        StringBuilder sb = new StringBuilder();
        for (byte x : b) sb.append(String.format(Locale.ROOT, "%02x", x));
        return sb.toString();
    }

    static String deviceName() {
        String m = Build.MANUFACTURER == null ? "" : Build.MANUFACTURER;
        String model = Build.MODEL == null ? "Android" : Build.MODEL;
        if (model.toLowerCase(Locale.ROOT).startsWith(m.toLowerCase(Locale.ROOT))) return model;
        return (m.isEmpty() ? "" : Character.toUpperCase(m.charAt(0)) + m.substring(1) + " ") + model;
    }

    static byte[] readAll(InputStream in, int limit) throws IOException {
        ByteArrayOutputStream bo = new ByteArrayOutputStream();
        byte[] b = new byte[16384]; int n;
        while ((n = in.read(b)) > 0) { bo.write(b, 0, n); if (bo.size() > limit) break; }
        return bo.toByteArray();
    }

    static String qrSvg(String text) throws Exception {
        Map<EncodeHintType, Object> hints = new EnumMap<>(EncodeHintType.class);
        hints.put(EncodeHintType.MARGIN, 1);
        hints.put(EncodeHintType.CHARACTER_SET, "UTF-8");
        BitMatrix m = new QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 0, 0, hints);
        int w = m.getWidth(), h = m.getHeight();
        StringBuilder p = new StringBuilder();
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (m.get(x, y)) p.append('M').append(x).append(' ').append(y).append("h1v1h-1z");
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 " + w + " " + h + "\" shape-rendering=\"crispEdges\">"
                + "<rect width=\"100%\" height=\"100%\" fill=\"#fff\"/><path fill=\"#0b1220\" d=\"" + p + "\"/></svg>";
    }

    @SuppressWarnings("unused")
    static boolean isLoopback(InetAddress a) { return a != null && a.isLoopbackAddress(); }
}
