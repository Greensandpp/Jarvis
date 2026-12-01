# CLAUDE_JARVIS-ONE_20261201_M5_Recovery-Instructions

How any authorised assistant (Claude, ChatGPT) resumes GreenSoil ONE / JARVIS from M5.

## 1. Get the source
- Repo `Greensandpp/Jarvis`, branch `claude/greensoil-jarvis-android-qa-0prbo2`, commit `2eb7421` (M5 built from `4a6afd9`).
- Renderer donor `Greensandpp/GreenSoil-Command-Center`, same branch, commit `aadcf3a`.
- Or the source ZIP `CLAUDE_JARVIS-ONE_20261201_M5_Source-ZIP.zip` (SHA-256 `75cd8f06…1b3`). In Drive it is split into 40 parts (folder `20261201_M5/Source-ZIP-parts`); with the APK in 30 parts (`APK-parts`). Checksums per part: `CLAUDE_JARVIS-ONE_20261201_M5_PARTS-SHA256-3MB.txt`. Concatenate `.part01`, `.part02`, … in order (`cat *.part* > file` or `copy /b part01+part02+… file` on Windows) and check the SHA-256.
- Read first: `docs/ONE_QA_RELEASE_20261201_M5.md` (gates, canonical map, limitations), then this folder's progress report.

## 2. Build (Linux)
- Flutter 3.50.1 stable, Android SDK platform 36, build-tools 36.0.0, JDK 17+.
- Renderer: `cd GreenSoil-Command-Center && npm ci && npx vitest run && npx vite build -c vite.native.config.ts`, then copy `dist-native/` into `Jarvis/assets/one_web/` and regenerate `build-manifest.json` (file SHA-256 map).
- App: `cd Jarvis && flutter pub get && flutter analyze && flutter test && flutter build apk --release --flavor standard --target-platform android-arm64`.
- Signing: create `android/key.properties` (gitignored) pointing to the owner's keystore. Without it, release uses the debug key. Never commit keys.

## 3. Verify an APK
`apksigner verify --print-certs`, `zipalign -c -P 16 4`, check every `lib/arm64-v8a/*.so` LOAD p_align ≥ 16384, `aapt2 dump badging` for package/permissions.

## 4. Rollback
- Previous APK milestones: M4 `3702557` (SHA-256 `522be334…e3e5`), M3 `131cd35`, M2 `9475133`, M1 `9e47bc5`.
- Pre-session checkpoint: `c54d620`. Recovered owner build: local branch `recovery/one-complete-qa-1.5.1-20261130` (merged at `cf6d295`).

## 5. Rules carried forward
No production trading changes or real orders; PAPER read-only. No Play Protect bypass. Serpent, AIRA, toy robot stay excluded. Factory core Intelligence Reactor 3D. Never mark untested work complete.
