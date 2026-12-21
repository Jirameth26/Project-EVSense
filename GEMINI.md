# Project Rules — EVSense Logger v1

Always read `docs/EVSense_Logger_v1.md` as the single source of truth before making architectural or schema changes.

## Hard Rules (Non-Negotiable)
1. **Offline 100% in v1:** Zero network calls in the Flutter app. NEVER install `google_fonts`; use bundled `.ttf` fonts in `assets/fonts/`.
2. **No Code Generation:** NEVER use `build_runner`, `riverpod_generator`, `freezed`, or `drift`. Use manual `flutter_riverpod` (`NotifierProvider`) and raw SQL via `sqflite`.
3. **Application ID:** Must be `com.evsense.app` (Android minSdk 29, targetSdk 34-35).
4. **SQLite Rules (Android):**
   - Enable `PRAGMA foreign_keys = ON;` inside `onConfigure`.
   - Enable WAL mode via `await db.rawQuery('PRAGMA journal_mode = WAL;');` (never `db.execute`).
   - Set `await db.rawQuery('PRAGMA busy_timeout = 5000;');` inside `onConfigure` to prevent `SQLITE_BUSY` across UI and Background isolates.
   - Use batch inserts every 5 seconds during recording.
5. **Raw First, Clean Later:** Never drop low-accuracy GPS points inside the app. Store `accuracy_m` and set `gps_provider_status = 'LOW_ACCURACY'` when `accuracy_m > 20.0`.
6. **UTC Everywhere:** Store `timestamp_utc_ms` and ISO-8601 `Z` with `timezone_offset_min`. Use local time (`+07:00`) only for UI display and `.zip` filenames.
7. **Gyro-Safe Accelerometer:** Use `UserAccelerometer` (`user_ax/ay/az` + `accel_mag_rms`). If no event arrives within 3 seconds, log `NULL` and continue GPS recording without blocking.
8. **Optional Photos:** Start/End dashboard photos are optional. If taken, compress to max width `1280px`, JPEG quality `80%`. Include `start_photo_file` and `end_photo_file` (`"dash_start.jpg"` / `null`) in `trip_meta.json`.
9. **Edge Cases & Calculations:**
   - Use `odo_distance_km` for `calc_kwh_100km = ((start_soc - end_soc) * battery_kwh) / odo_distance_km`.
   - If `CHARGED_MID_TRIP` (`end_soc > start_soc`), store `calc_kwh_100km = NULL` (never negative).
   - When editing a saved trip in History, recalculate `odo_distance_km`, `calc_kwh_100km`, and `quality_flag`, and reset `sync_status = 'PENDING'` if it was `'EXPORTED'`.
   - Never auto-delete trips from SQLite after exporting `.zip`.
10. **Light Mode & Responsive:** Light Mode default. Never use `flutter_screenutil`. Use `LayoutBuilder`, `SafeArea`, `SingleChildScrollView`, `Wrap`, and `ConstrainedBox`. Prevent `RenderFlex overflow` at `360dp` width, landscape mode, and large system font scales.

## Workflow Rules
- Work strictly one Phase at a time as requested.
- After implementing a phase, always run `flutter analyze` and fix all warnings/errors before reporting completion.
