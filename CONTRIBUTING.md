# Working on Fitness Five

Thank you for helping. Please describe the behaviour you tested and include only synthetic results in reports or screenshots. Omit health records, API keys, signing material and private audio.

## Project layout

- [ios/Fitness](ios/Fitness) contains the SwiftUI app, planner, journal, check-ins, guide, player and assistant. [ios/FitnessWatch](ios/FitnessWatch) contains the optional companion. XcodeGen creates the Xcode project from [ios/project.yml](ios/project.yml).
- [backend/fitness](backend/fitness) holds the exercise and segment sources, reference planning rules and 3D movement checks. The Python reference supports content authoring. Neither client needs a running Python service.
- [web](web) is a static browser edition using the starter flows. [scripts/WebExport.swift](scripts/WebExport.swift) uses the native library to generate the step timings, test descriptions and 3D joint samples. Both editions use the same [Earward shelf](earward/README.md).
- [docs/guide.md](docs/guide.md) covers training assumptions and source material. Keep check-in instructions and limitations clear.

## Build and test

### Native apps

Use a full Xcode installation with both SDKs and an iPhone simulator. Install XcodeGen, for example with `brew install xcodegen`. List the simulators with `xcrun simctl list devices available`. Replace the destination below if needed.

```sh
cd ios
xcodegen generate
xcodebuild test -project Fitness.xcodeproj -scheme Fitness \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -parallel-testing-enabled NO
```

The tests use an isolated UI-test journal. A simulator-only case requests notification permission and switches reminders off after testing. No paid assistant requests are made. A physical Watch, phone pairing and Health permissions need separate device testing.

### Exercise content and kinematics

Use Python 3.11 or newer. From the repository root, create a local environment and run the reference tests.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install pytest
.venv/bin/python -m pytest -q backend/tests
python3 backend/scripts/pack_phone.py --check
python3 earward/export.py
```

Set `PYTHONPATH=backend` if your runner does not honour the included pytest configuration. Cross-language tests also use Node.js and the Swift compiler when available.

An exercise file defines cues, equipment and optional keyframes. Distances use body heights. The figure faces positive x, y is up and z points to its right. Joint angles are in degrees. Track contacts, supported props and the planted foot across the full movement. The tests compare the Python reference with the Swift and JavaScript figures. Check actual playback as well.

When changing source exercises, segments or reference plan templates, regenerate the native resource. For a change to an everyday flow, test or demo, also regenerate the browser resources with a Swift toolchain.

```sh
python3 backend/scripts/pack_phone.py
scripts/pack-web.sh
scripts/pack-web.sh --check
```

The app icon comes from [web/mark.svg](web/mark.svg). Use `scripts/icons.sh` with `rsvg-convert` installed to update all native and web sizes.

### Browser

Use Node.js 22 or newer and Python 3. The web app itself has no third-party scripts or package manager dependencies.

```sh
node --test web/tests/core.test.mjs
python3 -m http.server 8000 --bind 127.0.0.1
```

With the server running, use a second terminal for the optional cross-browser tests.

```sh
.venv/bin/python -m pip install playwright
.venv/bin/python -m playwright install chromium webkit
.venv/bin/python web/tests/flows.py http://127.0.0.1:8000/
```

These tests use fresh browser profiles. They check logging, reminders, CSV round trips, offline reloads, real audio playback, seeking and resume. When changing a cached asset, update the static cache version in [sw.js](sw.js) and include any new required files. Serve over HTTPS or loopback for service workers.

## Interchange

Check-in CSV is UTF-8 with the exact header `date,check_id,value,unit`. Dates are local calendar days in `YYYY-MM-DD` form. Use decimal points, no grouping, and the IDs and units in [CheckIns.swift](ios/Fitness/CheckIns.swift). The browser supports the five everyday checks. Future dates and invalid values are rejected. Duplicate tests on a date keep the existing reading. A file must be smaller than 2 MiB.

## Before opening a pull request

Check light and dark modes, small displays and larger text. Keep the planner usable without payment or network access. Include tests for changes to scheduling, data transfer and recovery limits. Keep new movement and audio contributions original or licensed for redistribution under the project terms. Contributions are released under [MIT](LICENSE).
