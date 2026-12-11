# Hotspot Manager (Android)

Manage your phone's Wi-Fi hotspot: turn it on/off, see and block connected devices,
track data, set daily/monthly limits, schedules and auto-off rules.

APK: `dist/HotspotManager.apk` (built by GitHub Actions on every push to this branch).

Access levels:
- **No setup**: hotspot state, data usage, limits & alerts, QR code, Quick Settings tile (opens settings).
- **Shizuku** (no root, Android 11+): on/off, device list, block/kick, name/password/band/max devices.
- **Root**: everything above + per-device data counting and per-device daily limits (iptables).
