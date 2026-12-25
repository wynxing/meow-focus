# AGENTS.md

Guidance for coding agents working in this repository.

## Source of truth

- **Code and the current request win.** The live code, tests, configuration, and the user's current request are the source of truth. `README.md`, `docs/` (PRD, art/UI/architecture guides), `CHANGELOG.md`, commit messages, and code comments are reference material only; they can be outdated, incomplete, or contradictory.
- If documentation conflicts with actual behavior or with the user's request, follow the code and the request. Do not revert, preserve, or defend outdated behavior just to stay consistent with old docs.
- Documentation is expected to follow the implementation. When a change makes docs inaccurate, update the relevant docs in the same branch instead of letting docs constrain the implementation.
- **Do not invent facts.** Before changing code or claims, inspect the real source, configuration, `pubspec.yaml`, `.github/workflows/`, and tests. Do not guess paths, endpoints, constants, asset names, or test results from docs or memory.
- For version-specific APIs, confirm exact fields and values in local types, bundled docs, or official sources before coding.

## Implementation and verification

- Keep changes scoped to the task; preserve existing conventions and avoid drive-by refactors.
- Prefer reversible defaults and make progress on clear requirements. Ask the user only before destructive or irreversible actions (deleting others' data, publishing, sending, paying) or when only the user knows the answer.
- Mobile changes: run `flutter analyze` and `flutter test` in `mobile/`.
- Server changes: run `go test ./...` in `server/`.
- Never report unexecuted tests, device runs, or cloud builds as verified. State unchecked areas explicitly.
- When changing UI or user-visible copy, keep the layout guards, copy guard, progressive-disclosure tests, and golden baselines in sync (`flutter test --update-goldens` when visuals change).

## Cat animation experiments

- Read [the development roadmap and animation regression history](docs/DEVELOPMENT_ROADMAP.md) before changing cat rendering. The local-layer rig experiment (`d2d9129`) repeatedly exposed ear/tail seams; `fee9f62` restored the intact-master continuous mesh to preserve the contour. This is a baseline for comparison, not a ban on trying improved rendering techniques on an experimental branch.
- Preserve the original masters and known-good behavior until the new approach has passed both home and study pose checks: contour continuity, planted paw/contact anchors, extreme and combined movement, slow swipes vs localized dwell, reduced motion, and image-handle lifecycle. Run the existing contour, rig, interaction and layout tests and capture motion evidence; do not blindly regenerate goldens.

## Repository layout and commands

- `mobile/`: Flutter client (Android is the verified target). Native shell directories (`android/`, `ios/`) are not committed. To build or run locally:
  ```bash
  cd mobile
  flutter create . --platforms=android --org com.wynxing --project-name meow_focus
  flutter pub get
  dart run tool/patch_android_manifest.dart
  flutter run
  ```
- `server/`: Go backend. `STORE_DRIVER=memory|postgres|auto` (`auto` uses PostgreSQL when `DATABASE_URL` is explicitly set, otherwise in-memory). Embedded migrations run automatically at startup in PostgreSQL mode.
- `docs/`: product, architecture, UI, and art references plus current preview images (`docs/art/`). Treat them as background, not as a contract.
- Current UI language: Moebius clean line × Risograph paper style. Reuse `mobile/lib/core/widgets/paper_ui.dart` and `AppTheme.riso*` colors. Discuss major visual changes with the user first.
- Keep persistent UI copy low-density with progressive disclosure; `mobile/test/copy_guard_test.dart` enforces a 24-character limit per standing Chinese text item.
- Release flow: bump `version` in `mobile/pubspec.yaml` on `main`, then push a `v*` tag. `.github/workflows/release.yml` builds the Android APK, the Linux server binary, and SHA-256 checksums, and publishes a GitHub Release. Docs-only changes do not need a release tag.
- CI: `.github/workflows/ci.yml` runs `server-ci` (Go tests with PostgreSQL) and `mobile-ci` (`flutter analyze` + `flutter test`) on pull requests to `main` and pushes to `main`.
