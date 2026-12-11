package com.hotspotmanager.app;

import android.app.PendingIntent;
import android.content.Intent;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;
import android.widget.Toast;

/** Quick Settings tile that turns the hotspot on/off (opens the app if it has no access). */
public class HotspotTile extends TileService {
    private final Handler ui = new Handler(Looper.getMainLooper());

    @Override public void onStartListening() { refresh(0); }

    private void refresh(long delay) {
        ui.postDelayed(() -> new Thread(() -> {
            Hotspot.invalidate();
            boolean on = Hotspot.apState(this) == Hotspot.AP_ENABLED;
            ui.post(() -> {
                Tile t = getQsTile();
                if (t == null) return;
                t.setState(on ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
                t.setLabel("Hotspot");
                t.updateTile();
            });
        }).start(), delay);
    }

    @Override public void onClick() {
        Tile t = getQsTile();
        boolean wantOn = t == null || t.getState() != Tile.STATE_ACTIVE;
        if (t != null) { t.setState(Tile.STATE_UNAVAILABLE); t.updateTile(); }
        new Thread(() -> {
            String e = Hotspot.setOn(this, wantOn);
            ui.post(() -> {
                if (e != null) {
                    if (!"NO_ACCESS".equals(e)) Toast.makeText(this, e, Toast.LENGTH_LONG).show();
                    openApp();
                }
                refresh(1500);
                refresh(5000);
            });
        }).start();
    }

    @SuppressWarnings("deprecation")
    private void openApp() {
        Intent i = new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            if (Build.VERSION.SDK_INT >= 34)
                startActivityAndCollapse(PendingIntent.getActivity(this, 1, i, PendingIntent.FLAG_IMMUTABLE));
            else startActivityAndCollapse(i);
        } catch (Throwable ignored) {}
    }
}
