# CLAUDE_MASTER_RECOVERY_INDEX

Created by CLAUDE · last updated 2026-12-01 07:35 IST · policy: `Claude Projects/CLAUDE_BACKUP_POLICY.md`
Drive root: `ChatGPT/Claude Projects` (https://drive.google.com/drive/folders/19Y6Q1NaCRqu3Z-xrqCtlxO1KVW4kqUuH), Restricted.
Any assistant resuming a project: open its latest progress report and recovery instructions first.

## Projects

| Project | Latest version | Status | Last verified backup | Recovery checkpoint | Next action |
|---|---|---|---|---|---|
| JARVIS-ONE (GreenSoil ONE / JARVIS Android) | 1.5.1 · M5 (versionCode 252) | ACTIVE | 2026-12-01: text records only; APK and source ZIP BACKUP PENDING | Jarvis `2eb7421` + donor `aadcf3a`; APK SHA-256 `a16e232b…8249` | Owner: install M5 on iQOO 13 (checklist); decide large-file backup method |

Other Claude-touched GreenSoil repositories have no Claude backup entry yet; they will be added when Claude next works on them.

## JARVIS-ONE

Drive folder: `Claude Projects/JARVIS-ONE` (https://drive.google.com/drive/folders/12_lUb-adkHicah2GbF3MooxaEdTGMqgS)

Completed: recovery of owner's ONE 1.5.1 build; merge with M1–M4; original intro, models, studio, Daily Brief, architecture; Bug Hunter; signed ARM64 Standard APK; 314 + 297 tests.
Pending: physical iQOO 13 acceptance; background Always Listen; owner durable signing key; large-file Drive backup.

### 20261201_M5 (https://drive.google.com/drive/folders/13Nk0wHAF2kYZs8ANArH9Fjpx7yS3PGkX)

| File | Drive ID | Bytes | SHA-256 | Status |
|---|---|---|---|---|
| CLAUDE_JARVIS-ONE_20261201_M5_Progress-Report.md | 1b5FTbRaZYvj21nNpgUbGem1f8neiLHll | 3086 | 01022c91…29eb3 | UPLOADED, size verified |
| CLAUDE_JARVIS-ONE_20261201_M5_QA-Release-Report.md | 1wjneSrV4UW-ge8bgXjRMNGKvobR-WIj1 | 8446 | d63da4dd…b0cd8a86 | UPLOADED, size verified |
| CLAUDE_JARVIS-ONE_20261201_M5_Recovery-Instructions.md | 1snSbQPLGZ5Q4MP1r226fR4tydnmvVl03 | 2062 | 3484fc74…a204982 | UPLOADED, size verified |
| CLAUDE_JARVIS-ONE_20261201_M5_SHA256SUMS.txt | 1Dtls3fSxFFweaWPpXUqjlPvdN7DoXJzl | 460 | 6a2e75cf…8f28b | UPLOADED, size verified |
| CLAUDE_JARVIS-ONE_20261201_M5_PARTS-SHA256.txt | 1NEIigG-JHxp7oi6Ag3hhK6FD-2wnBXU4 | 2824 | 78eb9eed…ab682 | UPLOADED, size verified |
| CLAUDE_JARVIS-ONE_20261201_M5_Test-Logs.txt | 1UMBBPq98FKPgx-qxa41ZViFGS2BuVYsR | 434 | ded21f32…7d9f61e | UPLOADED, size verified |
| CLAUDE_JARVIS-ONE_20261201_M5_QA-APK-standard-arm64.apk | — | 87205500 | a16e232b…8249 | BACKUP PENDING (connector limit ~3.1 MB per upload) |
| CLAUDE_JARVIS-ONE_20261201_M5_Source-ZIP.zip | — | 117986648 | 75cd8f06…b1e3 | BACKUP PENDING (same) |

### 20261130_M1-M4_Earlier-Checkpoints (https://drive.google.com/drive/folders/1cIkhJm1NXp0ck06PAJOknZA36sLJjj6T)

| File | Drive ID | Bytes | Status |
|---|---|---|---|
| CLAUDE_JARVIS-ONE_20261130_M1-M4_QA-Release-Report.md | 1M-jMmNsqGW6Ze7kSd-IZsSDeVkrZkntN | 9379 | UPLOADED, size verified |
| CLAUDE_JARVIS-ONE_20261130_M1-M4_SHA256SUMS.txt | 1CZJmanPfUqox-RR7-1Mb16q0im_Yx0pr | 598 | UPLOADED, size verified |
| M1–M4 APKs (86–87 MB each), 30 Nov source ZIP (118 MB) | — | — | BACKUP PENDING; rebuildable from pushed commits 9e47bc5 / 9475133 / 131cd35 / 3702557 |

GitHub (all pushed): Greensandpp/Jarvis and Greensandpp/GreenSoil-Command-Center, branch `claude/greensoil-jarvis-android-qa-0prbo2`. Rollback `c54d620`.
