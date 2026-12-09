package com.wifishare.app;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;

import org.json.JSONArray;
import org.json.JSONObject;

import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/** Finds the phone's Wi-Fi / hotspot address and checks whether other devices can reach it. */
public class Net {
    static class Addr {
        String name, label, ip, url; boolean wifi, hotspot; int score;
    }

    static List<Addr> addresses(int port) {
        List<Addr> out = new ArrayList<>();
        try {
            for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!ni.isUp() || ni.isLoopback()) continue;
                String n = ni.getName().toLowerCase(Locale.ROOT);
                for (InetAddress a : Collections.list(ni.getInetAddresses())) {
                    if (!(a instanceof Inet4Address) || a.isLoopbackAddress() || a.isLinkLocalAddress()) continue;
                    Addr x = new Addr();
                    x.name = ni.getName();
                    x.ip = a.getHostAddress();
                    x.url = "http://" + x.ip + ":" + port;
                    x.hotspot = n.startsWith("ap") || n.startsWith("swlan") || n.contains("softap") || (n.startsWith("wlan") && !n.equals("wlan0"));
                    x.wifi = n.equals("wlan0");
                    boolean usb = n.startsWith("rndis") || n.startsWith("usb") || n.startsWith("ncm");
                    boolean mobile = n.startsWith("rmnet") || n.startsWith("ccmni") || n.startsWith("pdp") || n.startsWith("v4-") || n.startsWith("clat") || n.startsWith("seth") || n.startsWith("tun");
                    if (mobile) continue; // mobile data addresses can't be reached from the Wi-Fi
                    x.score = x.wifi ? 10 : x.hotspot ? 9 : usb ? 5 : n.startsWith("eth") ? 6 : 1;
                    x.label = x.wifi ? "Wi-Fi" : x.hotspot ? "Hotspot" : usb ? "USB tethering" : ni.getName();
                    out.add(x);
                }
            }
        } catch (Exception ignored) {}
        out.sort((a, b) -> b.score - a.score);
        return out;
    }

    /** Same shape as the PC "firewall" object so the web page can show it. */
    static JSONObject check(Context ctx, int port) {
        JSONObject o = new JSONObject();
        try {
            List<Addr> list = addresses(port);
            boolean wifi = false, hotspot = false;
            for (Addr a : list) { wifi |= a.wifi; hotspot |= a.hotspot; }
            JSONArray nets = new JSONArray();
            for (Addr a : list) nets.put(new JSONObject().put("alias", a.label).put("category", a.ip));
            o.put("networks", nets);
            if (list.isEmpty()) {
                o.put("state", "needs-fix");
                o.put("detail", "Not on Wi-Fi. Connect this phone to Wi-Fi, or turn on its Hotspot and connect the other device to it.");
            } else if (wifi || hotspot) {
                o.put("state", "ok");
                o.put("detail", (wifi && hotspot ? "Wi-Fi and Hotspot are on." : wifi ? "Connected to Wi-Fi." : "Hotspot is on.")
                        + " Devices on the same network can open the address above. If they can't, the router may block devices from seeing each other; use Hotspot instead.");
            } else {
                o.put("state", "ok");
                o.put("detail", "Connected through " + list.get(0).label + ".");
            }
            if (!wifi && !hotspot && isOnMobileDataOnly(ctx)) {
                o.put("state", "needs-fix");
                o.put("detail", "Only mobile data is on. Turn on Wi-Fi or Hotspot so other devices can connect.");
            }
            o.put("checkedAt", System.currentTimeMillis());
        } catch (Exception ignored) {}
        return o;
    }

    private static boolean isOnMobileDataOnly(Context ctx) {
        try {
            ConnectivityManager cm = (ConnectivityManager) ctx.getSystemService(Context.CONNECTIVITY_SERVICE);
            Network n = cm.getActiveNetwork();
            NetworkCapabilities c = n == null ? null : cm.getNetworkCapabilities(n);
            return c != null && c.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) && !c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI);
        } catch (Exception e) { return false; }
    }
}
