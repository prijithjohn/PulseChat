# Frontend

PulseChat's Flutter application lives in this directory.

## Web offline storage

Drift web storage uses `WasmDatabase.open`. Keep `web/sqlite3.wasm` and
`web/drift_worker.js` in sync with the Drift version in `pubspec.lock`; both
files in this project come from the matching Drift GitHub release. Flutter's
web server serves the WASM file with the required `application/wasm` content
type. Native builds continue to use SQLite through `NativeDatabase`.
