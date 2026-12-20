# Changelog

All notable changes to the Tally web app/PWA and sync server are recorded here.
The native iOS app is versioned and released independently; see
[`ios/CHANGELOG.md`](ios/CHANGELOG.md).

The project follows semantic versioning. Web/server releases use tags named
`vX.Y.Z`; native iOS releases use `ios-vX.Y.Z`.

## [Unreleased]

### Changed

- Merged the former `tally-web` project into the main Tally repository next to
  the native iOS app under `ios/`, matching the Hubblarr monorepo layout: root
  PWA and Fastify sync server under `src/web` and `src/server`, shared `tests/`,
  and the SwiftUI app in `ios/` with XcodeGen and `ios-v*` releases.

## [1.0.0] - 2026-08-27

### Added

- Local-first web app/PWA porting the iOS habit model, contribution grids,
  statistics, theme system, reminder settings, JSON import/export and
  configurable day boundary.
- Self-hosted sync authentication foundation with Fastify, SQLite, Kysely,
  Argon2id-hashed sync codes and session management.
