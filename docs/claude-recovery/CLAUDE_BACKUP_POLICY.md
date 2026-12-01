# GreenSoil: Claude automatic backup and project recovery policy (owner instruction, 1 Dec 2026)

Applies to every GreenSoil project Claude works on.

1. Back up to Google Drive master folder `ChatGPT` (https://drive.google.com/drive/folders/1GrA8bnIBc6GotEGXAUhpjWhzLUfZ3CJU) → `Claude Projects/<ProjectName>/<YYYYMMDD>_<Milestone>/`.
2. File names: `CLAUDE_ProjectName_YYYYMMDD_Version_ArtifactName`.
3. Save source/ZIPs, APKs/builds, scripts, images/videos/design references, approved requirements and decisions, prompts and recovery instructions, GitHub repo/branch/commit, test reports and QA evidence, bugs/blockers/pending corrections, deploy and rollback steps, conversation summaries, latest working and verified checkpoints. Preserve originals and history.
4. A dated progress report (IST) for every meaningful session, including failed or interrupted ones: project, created by CLAUDE, version/milestone, completed / partial / pending, verified tests, bugs and blockers, files changed, commits, recovery checkpoint, next steps, Drive links, backup status. Never mark untested work completed.
5. Save-first: back up after each milestone and before ending, pausing or delivering. On resume, read the latest recovery report first and do not repeat completed work.
6. Maintain `Claude Projects/CLAUDE_MASTER_RECOVERY_INDEX` covering every project: latest version, status (ACTIVE / HOLD / BLOCKED / COMPLETED), done and pending, last verified backup date, links, checkpoint, next action.
7. Security: backups stay Restricted; never public links; never upload keys, passwords, signing keys, tokens or keystores; never delete verified backups without owner approval; zero extra subscription cost.
8. Verify uploads (file IDs, sizes, SHA-256). If an upload fails, keep the bundle, report the exact blocker, mark BACKUP PENDING. Never claim a backup that did not happen.

Known limit (1 Dec 2026): the Drive connector in Claude Code accepts about 3.1 MB per upload; larger files need owner-approved handling (3 MB parts, manual upload, or another approved store).
