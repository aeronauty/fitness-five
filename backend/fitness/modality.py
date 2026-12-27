"""Map a free-exercise-db entry to modality tags, flagging anything not clear-cut."""
import re

MODALITIES = ("cardio_easy", "cardio_hard", "strength", "power", "mobility", "stretch")
LOWER_BODY = {"quadriceps", "hamstrings", "glutes", "calves", "adductors", "abductors"}

# Stretching entries that are moved through rather than held, so they belong in a warm-up.
DYNAMIC = re.compile(r"circles|swing|leg raises|inchworm|groiners|crossover reverse lunge|iron crosses|"
                     r"dynamic|round the world|elbows back|smr")
EXPLOSIVE = re.compile(r"jump|sprint|swing|slam|snatch|jerk|throw|toss|\bclean\b(?! grip)")


def classify(ex: dict) -> tuple[set[str], str | None]:
    """Return (tags, review_reason). review_reason is None when the tagging is confident."""
    cat, name = ex["category"], ex["name"].lower()
    if cat in ("strength", "powerlifting"):
        if EXPLOSIVE.search(name):
            return {"strength"}, "explosive lift in the strength category: may be power"
        return {"strength"}, None
    if cat in ("plyometrics", "olympic weightlifting"):
        return {"power"}, None
    if cat == "strongman":
        return {"strength"}, "strongman: may be conditioning"
    if cat == "stretching":
        if name == "frog hops":
            return {"mobility"}, "hopping drill filed under stretching: may be power"
        return ({"mobility"} if DYNAMIC.search(name) else {"stretch"}), None
    if cat == "cardio":
        if "sprint" in name:
            return {"cardio_hard"}, None
        if "walking" in name:
            return {"cardio_easy"}, None
        if name in ("rope jumping", "skating"):
            return {"cardio_easy", "cardio_hard"}, "intensity depends on how it's done"
        # Intensity is a property of the session, not the machine.
        return {"cardio_easy", "cardio_hard"}, None
    return set(), f"unknown category {cat!r}"


def is_lower_body(ex: dict) -> bool:
    return bool(LOWER_BODY & set(ex["primaryMuscles"]))
