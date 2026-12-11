package com.hotspotmanager.app;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.wifi.SoftApConfiguration;
import android.net.wifi.WifiManager;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.lang.reflect.Method;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Reads the hotspot's state and connected devices, and turns it on/off. */
public final class Hotspot {
    private Hotspot() {}

    public static final int AP_DISABLING = 10, AP_DISABLED = 11, AP_ENABLING = 12, AP_ENABLED = 13;

    public static final class Client {
        public String mac = "", ip = "", iface = "", state = "";
        public boolean usb;
    }

    public static final class Snapshot {
        public long time;
        public int apState = -1;
        public boolean on;
        public final List<String> ifaces = new ArrayList<>();
        public final List<Client> clients = new ArrayList<>();
        public long rx = -1, tx = -1;   // bytes on hotspot interfaces: rx = sent by devices, tx = received by devices
        public boolean privileged;      // could read the real device list
        public boolean exact;           // device list came from Android's Wi-Fi service
    }

    private static Snapshot cache;

    public static Snapshot snapshot(Context c) { return snapshot(c, 2000); }

    public static synchronized Snapshot snapshot(Context c, long maxAgeMs) {
        long now = System.currentTimeMillis();
        if (cache != null && now - cache.time < maxAgeMs) return cache;
        Snapshot s = take(c.getApplicationContext());
        s.time = System.currentTimeMillis();
        cache = s;
        return s;
    }

    public static synchronized void invalidate() { cache = null; }

    private static final Pattern ADDR = Pattern.compile("^\\d+:\\s+([^\\s@:]+)\\S*\\s+inet\\s+([\\d.]+)/\\d+", Pattern.MULTILINE);
    private static final Pattern NEIGH = Pattern.compile("^([\\d.]+) dev (\\S+)(?: lladdr ([0-9a-fA-F:]{17}))?.*?(\\w+)\\s*$", Pattern.MULTILINE);
    private static final Pattern MAC = Pattern.compile("[0-9a-fA-F]{2}(?::[0-9a-fA-F]{2}){5}");

    static boolean tetherName(String n) { return n.matches("(swlan|softap|ap|wlan|wigig|rndis|ncm|usb|bt-pan).*"); }

    static boolean usbName(String n) { return n.matches("(rndis|ncm|usb|bt-pan).*"); }

    private static Snapshot take(Context c) {
        Snapshot s = new Snapshot();
        s.apState = apState(c);
        Set<String> sta = stationIfaces(c);
        s.privileged = Priv.canShell(c);
        String addrs, neigh, clients = "", stats;
        if (s.privileged) {
            boolean dump = s.apState == AP_ENABLED || s.apState == AP_ENABLING || s.apState < 0;
            String cmd = "ip -o -4 addr show 2>/dev/null; echo '@@'; ip neigh show 2>/dev/null; echo '@@'; "
                    + (dump ? "dumpsys wifi 2>/dev/null | grep -oE 'WifiClient\\{[^}]*|mConnectedClient[A-Za-z]*'; " : "")
                    + "echo '@@'; for i in /sys/class/net/*; do echo \"${i##*/} $(cat $i/statistics/rx_bytes 2>/dev/null) $(cat $i/statistics/tx_bytes 2>/dev/null)\"; done";
            Priv.Result r = Priv.sh(c, cmd);
            String[] p = (r.out + "\n@@\n@@\n@@\n").split("@@", -1);
            addrs = p[0];
            neigh = p[1];
            clients = p[2];
            stats = p[3];
        } else {
            addrs = addrsFromJava();
            neigh = readArp();
            stats = null;
        }

        // Hotspot interfaces
        Matcher m = ADDR.matcher(addrs);
        while (m.find()) {
            String n = m.group(1);
            if (!tetherName(n) || sta.contains(n) || s.ifaces.contains(n)) continue;
            if (!usbName(n) && s.apState >= 0 && s.apState != AP_ENABLED) continue; // Wi-Fi AP is off
            s.ifaces.add(n);
        }
        boolean wifiIface = false;
        for (String n : s.ifaces) if (!usbName(n)) wifiIface = true;
        s.on = s.apState == AP_ENABLED || (s.apState < 0 && wifiIface);

        // Devices
        boolean haveList = clients.contains("mConnectedClient");
        Set<String> wifiMacs = new HashSet<>();
        Matcher wc = Pattern.compile("WifiClient\\{[^\\n]*").matcher(clients);
        while (wc.find()) {
            Matcher mm = MAC.matcher(wc.group());
            if (mm.find()) wifiMacs.add(mm.group().toLowerCase(Locale.US));
        }
        Map<String, Client> by = new LinkedHashMap<>();
        Matcher n = NEIGH.matcher(neigh);
        while (n.find()) {
            String ip = n.group(1), dev = n.group(2), mac = n.group(3), st = n.group(4).toUpperCase(Locale.US);
            if (mac == null || !s.ifaces.contains(dev)) continue;
            if (st.equals("FAILED") || st.equals("INCOMPLETE") || st.equals("NOARP") || st.equals("PERMANENT")) continue;
            mac = mac.toLowerCase(Locale.US);
            boolean usb = usbName(dev);
            if (!usb && haveList && !wifiMacs.contains(mac)) continue; // left the hotspot
            Client cl = by.get(mac);
            if (cl == null) { cl = new Client(); cl.mac = mac; by.put(mac, cl); }
            cl.ip = ip;
            cl.iface = dev;
            cl.state = st;
            cl.usb = usb;
        }
        if (haveList) {
            String wifiDev = "";
            for (String i : s.ifaces) if (!usbName(i)) { wifiDev = i; break; }
            for (String mac : wifiMacs) if (!by.containsKey(mac)) {
                Client cl = new Client();
                cl.mac = mac;
                cl.iface = wifiDev;
                cl.state = "CONNECTED";
                by.put(mac, cl);
            }
        }
        s.exact = haveList;
        s.clients.addAll(by.values());

        // Traffic counters
        if (stats == null) {
            StringBuilder sb = new StringBuilder();
            for (String i : s.ifaces) {
                String rx = readLine("/sys/class/net/" + i + "/statistics/rx_bytes");
                String tx = readLine("/sys/class/net/" + i + "/statistics/tx_bytes");
                if (rx != null && tx != null) sb.append(i).append(' ').append(rx).append(' ').append(tx).append('\n');
            }
            stats = sb.toString();
        }
        long rx = 0, tx = 0;
        boolean any = false;
        for (String line : stats.split("\n")) {
            String[] t = line.trim().split("\\s+");
            if (t.length != 3 || !s.ifaces.contains(t[0])) continue;
            try { rx += Long.parseLong(t[1]); tx += Long.parseLong(t[2]); any = true; } catch (Exception ignored) {}
        }
        if (any) { s.rx = rx; s.tx = tx; }
        return s;
    }

    public static int apState(Context c) {
        try {
            SysApi.bypass();
            WifiManager wm = (WifiManager) c.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
            Method m = WifiManager.class.getDeclaredMethod("getWifiApState");
            m.setAccessible(true);
            return (Integer) m.invoke(wm);
        } catch (Throwable t) {
            return -1;
        }
    }

    @SuppressWarnings("deprecation")
    static Set<String> stationIfaces(Context c) {
        Set<String> s = new HashSet<>();
        try {
            ConnectivityManager cm = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
            for (Network nw : cm.getAllNetworks()) {
                NetworkCapabilities nc = cm.getNetworkCapabilities(nw);
                if (nc == null || !nc.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue;
                LinkProperties lp = cm.getLinkProperties(nw);
                if (lp != null && lp.getInterfaceName() != null) s.add(lp.getInterfaceName());
            }
        } catch (Throwable ignored) {}
        return s;
    }

    private static String addrsFromJava() {
        StringBuilder sb = new StringBuilder();
        try {
            for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!ni.isUp()) continue;
                for (InetAddress a : Collections.list(ni.getInetAddresses()))
                    if (a instanceof Inet4Address && !a.isLoopbackAddress())
                        sb.append("0: ").append(ni.getName()).append(" inet ").append(a.getHostAddress()).append("/24\n");
            }
        } catch (Throwable ignored) {}
        return sb.toString();
    }

    /** /proc/net/arp works without special access only up to Android 9. */
    private static String readArp() {
        StringBuilder sb = new StringBuilder();
        try (BufferedReader r = new BufferedReader(new FileReader("/proc/net/arp"))) {
            String line;
            r.readLine();
            while ((line = r.readLine()) != null) {
                String[] t = line.trim().split("\\s+");
                if (t.length < 6 || !"0x2".equals(t[2])) continue;
                sb.append(t[0]).append(" dev ").append(t[5]).append(" lladdr ").append(t[3]).append(" REACHABLE\n");
            }
        } catch (Throwable ignored) {}
        return sb.toString();
    }

    private static String readLine(String path) {
        File f = new File(path);
        try (BufferedReader r = new BufferedReader(new FileReader(f))) { return r.readLine().trim(); }
        catch (Throwable t) { return null; }
    }

    /** Returns null on success, or a message. */
    public static String setOn(Context c, boolean on) {
        String err = null;
        try {
            if (SysApi.available()) {
                try {
                    SysApi.setTethering(c, on);
                    invalidate();
                    return null;
                } catch (Throwable t) {
                    err = SysApi.msg(t);
                }
            }
            if (Priv.canShell(c)) {
                Priv.Result r;
                if (!on) {
                    r = Priv.sh(c, "cmd wifi stop-softap");
                } else {
                    String ssid = null, pass = null;
                    int sec = SysApi.SEC_WPA2;
                    if (SysApi.available()) {
                        try {
                            SoftApConfiguration cfg = SysApi.getConfig();
                            ssid = SysApi.ssid(cfg);
                            pass = cfg.getPassphrase();
                            sec = cfg.getSecurityType();
                        } catch (Throwable ignored) {}
                    }
                    if (ssid == null || ssid.isEmpty()) {
                        ssid = Store.prefs(c).getString("ssid", "");
                        pass = Store.prefs(c).getString("pass", "");
                        sec = Store.prefs(c).getInt("security", SysApi.SEC_WPA2);
                    }
                    if (ssid.isEmpty()) return "Save the hotspot name and password in Setup first.";
                    String secName = sec == SysApi.SEC_OPEN ? "open" : sec == SysApi.SEC_WPA3_TRANSITION ? "wpa3_transition"
                            : sec == SysApi.SEC_WPA3 ? "wpa3" : "wpa2";
                    r = Priv.sh(c, "cmd wifi start-softap " + Priv.q(ssid) + " " + secName
                            + (sec == SysApi.SEC_OPEN ? "" : " " + Priv.q(pass)));
                    if (r.ok() && SysApi.available()) {
                        // the shell command starts with a plain config; put the saved one (blocked list etc.) back
                        new Thread(() -> {
                            try { Thread.sleep(4000); SysApi.setConfig(new java.util.HashMap<>()); } catch (Throwable ignored) {}
                        }).start();
                    }
                }
                invalidate();
                String out = r.out.toLowerCase(Locale.US);
                if (r.ok() && !out.contains("error") && !out.contains("unknown") && !out.contains("fail")) return null;
                String m = r.out.trim();
                if (m.isEmpty()) m = "Command failed (" + r.code + ")";
                err = err != null ? err + " / " + m : m;
            }
        } catch (Throwable t) {
            err = SysApi.msg(t);
        }
        return err != null ? err : "NO_ACCESS";
    }

    public static boolean isPrivateMac(String mac) {
        try {
            int b = Integer.parseInt(mac.substring(0, 2), 16);
            return (b & 0x02) != 0;
        } catch (Exception e) { return false; }
    }
}
