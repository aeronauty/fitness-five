# Earward recordings

[Follow the feed](https://raw.githubusercontent.com/aeronauty/fitness-five/main/ios/Fitness/Earward/feed.json) in Earward or download individual `.earward` files from the [release](https://github.com/aeronauty/fitness-five/releases/latest).

The scripts in [scripts/](scripts) were written for Fitness Five. The included audio was rendered with the Earward narration workflow using its designed synthetic voices, Elspeth, Hawthorn and Ruth. The files include intentional quiet intervals. There are no voice templates, private recordings, music, model weights or personal stories in this package.

The checked-in [feed and M4A recordings](../ios/Fitness/Earward) are the playback source. Building either app requires no speech model or rendering service. Generating new narration from text is a separate production step. Use audio and voice permissions suitable for public redistribution, review the result and retain accurate voice labels.

## Verify and export

From the repository root, use Python 3.

```sh
python3 earward/export.py
python3 earward/export.py --out /tmp/fitness-five-episodes
```

The verifier checks transcript agreement, cue order, duration bounds, byte counts, SHA-256 values, unique episode IDs and voice metadata. It builds each envelope from the included audio. No sign-in or network request is involved.

## Format

The feed uses version 1. Its `audio` names resolve relative to the feed URL. The `seconds` and `cues` fields let Fitness Five display elapsed time and the current paragraph. The cue values are seconds from the start, one per blank-line-separated paragraph.

Each share file begins with the nine ASCII bytes `EARWARD1\n`, followed by an unsigned 64-bit big-endian metadata length, the UTF-8 episode JSON of that length, then the M4A bytes. The share contains no listening progress or workout history.

When replacing a recording, keep its script, transcript, cues, duration, voice label, byte count and checksum together. Give materially different audio a new episode ID. Review real playback and test the file in Earward before distributing it.
