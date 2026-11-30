# Recovery of GreenSoil ONE Complete QA 1.5.1 (versionCode 2007)

Source of truth: owner-supplied APK reassembled from ONE-QA-APK-Part-01..06 (Drive, 30 Nov 2026),
SHA-256 dcfb76c1f35ed1eb4a32cef675a418f9ff3b426e5fd076a1eeb463a2feb48eac (matches the owner's note).
Package com.greensoil.jarvis.unified.full.onecompleteqa, debug-signed (CN=Android Debug), Full flavor.

- lib/: 157 Dart files extracted byte-for-byte from the debug kernel (kernel_blob.bin, format v141)
  source table; applied on top of 1b817a1 (qa/one-native-renderer-20261129). 15 files are new
  (lib/one/*, lib/trading/paper_ledger_export.dart), 16 changed.
- assets/one_web/: copied unchanged from the APK. Its manifest names web commit 3fe8e5b plus an
  unpushed NativeEmbeddedView.tsx (sha256 d1bceb8b...), qa_variant qa/one-new-features-20261129.
- NOT recoverable as text: Kotlin/Java (compiled to DEX), pubspec.yaml, tests. The Dart code calls
  native channels greensoil/brief_location and greensoil/metals_schedule, absent from every pushed
  branch; see the DEX notes for their reconstruction.
