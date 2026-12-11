package com.hotspotmanager.app;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public class BootReceiver extends BroadcastReceiver {
    @Override public void onReceive(Context c, Intent i) {
        if (Intent.ACTION_BOOT_COMPLETED.equals(i.getAction()) && Store.settings(c).optBoolean("bootOn"))
            Store.prefs(c).edit().putBoolean("bootPending", true).apply();
        WatchService.sync(c);
    }
}
