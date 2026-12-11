package com.hotspotmanager.app;

import android.content.Context;

import org.json.JSONObject;

import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

/** Root only: per-device data counting and internet blocking with iptables. */
public final class Firewall {
    private Firewall() {}

    private static String lastRules;
    private static final Set<String> acctIps = new HashSet<>();

    /** Makes sure our two chains exist and are hooked into FORWARD. */
    public static synchronized boolean ensure(Context c) {
        Priv.Result r = Priv.rootSh(c,
                "iptables -w -N hsm_acct 2>/dev/null; iptables -w -N hsm_block 2>/dev/null; "
                        + "iptables -w -C FORWARD -j hsm_acct 2>/dev/null || iptables -w -I FORWARD 1 -j hsm_acct; "
                        + "iptables -w -C FORWARD -j hsm_block 2>/dev/null || { iptables -w -I FORWARD 1 -j hsm_block; echo NEWBLOCK; }; "
                        + "iptables -w -S hsm_acct");
        if (!r.ok()) return false;
        if (r.out.contains("NEWBLOCK")) lastRules = null;
        acctIps.clear();
        for (String line : r.out.split("\n")) {
            String[] t = line.trim().split("\\s+");
            for (int i = 0; i + 1 < t.length; i++)
                if (t[i].equals("-s")) acctIps.add(t[i + 1].replace("/32", ""));
        }
        return true;
    }

    public static synchronized void syncBlocks(Context c, Hotspot.Snapshot s, Set<String> blocked) {
        JSONObject ips = Store.obj(c, "lastIp");
        Map<String, String> now = new HashMap<>();
        if (s != null) for (Hotspot.Client cl : s.clients) if (!cl.ip.isEmpty()) now.put(cl.mac, cl.ip);
        StringBuilder sb = new StringBuilder();
        for (String mac : blocked) {
            sb.append("iptables -w -A hsm_block -m mac --mac-source ").append(mac).append(" -j DROP 2>/dev/null; ");
            String ip = now.containsKey(mac) ? now.get(mac) : ips.optString(mac, "");
            if (ip.matches("[\\d.]+"))
                sb.append("iptables -w -A hsm_block -s ").append(ip).append(" -j DROP; iptables -w -A hsm_block -d ")
                        .append(ip).append(" -j DROP; ");
        }
        String rules = sb.toString();
        if (rules.equals(lastRules)) return;
        Priv.Result r = Priv.rootSh(c, "iptables -w -F hsm_block; " + rules + "true");
        if (r.ok()) lastRules = rules;
    }

    /** Bytes per device IP since the last call: ip -> {sentByDevice, receivedByDevice}. */
    public static synchronized Map<String, long[]> readAcct(Context c, Hotspot.Snapshot s) {
        StringBuilder add = new StringBuilder();
        for (Hotspot.Client cl : s.clients) {
            if (cl.ip.isEmpty() || acctIps.contains(cl.ip)) continue;
            add.append("iptables -w -A hsm_acct -s ").append(cl.ip).append("; iptables -w -A hsm_acct -d ").append(cl.ip).append("; ");
            acctIps.add(cl.ip);
        }
        boolean reset = acctIps.size() > 200;
        Priv.Result r = Priv.rootSh(c, add + "iptables -w -nvx -L hsm_acct; iptables -w -Z hsm_acct"
                + (reset ? "; iptables -w -F hsm_acct" : ""));
        if (reset) acctIps.clear();
        Map<String, long[]> map = new HashMap<>();
        if (!r.ok()) return map;
        for (String line : r.out.split("\n")) {
            String[] t = line.trim().split("\\s+");
            if (t.length < 8 || !t[0].matches("\\d+") || !t[1].matches("\\d+")) continue;
            long bytes = Long.parseLong(t[1]);
            String src = t[t.length - 2], dst = t[t.length - 1];
            if (!src.startsWith("0.0.0.0")) get(map, src)[0] += bytes;
            else if (!dst.startsWith("0.0.0.0")) get(map, dst)[1] += bytes;
        }
        return map;
    }

    private static long[] get(Map<String, long[]> m, String k) {
        long[] v = m.get(k);
        if (v == null) { v = new long[2]; m.put(k, v); }
        return v;
    }
}
