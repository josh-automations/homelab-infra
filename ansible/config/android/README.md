# Android (redroid + ws-scrcpy)

`install_android.yaml` deploys this folder to `/opt/android/` on `android_prod`, opens the firewall and starts both containers. Run `install_binder.yaml` and `install_docker.yaml` before it.

The steps below are manual. Do them in order, and don't sign in with a real game account until step 4 passes.

## 1. Check the containers

Run these on the Android VM:

```bash
cd /opt/android
docker compose ps
docker compose logs --tail 20
docker exec ws-scrcpy adb devices    # expect 127.0.0.1:15555  device
```

## 2. Open it from a PC

```bash
ssh -L 8000:127.0.0.1:8000 -L 5555:127.0.0.1:15555 ansible@android.internal.joshquinto.com
```

Open `http://localhost:8000`, choose the device and pick a player.

## 3. Install the game

Connect the phone by USB and copy the APKs from it:

```bash
adb -d shell pm path com.superplanet.evilhunter    # -d means the USB device; adb -d pull each path it lists
```

Disconnect the phone, keep the SSH tunnel open, and run this in the folder with the APKs:

```bash
adb connect localhost:5555
adb -s localhost:5555 install-multiple *.apk
```

## 4. Test with a guest account

Play on a new guest account for at least 30 minutes.

- **Won't install or crashes on launch:** probably an ARM translation problem. Save `adb -s localhost:5555 logcat -d` and investigate before going further.
- **Kicked with an NHN or AppGuard message:** the anti-cheat is blocking it. Stop here, and don't try to hide root.
- **Stays logged in and plays smoothly:** continue to step 5.

If it runs slowly, check `docker stats`.

## 5. Add phone access

1. **DNS:** in `opentofu/catalog/services.yaml`, the page is `eht: docker` under `services` (NPM serves it); apply `opentofu/opnsense`.
2. **DHCP reservation:** in OPNsense, reserve the Android VM's prod VLAN address, and set it as `android` under `hosts` in the catalog.
3. **Firewall:** nothing in OPNsense, since the Docker VM is on the same VLAN. The Proxmox prod firewall (`opentofu/proxmox/firewall.tofu`) and ufw on the Android VM both allow only the Docker VM on TCP 8000.
4. **Proxy host:** in Nginx Proxy Manager, point `eht.internal.joshquinto.com` to `http://android.internal.joshquinto.com:8000`. Turn on Websockets Support and the internal certificate.
5. **Access List:** add one with a password to that proxy host. ws-scrcpy has no login of its own.
6. **Connect:** turn on WARP on the phone and open `https://eht.internal.joshquinto.com`. Use WebCodecs on Android Chrome, or Broadway or TinyH264 on iPhone.

Never publish this through the Cloudflare Tunnel. Anyone who reaches it controls the device and the game account on it.

## 6. Move your real account

Check whether the game allows the same account on the phone app and this server at once. Avoid macros and auto-clickers, because Super Planet's terms ban automation.

## Maintenance

- **Update an image:** publish a new release in `josh/redroid` or `josh/ws-scrcpy`, change the tag in `ansible/config/android/compose.yaml`, then rerun `install_android.yaml`.
- **Restart Android:** `docker compose restart android ws-scrcpy`. Always include `ws-scrcpy`, because it only connects to adb when it starts.
- **Game data:** it lives in `/opt/android/data` and is not backed up.
