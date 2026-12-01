# GreenSoil ONE / JARVIS: QA release M5, 1 Dec 2026

Supersedes `ONE_QA_RELEASE_20261130.md` (M1–M4) for current status.
Legend: **PASS** = verified here with the evidence named · **FAIL** = verified not to meet the gate ·
**NOT TESTED** = needs the owner's iQOO 13 or a live account. No browser or unit check is reported as
physical acceptance.

## 1. Sources and recovery

| Item | Value |
|---|---|
| Target repo / branch | `Greensandpp/Jarvis` · `claude/greensoil-jarvis-android-qa-0prbo2` @ M5 commit `4a6afd9` |
| Donor repo / branch | `Greensandpp/GreenSoil-Command-Center` · same branch name @ `aadcf3a` |
| Rollback point | `c54d620` (on origin as `qa/one-command-dashboard-20261129`) |
| Owner Drive package | Master ZIP (references, contact sheets, prompts), 1.0.41 APK, ONE Complete QA APK in six parts |
| ONE Complete QA APK | reassembled SHA-256 `dcfb76c1f35ed1eb4a32cef675a418f9ff3b426e5fd076a1eeb463a2feb48eac` = owner note; package `com.greensoil.jarvis.unified.full.onecompleteqa`, 1.5.1 (2007), Full flavour, debug key |
| Dart source recovered | 157 files, byte-exact, from the APK's debug kernel source table (format v141); unpushed branch `qa/one-new-features-20261129` |
| Native code recovered | `BriefLocationBridge`, `MetalsSchedule`, `MetalsReviewJob`, `MainActivity` changes: decompiled from DEX (jadx 1.5.6) and rewritten in Kotlin, behaviour-identical; ambiguous spots listed in the recovery branch commit `f3c7c15` |
| Renderer recovered | unpushed `NativeEmbeddedView.tsx` read from the APK's compiled bundle and ported to donor `aadcf3a` (studio view, activity moods, vertical position, undo, reset) |
| Recovery branch | local `recovery/one-complete-qa-1.5.1-20261130` (b431284, 42c189a, f3c7c15, 63483b5), merged into the QA branch at `cf6d295` |

## 2. Canonical implementation per function (duplicates removed)

| Function | Canonical | Retired |
|---|---|---|
| Gold & Silver, Daily Brief, local market, weather, Tamil news | original `lib/one/metals_*`, `brief_location*`, `todays_news` + `MetalsReviewJob` | rebuilt `local_intel` stack and its location bridge |
| JARVIS Architecture demo | original `lib/one/architecture.dart` (12 stages, 16 agents, 12/19/30 s, evidence-linked nodes) + new EN/TA narration, mute | rebuilt `architecture_demo` |
| Full System Audit | AI Bug Hunter (read-only, ZIP export, reads recorded PAPER evidence) | Settings "Smart System Check" entry (now opens the Bug Hunter); Trading Center keeps its live PAPER check (different function) |
| Project Center | full Project Center (create, persist, resume, encrypted backup, recent sessions) | original empty "No saved sessions yet" section |
| Menu | one Command Center registry (original 1.5.1 order + Customization Studio + AI Bug Hunter), opened from both Home corners | separate top-right bottom sheet |
| Debate | both kept, different functions: original local LLM design debate; Agent Council for PAPER trade review | none |
| Private / Phone Agent | one Phone Agent entry | duplicate label |

## 3. Release gates

| Gate | Result | Evidence |
|---|---|---|
| 1 Source identified, checkpoint, parity | PASS | sections 1, 2, 5 |
| 2 Gradle/plugins fixed properly | PASS | InAppWebView AGP 9 pin; native channels reconstructed; analyzer 0 errors / 0 warnings |
| 2 Signed ARM64 Standard APK | PASS | v2 verified, CN=GreenSoil ONE QA (SHA-256 `0a3ba7aa…675ca5`), arm64-v8a only, not debuggable, no kernel/source shipped |
| 2 16 KB alignment, Android 16 | PASS | `zipalign -c -P 16` OK; 18/18 `.so` LOAD p_align ≥ 16384; targetSdk 36 |
| 2 Manifest, permissions, exports | PASS | 13 permissions (below); exported: launcher and DUMP-guarded ProfileInstallReceiver only; MetalsReviewJob not exported, BIND_JOB_SERVICE |
| 3 Play Protect on iQOO 13 | NOT TESTED | owner install with Play Protect on |
| 4 Models, exclusions, Reactor default, studio, intro, menu | PASS (browser + unit) / NOT TESTED (device) | 42 NEO models + Golden Energy Core, Multicolour Energy Core, Golden Humanoid; Serpent/AIRA/robot excluded; studio panel stays open, colours apply live and persist (Chromium); intro 12–13 s |
| 5 On-device AI without PC, voice, background | NOT TESTED | needs device |
| 6 Sessions, backup, Bug Hunter, location, metals, news, notifications | PASS (unit) / NOT TESTED (device, live sources) | 314 app tests |
| 7 No trading changes, orders, payments, secrets | PASS | no trading repo touched; council and audit source-scanned; key outside repo |
| 8 Deliverables | PASS | APK + SHA-256, source ZIP, this report |

Tests: Flutter 314/314, donor (renderer) 297/297, `flutter analyze` 0 errors, 0 warnings.

### Permissions (Standard M5)
INTERNET, ACCESS_NETWORK_STATE, WAKE_LOCK, ACCESS_COARSE_LOCATION, RECEIVE_BOOT_COMPLETED, FOREGROUND_SERVICE,
RECORD_AUDIO, FOREGROUND_SERVICE_MICROPHONE, POST_NOTIFICATIONS, VIBRATE, MODIFY_AUDIO_SETTINGS, SET_ALARM, CAMERA.
RECEIVE_BOOT_COMPLETED is new versus M4: the recovered opt-in metals review job is persisted
(`JobInfo.setPersisted`), which Android allows only with it. It is a normal install-time permission; no boot
receiver component is declared. Still removed in Standard: accessibility, overlay, contacts, usage stats, write
settings, storage, all-package query, notification listener, Shizuku. The owner's ONE Complete QA APK was the Full
flavour with those; M5 does not ship them.

## 4. APKs (same signer; each installs over the previous)

| Milestone | Commit | SHA-256 |
|---|---|---|
| M4 | 3702557 | 522be33444f2e6076e54062c200e405fdc5078b4c57d9d0b5bfbeed14273e3e5 |
| **M5** | **4a6afd9** | **a16e232bea2979af2ef8bf8aa93212406404f76a4cb0810630aeb42304d88249** |

versionName 1.5.1-standard-visual-release-qa, versionCode 252, package `com.greensoil.jarvis.unified.visualrelease`.

## 5. Parity with the owner's acceptance checklist

| ID | Requirement | Status |
|---|---|---|
| P1-04 | Clean Home, top-right single menu, mic/send pill | DONE (menu from both corners); device NOT TESTED |
| P1-06 | Factory Reactor, saved default, reset | DONE (browser + unit) |
| P1-07 | Golden energy core, multicolour orb, golden humanoid selectable | DONE (original code) |
| P1-08 | Exclude AIRA, Serpent, toy robot | DONE |
| P1-09/10/11 | Original studio, palette stays open, colours live and persist, size/position/glow/speed/undo | DONE (Chromium evidence) |
| P1-12 | Cold-start intro 10–12 s, skip, replay, mute | DONE (browser 12–13 s); device audio NOT TESTED |
| P1-13/14 | Architecture deployment, debate, arbiter, demo vs live | DONE (original + narration) |
| P1-16 | Project Center | DONE |
| P1-18 | Gold/silver local retail with evidence | RECOVERED original; needs owner's authorised source configured on device |
| P1-19..22 | One-tap audit, duplicates, ZIP export, no side effects | DONE (in-app); emulator/device UI automation not run |
| P0-02..05 | On-device AI replies, failover, honest status | code retained; NOT TESTED on device |
| "Stage 4 — Final Activation" line | MISSING | not in any source, 1.0.41 or ONE 1.5.1; not invented |

## 6. Install and acceptance (iQOO 13)

1. Verify the APK SHA-256, open with the system installer, keep Play Protect on, record any warning text.
2. Cold start: intro with voice; Skip; Appearance → Replay intro.
3. Menu (either corner): Customization Studio, change colours and size, Save as Default, restart.
4. Models: Golden Energy Core, Multicolour Energy Core, Golden Humanoid Hologram, NEO Reactor.
5. Personal Assistant → JARVIS Daily Brief: detect or set market; configure source; enable alerts; check 09:45 / 15:45.
6. JARVIS Architecture: intro with narration, Pause, Skip, Voice off.
7. AI Bug Hunter → Run Full System Audit → Export QA bundle (ZIP).
8. Project Center: create, restart, resume. Trading Center: PAPER read-only status.
9. Gesture and 3-button navigation, keyboard, rotation. Report each step PASS/FAIL with a screenshot.

## 7. Known limitations

- Device behaviour, Play Protect outcome and live data sources are NOT TESTED here.
- QA signing key lives only in the build container; provide a durable key for continuity.
- `flutter_inappwebview` 6.2.0-beta.3 pin until a stable AGP 9-compatible release.
- Cleartext HTTP stays enabled (optional PC Ollama on the home network).
- Always Listen in the background or on the lock screen: no foreground microphone service exists.
- Decompiled native code was reconstructed faithfully but has not run on a device.
