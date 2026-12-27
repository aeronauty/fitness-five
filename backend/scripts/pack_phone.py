"""Pack the offline workout library. No database or external downloads are needed."""
import argparse
import json
import sys
from dataclasses import asdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
from fitness import content, rules  # noqa: E402


def pack():
    exercises = {}
    for path in sorted((content.ROOT / "exercises").glob("*.json")):
        exercise = json.loads(path.read_text())
        if path.stem.startswith("test_"):
            # Only the movement demonstration is used here. The app supplies its own
            # protocol, personal comparison and evidence in CheckIns.swift.
            exercise = {k: v for k, v in exercise.items() if k in {"id", "name", "animation"}}
            exercise["cues"] = []
        exercises[path.stem] = exercise
    segments = {}
    for path in sorted((content.ROOT / "segments").glob("*.json")):
        segment = json.loads(path.read_text())
        for item in segment["items"]:
            assert item["exercise"] in exercises
            if "reps" in item:
                item["reps"] = str(item["reps"])
        segments[path.stem] = segment
    return {
        "plans": {kit: [asdict(rules.with_kit(p, kit)) for p in rules.PLANS.values()] for kit in rules.KITS},
        "segments": segments, "exercises": exercises, "swap": content.SWAP,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    target = ROOT / "ios/Fitness/Training.json"
    data = json.dumps(pack(), indent=2, ensure_ascii=False) + "\n"
    if args.check:
        if not target.is_file() or target.read_text() != data:
            sys.exit("Training.json is stale. Run python3 backend/scripts/pack_phone.py")
    else:
        target.write_text(data)
