# Fitness Five

A home training app for **cardio, strength, power, mobility and stretching**. Open it for a workout, a short check of an everyday ability or a few quiet minutes. The planner, timers, exercise guides, check-ins and meditations are free. No Fitness Five account is required.

**[Open Fitness Five in your browser](https://aeronauty.github.io/fitness-five/)** · [Download a release](https://github.com/aeronauty/fitness-five/releases/latest) · [Privacy](PRIVACY.md) · [How to contribute](CONTRIBUTING.md)

<p>
  <img src="docs/screens/today.png" width="23%" alt="Today with the 16-minute home workout and a chair stand check">
  <img src="docs/screens/checks.png" width="23%" alt="The repeatable check-in rotation">
  <img src="docs/screens/movement.png" width="23%" alt="A seated march demonstrated with a 3D figure">
  <img src="docs/screens/earward.png" width="23%" alt="The Earward player and its timed transcript">
</p>

## Get moving

1. **Today** offers a session. Start with a steady chair and a wall, pick a comfortable walk or do seated mobility. Check the safety instructions first. Pause and rest whenever you like.
2. **Check-ins** offers a short test when one is due. Measure only if it feels safe. Use the same setup each time, record what you actually did and follow your own trend.
3. **Week** shows the movement you logged across the five areas. Confirm completed work before saving. Five-minute practices leave the main session available.
4. **Pause** opens three original Earward meditations. You can hide the entire tab in Settings.

### What you can run

| Feature | Browser | iPhone |
| --- | --- | --- |
| Starter sessions and five-minute practices | Six guides | Six guides |
| Personal history and repeatable tests | Five everyday checks | Five everyday checks and five opt-in advanced checks |
| Reminders | Download the next round as calendar events | Optional local notifications |
| Transfer between devices | Check-in CSV import and export | Check-in CSV import and export |
| Earward and timed transcripts | Save audio for offline use | Included offline |
| Advanced programming, exercise library, load tracking | — | Included |
| Apple Health, paired Apple Watch and personal audio files | — | Optional |
| Plain-language plan changes | — | Free shortcuts and optional paid interpretation |

The browser version can be saved to your home screen. After the first successful load it caches the exercise guides. On **Pause**, choose **Keep audio offline** for the three recordings. Save your check-in CSV before clearing browser data or replacing a device. Each installation keeps a separate local log.

## Everyday check-ins

The first five checks are staggered. After each result the app schedules that test again in **four weeks** by default. Choose two, four, six or eight weeks and turn individual tests on or off. You can defer a check, fix a same-day entry or remove a result. The app suggests at most one check a day. You can still open others manually.

| Check | What to record |
| --- | --- |
| 30-second chair stand | Controlled stands with a helper beside you |
| Seated reach | Fingertip distance to the toes in cm, negative for a gap |
| One-leg stand | The shorter of your best times on each side, with a fixed support in reach |
| Two-minute walk | Distance in metres along a familiar, level route at a comfortable pace |
| Knee to wall | The smaller big-toe-to-wall distance in cm with your heel down |

Open the check for the full setup and stopping instructions. For adults who already practise the movements, the iPhone app also offers a wall sit, supported hang, floor sit and rise, push-ups and standing broad jump. [Read about these choices and their limitations](docs/guide.md).

**Use this for general adult fitness.** Check your equipment and use a helper when instructed. Skip anything unsafe. Stop for pain, dizziness or unusual breathlessness. Seek professional advice about injuries, illness or personal restrictions. Home checks cannot diagnose a condition, estimate biological age or predict lifespan.

## Optional paid assistant

Everything works without a key. On iPhone, **Today → Adjust → Describe a change** can interpret simple requests such as “20 minute walk” on the device. Manual controls are always available.

For more flexible phrasing you can provide a personal DeepSeek API key in Settings. [DeepSeek bills your API account](https://api-docs.deepseek.com/quick_start/pricing/) when you confirm a paid request. The app sends the typed text and fixed instructions, using the key for authentication. Keep personal or medical details out of the text. Fitness Five never adds your check-ins, workout history or Health data. The response can only propose an edit. Review the local plan and choose **Apply**. The planner enforces its limits again.

## Earward

The [public Earward feed](https://raw.githubusercontent.com/aeronauty/fitness-five/main/ios/Fitness/Earward/feed.json) includes the following sessions. Open a file in Earward, follow the feed, or listen directly in Fitness Five. The recordings use designed synthetic voices and intentional pauses. They contain no music.

| Session | Time | AI voice |
| --- | --- | --- |
| [The space between sounds](https://github.com/aeronauty/fitness-five/releases/latest/download/sounds.earward) | 2 min | Elspeth |
| [After the last rep](https://github.com/aeronauty/fitness-five/releases/latest/download/after.earward) | 5 min | Hawthorn |
| [The weight of a hand](https://github.com/aeronauty/fitness-five/releases/latest/download/weight.earward) | 8 min | Ruth |

[Read the transcripts](earward/scripts) or [verify and package the episodes](earward/README.md).

## Run locally

From the repository root, serve the public checkout with Python 3.

```sh
python3 -m http.server 8000 --bind 127.0.0.1
```

Open [localhost on port 8000](http://127.0.0.1:8000/). The web client has no framework, build step or external runtime dependencies.

### Build for iPhone or Apple Watch

Use macOS with Xcode, the iOS and watchOS SDKs, and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The deployment targets are iOS 18 and watchOS 11. The Apple Watch companion is embedded in the phone app.

```sh
cd ios
xcodegen generate
open Fitness.xcodeproj
```

Select **Fitness** and an iPhone simulator, then run. For your own devices, change `FITNESS_BUNDLE_ID` in [project.yml](ios/project.yml) to a unique identifier and regenerate the project. Set your own signing team for both targets and enable the HealthKit capabilities. The Watch bundle and companion references use the same setting. No cloud API key is required to build or test.

[Build checks and contribution guide](CONTRIBUTING.md) · [Source licence](LICENSE) · [Report a problem](https://github.com/aeronauty/fitness-five/issues)

Released under the MIT licence. Treat your log as private. Please keep health data, credentials and device logs out of public issues.
