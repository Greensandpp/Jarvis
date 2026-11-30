# GreenSoil ONE / JARVIS: QA release, 30 Nov 2026

Status legend: **PASS** = verified here with the evidence named · **FAIL** = verified not to meet the gate ·
**NOT TESTED** = needs the owner's iQOO 13, a live account or a network this container does not have.
No emulator or browser check is reported as physical acceptance.

## 1. Source and checkpoints

| Item | Value |
|---|---|
| Target repo / branch | `Greensandpp/Jarvis` · `claude/greensoil-jarvis-android-qa-0prbo2` |
| Starting checkpoint | `c54d620` (`qa/one-command-dashboard-20261129`) + merged `qa/one-native-renderer-20261129` |
| Rollback point | `c54d620` (still on origin as `qa/one-command-dashboard-20261129`) |
| Donor repo / branch | `Greensandpp/GreenSoil-Command-Center` · `claude/greensoil-jarvis-android-qa-0prbo2` (from `3fe8e5b`) |
| Renderer staged into APK | donor `6d44151` (hash of every file in `assets/one_web/build-manifest.json`) |
| Owner-supplied APK | GreenSoil Command Center 1.0.41, versionCode 141, SHA-256 `072d5e08...3fe33fe` (source of the intro script) |
| Historical labels 0a73bcd, e1dc65b, d2c006b, 7124756, de31761, e77b817 | **Not found** on any branch of either repo or by GitHub commit search; never pushed |
| Master Work Mode ZIP, iQOO13 QA APK | **Not received** (only the 1.0.41 APK arrived) |

## 2. Release gates (ACCEPTANCE.md)

| Gate | Result | Evidence |
|---|---|---|
| 1 Source identified, checkpoint kept, parity matrix | PASS | Section 1, section 4 |
| 2 Gradle/plugin failures fixed properly | PASS | InAppWebView: AGP 9 refused `proguard-android.txt` in 6.1.5; pinned 6.2.0-beta.3 (uses optimize file). Renderer used a non-existent WebView feature constant; removed (asset loader is a request interceptor). Notifications receiver was missing from the manifest; added (not exported). Location bridge: none existed; written natively (no plugin). |
| 2 Signed ARM64 Standard QA APK | PASS | v2 signature verified, arm64-v8a only, `extractNativeLibs=false`, not debuggable, `allowBackup=false` |
| 2 16 KB alignment | PASS | `zipalign -c -P 16` OK; every arm64 `.so` LOAD segment p_align >= 16384 (18/18) |
| 2 Merged manifest, permissions, exported components | PASS | 12 permissions (below); exported: launcher activity and androidx ProfileInstallReceiver (guarded by system DUMP) only |
| 3 Play Protect on iQOO 13 | NOT TESTED | Least-privilege Standard build; must be installed by the owner. No bypass used. |
| 4 Model fidelity, exclusions, factory Reactor, studios, persistence, intro, demo, menu, insets | PASS (browser + unit) / NOT TESTED (device) | 42 models; Serpent, AIRA, armoured robot absent; Reactor factory; last-used > saved default > factory; studios render, no overlap (Chromium 412x915); intro 12-13 s; 330 Flutter + 295 donor tests |
| 5 On-device brain without PC, Tamil/English voice, no overlap, battery/background | NOT TESTED | Code retained (phone-local GGUF via llama libs, heat checks); needs device |
| 6 Sessions, backup/restore, Bug Hunter, location, gold/silver, news, notifications | PASS (unit) / NOT TESTED (device, live weather) | Parsers tested on live responses recorded 30 Nov 2026; weather endpoint rate-limited from this container's shared IP |
| 7 No production trading edits, orders, payments, secrets | PASS | No trading repo touched; council source-scanned for network/order paths; QA key outside repo; credential scan test passes |
| 8 Deliverables | PASS | APK, SHA-256, source ZIP, this report |

### APK permissions (Standard)
INTERNET, ACCESS_NETWORK_STATE, WAKE_LOCK, FOREGROUND_SERVICE, ACCESS_COARSE_LOCATION (new; asked only on "Detect my location"),
RECORD_AUDIO, FOREGROUND_SERVICE_MICROPHONE, POST_NOTIFICATIONS, VIBRATE, MODIFY_AUDIO_SETTINGS, SET_ALARM, CAMERA.
Removed in Standard: accessibility, overlay, notification listener, Shizuku, contacts, usage stats, storage, all-package query, boot.
Forbidden by test: SMS, call log, fine and background location, phone state, device admin, install packages.

## 3. Milestone APKs (QA key CN=GreenSoil ONE QA, cert SHA-256 0a3ba7aa...675ca5)

| Milestone | Commit | APK SHA-256 |
|---|---|---|
| M1 Reactor factory, exclusions | 9e47bc5 | a07de899b5dd636d32b6b93c9f6552f1c565abc0b4663f6db40136b9fd50fd5b |
| M2 Original intro, ARM64-only | 9475133 | 443d2e0d6887a742e7fcfeacca880183ee932c1884c7982088fc06362b147e40 |
| M3 Bug Hunter, Project Center, Gold/Silver/Local | 131cd35 | 05c096105e76e6ed295c2daf1fa8604776b966e5a1c722ce176ee717eed6cee4 |
| M4 Council, architecture demo, original studios | 3702557 | 522be33444f2e6076e54062c200e405fdc5078b4c57d9d0b5bfbeed14273e3e5 |

Package `com.greensoil.jarvis.unified.visualrelease` installs beside existing apps; each milestone installs over the previous one (same signer).

## 4. Parity matrix

| Requirement | Status | Where / evidence |
|---|---|---|
| Original 3D core models (42, incl. Golden/Multicolour themes, Jellyfish, Orb, humanoid) | RETAINED (original code embedded) | donor renderer `view=visual`; Master Control multicolour orb, APEX Royal gold themes in Core Studio |
| Intelligence Reactor 3D factory default | MERGED | `FACTORY_CORE = 'hero-reactor'`; Flutter store defaults to NEO |
| Serpent (incl. prototype), AIRA, toy armoured full-body robot | EXCLUDED | removed from Home, switchers, diagnostics, brain tool, voice; old prefs migrate to Core; files kept as backup |
| Save as Default, last-used vs saved default | MERGED | precedence tested |
| Colour/preset/glow/size/animation customization, live preview | RETAINED (original CoreStudio + AnimationLab) | native Model Studio tabs |
| Original cinematic intro, boot sound, spoken welcome, Skip, Replay, mute | MERGED | original Intro.tsx + 1.0.41 script; native Tamil/English/Tanglish narration in one queue; Replay in Appearance |
| "Stage 4 - Final Activation" caption | MISSING | not present in source or the 1.0.41 build; not invented |
| Animated architecture demo (User > CIC > specialists > routing > debate > arbiter > output) | NEW (no prior source) | drawer "How JARVIS thinks"; illustrative banner; real status grey NOT VERIFIED |
| Nine agents, bounded debate, dissent, Risk/Data veto | NEW (no prior source) | Trading AI > Run specialist debate; PAPER only |
| AI Bug Hunter, Full System Audit | NEW (no prior source) | top-right menu; 21 read-only checks; unverifiable checks are NOT TESTED |
| Project Center | NEW (no prior source) | top-right menu; create, persist, resume, encrypted backup |
| Gold & Silver intelligence, signals with evidence, 9:45/15:45 | NEW (no prior source) | drawer "Gold, Silver & Local"; spot equivalent labelled; local rates owner-entered only |
| Location auto-detect + manual override, no hardcoded city | NEW | approximate location, on-device Geocoder, city search |
| Weather, Tamil news with source/time | MERGED | Open-Meteo, Google News RSS ta-IN |
| Private Agent / Phone Agent duplicate | MERGED | one Phone Agent entry |
| Tamil/English/Tanglish voice, Always Listen (foreground), wake word, provider failover, phone-local AI | RETAINED (not re-verified) | existing services |
| Always Listen in background / lock screen | MISSING | no foreground microphone service exists although the permission is declared |
| Backup/restore of visual preferences across reinstall | MISSING | Project Center and memory have encrypted backups; NEO look lives in WebView storage only |
| Notification tap opens the Gold & Silver page directly | MISSING | reminder opens JARVIS |

## 5. Install and physical acceptance checklist (iQOO 13)

1. Copy the APK to the phone; verify its SHA-256 with a file manager or `sha256sum`.
2. Open it with the system Package Installer. If Play Protect warns, choose the option to scan or send for review; do not turn Play Protect off. Record the exact message.
3. First launch: the intro plays (about 12 s) with captions and boot sounds; welcome is spoken in your reply language. Tap Skip on a second launch via Appearance > Replay intro.
4. Home shows Intelligence Reactor 3D. Open Models > Core Studio and Animation Lab; change colours, Save as Default, restart the app.
5. Drawer: Gold, Silver & Local > Detect my location (approximate) and Pick city; refresh; enter a local rate with its source; turn reminders on.
6. Drawer: How JARVIS thinks: play, pause, resume, skip, Tamil toggle.
7. Top-right menu: AI Bug Hunter > Run Full System Audit; share the report. Project Center: create, restart, resume.
8. Trading AI: Run specialist debate with your PAPER inputs.
9. Check gesture and 3-button navigation, keyboard over the dock, rotate the phone.
10. Report each step as PASS/FAIL with a screenshot.

## 6. Known limitations

- Physical install, Play Protect outcome and all on-device behaviour are NOT TESTED.
- QA key exists only in the build container; a later build with another key requires uninstalling this one first. Provide a durable signing key for continuity.
- `flutter_inappwebview` is a beta pin until a stable release supports AGP 9.
- Cleartext HTTP remains enabled (optional PC Ollama on the home network).
- Reminders are re-scheduled each time the app opens (no boot receiver in Standard) and may arrive a few minutes late.
- Gold and silver prices are international spot equivalents; local retail needs the owner's entry. One donor test failed once under CPU contention and passed in the next 11 runs; its name was not captured.
