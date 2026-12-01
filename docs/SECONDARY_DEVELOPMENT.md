# PathLab — independent continuation plan

Branding change: 2026-12-01. PathLab is a provisional display name for the independently maintained variant. It is not an official upstream release or an endorsement by the original maintainer.

Upstream: https://github.com/Reukix/Reloc/tree/31d43fbf108f0202c2188f699c5fa0e3b0a8bd67 (v1.0.7).
Upstream source is licensed under AGPL-3.0-only; retain the upstream LICENSE, copyright notices, change notices and complete corresponding source, including this overlay and build scripts, for distributions under that license.

## Build and development plan
- Keep the upstream revision fixed until an intentional upgrade and regression review.
- Branding overlay: scripts/apply-branding.py modifies the XcodeGen display name, localized display/permission text and selected presentation strings; replaces the icon with the existing independently made icon in this repository. It checks that Core and UI Swift/Objective-C files are unmodified.
- For now keep the existing bundle ID, URL scheme, internal target, backup formats and protocol identifiers. Audit dependencies and signing before any independent bundle ID migration.
- Review new UI/features in a separate branch; retain exact upstream revision and all corresponding changes for each distributed version.
- Verify PathLab branding and upstream source: credential-free macOS Xcode build, triggered on relevant overlay changes, with no IPA uploaded.
- Authorized PathLab build (protected output): existing manually dispatched build with the same protected output handling; existing credential setup is not modified.
- Device acceptance: compare authorized test-device behavior with the upstream baseline; test start/stop/recovery, foreground/background transitions, route/joystick functions, import/export, and permissions. Compilation alone is not evidence of runtime functionality.
- Publish under the new maintainer's identity, not upstream's. Rebranding is not a promise of anonymity and does not remove attribution obligations.
