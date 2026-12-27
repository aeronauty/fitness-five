#!/usr/bin/env python3
"""Verify the bundled shelf, optionally writing standalone Earward v1 packages."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import uuid

ROOT = Path(__file__).resolve().parents[1]
AUDIO = ROOT / "ios/Fitness/Earward"


def verify(episode):
    audio = episode["audio"]
    voice = episode["voice"]
    assert Path(audio).name == audio and audio.endswith(".m4a")
    assert episode["format"] == 1 and uuid.UUID(episode["id"])
    assert voice["shareable"] is True and "narrator" not in voice["ids"] and voice["ids"]
    assert voice["label"].startswith("AI voice")
    text = (ROOT / "earward/scripts" / (Path(audio).stem + ".txt")).read_text().strip()
    assert text == episode["transcript"]
    assert len(text.split("\n\n")) == len(episode["cues"])
    assert episode["cues"] == sorted(set(episode["cues"]))
    assert episode["cues"][0] == 0 and episode["cues"][-1] < episode["seconds"]
    data = (AUDIO / audio).read_bytes()
    assert len(data) == episode["audioBytes"] and len(data) <= 300 << 20
    assert hashlib.sha256(data).hexdigest() == episode["audioSHA256"]
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, help="directory for .earward files")
    args = parser.parse_args()
    if not __debug__:
        raise SystemExit("Run without -O to keep integrity checks enabled")
    feed = json.loads((AUDIO / "feed.json").read_text())
    assert feed["format"] == 1 and feed["title"].strip()
    items = feed["episodes"]
    assert len({item["id"] for item in items}) == len(items) == 3
    for item in items:
        data = verify(item)
        header = json.dumps(item, ensure_ascii=False, separators=(",", ":")).encode()
        assert len(header) <= 1 << 20
        if args.out:
            args.out.mkdir(exist_ok=True, parents=True)
            out = args.out / (Path(item["audio"]).stem + ".earward")
            out.write_bytes(b"EARWARD1\n" + struct.pack(">Q", len(header)) + header + data)
        print(f"{item['title']} · {item['seconds']}s · {item['voice']['label']}")


if __name__ == "__main__":
    main()
