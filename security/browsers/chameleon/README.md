# Chameleon

[Chameleon](https://addons.mozilla.org/firefox/addon/chameleon-ext/) spoofs the browser
fingerprint (user agent, screen, time zone, fonts, audio, client rects) and filters headers.

## Install (automatic)

| Browser   | How                                                                                  |
|-----------|--------------------------------------------------------------------------------------|
| Zen       | `force_installed` (private windows too) via `ExtensionSettings` in `security/browsers/policies/zen-policies.json` |
| LibreWolf | `browser-hardening.sh` sideloads the pinned XPI into each profile's `extensions/` and adds a tagged `extensions.autoDisableScopes` = `14` line to its `user.js` so it starts enabled (verified in a throwaway profile) |
| foxcage   | `extensions = ["chameleon-ext"]` in `stow/foxcage/.config/foxcage/config.toml` (baked into the image on next launch) |

LibreWolf only: Chameleon does not run in private windows until you allow it once:
Add-ons → Chameleon → **Run in Private Windows** → Allow. No pref or policy reaches the
LibreWolf Flatpak for this.

## Settings (manual, once per browser profile)

Chameleon has no managed-storage schema, so no policy can set its options.

1. Options → Settings → **Request privacy permissions**. Without this optional `privacy`
   permission, `disableWebRTC`, `webRTCPolicy`, `cookiePolicy`, `cookieNotPersistent`,
   `firstPartyIsolate`, `resistFingerprinting` and `trackingProtectionMode` do nothing.
2. Chameleon icon → Options (gear) → **Import** → pick the file below. With the permission
   granted, the import writes those options into the browser. Zen and LibreWolf open the repo
   file through the file-chooser portal. foxcage mounts only `~/Downloads` (`downloads_dir`):
   `cp security/browsers/chameleon/chameleon-settings.json ~/Downloads/` first.

| Browser        | File                                  | Why                                              |
|----------------|---------------------------------------|--------------------------------------------------|
| Zen, foxcage   | `chameleon-settings.json`             | Random desktop profile every 10 min, spoofed screen/fonts/audio/rects/media devices, `Etc/UTC`, `en-US` |
| LibreWolf      | `chameleon-settings-librewolf.json`   | LibreWolf's `privacy.resistFingerprinting` already makes every user look alike; Chameleon spoofing on top would make the fingerprint unique. Headers/WebRTC/WebSocket filters only |

Both files block ETags, send cross-origin referers only to the same base domain trimmed to
scheme+host, send no DNT header (one more fingerprint bit), block third-party WebSockets and
CSS exfil, and protect keyboard timing and `window.name`. With the privacy permission they also
turn WebRTC off, set Enhanced Tracking Protection to always, and use Total Cookie Protection
(`reject_trackers_and_partition_foreign`).

How the privacy-permission options sync:

* Import and changes in Chameleon's UI write them to the browser. The Zen/foxcage file turns
  `resistFingerprinting` **off** (RFP would override Chameleon's spoofing); the LibreWolf file
  keeps it **on**.
* On startup Chameleon reads them back from the browser, so a later `about:config` change
  wins and shows up in Chameleon.
* Removing the permission resets these prefs to browser defaults.

Expect breakage: rotating profiles log some sites out, and WebRTC off breaks browser calls.
Use Chameleon's whitelist for sites that need the real profile. Both files ship one
rule: `proton.me` (and its subdomains) gets the real Firefox UA. Proton's sign-in page picks its
extension handshake from the UA, so a spoofed Chrome/Safari UA makes Proton Pass fail with
"Extension timed out".

foxcage `@tmp` cages start from a fresh profile, so imported settings do not survive there.

## Validate / bump

`make chameleon-validate` checks both files offline against `validator-rules.json`: the keys,
types and allowed values of the pinned XPI's import validator. `make test` runs it too
(`tests/chameleon.bats`).

Bump: follow the pin comment above `CHAMELEON_XPI_URL` in `security/lib/browsers.sh`, then
`make chameleon-refresh` (downloads the XPI, checks its SHA-256, re-extracts the rules,
validates). A pin without fresh rules fails `make chameleon-validate`.
