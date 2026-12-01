# Claude instructions for this repository (GreenSoil ONE / JARVIS)

## Owner standing policy: automatic backup and recovery
Follow `docs/claude-recovery/CLAUDE_BACKUP_POLICY.md` in every session, without being asked:
- On resume, first read the latest progress report and recovery instructions in `docs/claude-recovery/`
  (mirrored in Google Drive `ChatGPT/Claude Projects/JARVIS-ONE`) and continue from that checkpoint.
- After each milestone and before ending, write a dated IST progress report, back up artifacts to Drive with
  `CLAUDE_ProjectName_YYYYMMDD_Version_ArtifactName` names, update `CLAUDE_MASTER_RECOVERY_INDEX.md`, verify
  uploads (IDs, sizes, SHA-256) and mark anything not uploaded BACKUP PENDING. Never claim an unverified backup.
- Backups stay Restricted. Never upload keys, keystores, tokens or passwords.

## Project rules carried forward
- No production trading changes, no real orders, PAPER read-only only. No Play Protect bypass.
- Serpent, AIRA and the toy armoured robot stay excluded; factory core is the Intelligence Reactor 3D.
- One implementation per function; reuse original implementations before writing new ones.
- Never mark untested functionality as completed.
