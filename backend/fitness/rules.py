"""Deterministic programming rules and the daily recommender.

These functions accept plain data. Callers supply history and dates.
"""
from dataclasses import dataclass, replace
from datetime import date, timedelta
from statistics import median

BLOCK_ORDER = ("warm-up", "power", "strength", "conditioning", "cool-down")
HARD_SHARE_MAX = 0.20          # rule 4: 80/20 easy/hard by time
RUN_GROWTH = 1.10              # rule 6: weekly running volume +10% at most
RUN_FLOOR_KM = 12.0            # shortcut: enough for one long run in a first week or after a break; tune to taste
EASY_PACE_MIN_PER_KM = 6.5     # shortcut: fixed pace to turn long-run minutes into km; learn it from logs later
GATED_KINDS = ("zone2", "mobility_30", "rest")  # rule 8: what a flagged day may do
LIFTS = ("power_strength_a", "power_strength_b", "strength_c")
BASELINE_DAYS, BASELINE_READINGS = 28, 7  # median of the last 7 unflagged readings within 28 days
MAX_TRAINING_STREAK = 6        # react: a rest day after six days of training
INTERVAL_HARD_MIN = 25
SET_MIN = 2.5                  # shortcut: minutes per working set, rest included; learn it from logs later
LONG_RUN_MIN = 75


@dataclass(frozen=True)
class Logged:
    """One completed session, in the units the quotas use."""
    day: date
    kind: str
    strength_sets: int = 0
    ground_contacts: int = 0
    easy_min: float = 0
    hard_min: float = 0
    mobility_min: float = 0
    stretch_min: float = 0
    run_km: float = 0
    heavy_lower: bool = False
    deload: bool = False


@dataclass(frozen=True)
class Recovery:
    day: date
    resting_hr: float | None = None
    hrv_ms: float | None = None
    sleep_h: float | None = None


@dataclass(frozen=True)
class Quotas:
    strength_sessions: int = 3
    ground_contacts: int = 100
    easy_min: float = 120
    hard_sessions: int = 1
    mobility_days: int = 5
    mobility_day_min: float = 10
    mobility_long_min: float = 30
    stretch_min: float = 5


@dataclass(frozen=True)
class Block:
    name: str
    modality: str
    amount: float
    unit: str
    detail: str = ""
    segment: str = ""  # its design in content/segments/<segment>.json, if one exists


@dataclass(frozen=True)
class Plan:
    kind: str
    title: str
    minutes: float
    blocks: tuple[Block, ...]
    heavy_lower: bool = False
    deload: bool = False


def make_plan(kind, title, minutes, blocks, heavy_lower=False) -> Plan:
    """Rule 1: blocks always run warm-up, power, strength, conditioning, cool-down."""
    return Plan(kind, title, minutes, tuple(sorted(blocks, key=lambda b: BLOCK_ORDER.index(b.name))), heavy_lower)


WARM_UP = Block("warm-up", "mobility", 10, "min", "dynamic mobility", "warm_up")
COOL_DOWN = Block("cool-down", "stretch", 5, "min", "static stretch", "cool_down")

PLANS = {p.kind: p for p in (
    make_plan("power_strength_a", "Power + strength A", 65, [
        WARM_UP, Block("power", "power", 50, "contacts", "box jumps, broad jumps", "power_a"),
        Block("strength", "strength", 15, "sets", "A: squat, bench press, row", "strength_a"), COOL_DOWN], heavy_lower=True),
    make_plan("power_strength_b", "Power + strength B", 60, [
        WARM_UP, Block("power", "power", 50, "contacts", "med-ball throws, pogo hops", "power_b"),
        Block("strength", "strength", 15, "sets", "B: overhead press, pull-up, Romanian deadlift (light)", "strength_b"), COOL_DOWN]),
    make_plan("strength_c", "Strength C", 55, [
        WARM_UP, Block("strength", "strength", 15, "sets", "C: deadlift, incline press, split squat", "strength_c"), COOL_DOWN],
        heavy_lower=True),
    # Cardio defaults to ride or row; for_running() offers the run only when the 10% cap has room for it.
    # The 30 min flow doubles as the warm-up, so the week's long mobility session needs no day of its own.
    make_plan("zone2", "Zone 2 + mobility", 80, [
        Block("warm-up", "mobility", 30, "min", "mobility flow", "mobility_flow"),
        Block("conditioning", "cardio_easy", 45, "min", "Zone 2 ride or row", "zone2"), COOL_DOWN]),
    # Core sits in the strength slot because rule 1 puts strength before conditioning.
    make_plan("intervals", "Intervals + core", 50, [
        WARM_UP, Block("strength", "strength", 10, "min", "core circuit", "core"),
        Block("conditioning", "cardio_hard", INTERVAL_HARD_MIN, "min", "5 x 3 min hard, 2 min easy", "intervals"), COOL_DOWN]),
    make_plan("mobility_30", "30 min mobility", 35, [
        Block("warm-up", "mobility", 30, "min", "mobility flow", "mobility_flow"), COOL_DOWN]),
    make_plan("long_run", "Long easy ride or row", 90, [
        WARM_UP, Block("conditioning", "cardio_easy", LONG_RUN_MIN, "min", "long ride or row, Zone 2", "long_easy"), COOL_DOWN]),
    make_plan("rest", "Rest", 0, []),
)}
KINDS = tuple(PLANS)

# The lifts named in strength blocks, by their id in the exercise library, for logging sets and progression.
LIFT_IDS = {
    "squat": "Barbell_Squat", "bench press": "Barbell_Bench_Press_-_Medium_Grip", "row": "Bent_Over_Barbell_Row",
    "overhead press": "Standing_Military_Press", "pull-up": "Pullups",
    "Romanian deadlift (light)": "Romanian_Deadlift", "deadlift": "Barbell_Deadlift",
    "incline press": "Barbell_Incline_Bench_Press_-_Medium_Grip", "split squat": "Split_Squat_with_Dumbbells",
    # Away from home: each swap has its own id, so its progression is tracked apart from the barbell lift's.
    "goblet squat": "Goblet_Squat", "dumbbell bench press": "Dumbbell_Bench_Press",
    "one-arm dumbbell row": "One-Arm_Dumbbell_Row", "dumbbell shoulder press": "Dumbbell_Shoulder_Press",
    "dumbbell pullover": "Bent-Arm_Dumbbell_Pullover", "single-leg Romanian deadlift": "Kettlebell_One-Legged_Deadlift",
    "dumbbell Romanian deadlift": "Stiff-Legged_Dumbbell_Deadlift", "incline dumbbell press": "Incline_Dumbbell_Press",
    "single-leg squat to a chair": "Single-Leg_High_Box_Squat", "push-up": "Pushups", "inverted row": "Inverted_Row",
    "pike push-up": "Handstand_Push-Ups", "single-leg glute bridge": "Single_Leg_Glute_Bridge",
    "decline push-up": "Decline_Push-Up", "walking lunge": "Bodyweight_Walking_Lunge",
}

# ---- kit (S25) -------------------------------------------------------------

KITS = ("home", "dumbbells", "bodyweight")
# What a block becomes away from the home set-up: (kit, segment) -> (segment, detail, or None to keep it).
# Only the exercises change; every amount, and so every rule and quota, stays as it is.
AWAY = {
    ("dumbbells", "strength_a"): ("strength_a_dumbbells", "A: goblet squat, dumbbell bench press, one-arm dumbbell row"),
    ("dumbbells", "strength_b"): ("strength_b_dumbbells",
                                  "B: dumbbell shoulder press, dumbbell pullover, single-leg Romanian deadlift"),
    ("dumbbells", "strength_c"): ("strength_c_dumbbells",
                                  "C: dumbbell Romanian deadlift, incline dumbbell press, split squat"),
    ("bodyweight", "strength_a"): ("strength_a_bodyweight", "A: single-leg squat to a chair, push-up, inverted row"),
    ("bodyweight", "strength_b"): ("strength_b_bodyweight", "B: pike push-up, inverted row, single-leg glute bridge"),
    ("bodyweight", "strength_c"): ("strength_c_bodyweight",
                                   "C: single-leg Romanian deadlift, decline push-up, walking lunge"),
    **{(k, "power_a"): ("power_a_travel", "squat jumps, broad jumps") for k in ("dumbbells", "bodyweight")},
    **{(k, "power_b"): ("power_b_travel", "pogo hops, explosive push-ups") for k in ("dumbbells", "bodyweight")},
    **{(k, "core"): ("core_travel", None) for k in ("dumbbells", "bodyweight")},
    ("bodyweight", "warm_up"): ("warm_up_bodyweight", None),
}


def with_kit(plan: Plan, kit: str = "home") -> Plan:
    """The plan with each block's exercises swapped for ones the kit allows (AWAY); amounts unchanged."""
    def swapped(b):
        seg, detail = AWAY.get((kit, b.segment), (b.segment, None))
        return replace(b, segment=seg, detail=detail or b.detail)
    return plan if kit == "home" else replace(plan, blocks=tuple(swapped(b) for b in plan.blocks))


def lifts_in(plan: Plan) -> list[tuple[str, str, int]]:
    """(name, exercise id, sets) for each lift in the plan's strength block, sets shared out evenly."""
    b = next((b for b in plan.blocks if b.unit == "sets"), None)
    if b is None:
        return []
    names = b.detail.partition(": ")[2].split(", ")
    per, extra = divmod(int(b.amount), len(names))
    return [(n, LIFT_IDS[n], per + (i < extra)) for i, n in enumerate(names)]

# Which weekly quotas each kind moves forward, for scoring.
FILLS = {
    "power_strength_a": ("power", "strength", "mobility"),
    "power_strength_b": ("power", "strength", "mobility"),
    "strength_c": ("strength", "mobility"),
    "zone2": ("cardio_easy", "mobility", "mobility_long"),
    "intervals": ("cardio_hard", "mobility"),
    "mobility_30": ("mobility", "mobility_long"),
    "long_run": ("cardio_easy", "mobility"),
    "rest": (),
}
REST_SCORE = 0.25

# Default prescribe template, Monday = 0. It meets the default quotas on paper (test_template_meets_quotas):
# 100 contacts, 45 + 75 min easy, one interval session, three lifts, the long mobility flow on Tuesday.
# Six sessions and a rest day.
TEMPLATE = {0: "power_strength_a", 1: "zone2", 2: "power_strength_b", 3: "rest",
            4: "intervals", 5: "strength_c", 6: "long_run"}


def week_start(day: date) -> date:
    return day - timedelta(days=day.weekday())


def on(history, day):
    return [s for s in history if s.day == day]


# ---- weekly quotas -------------------------------------------------------

def week_status(history: list[Logged], day: date, q: Quotas) -> dict[str, dict]:
    """Progress against each quota for the Monday-to-Sunday week containing `day`, up to and including it."""
    wk = [s for s in history if week_start(day) <= s.day <= day]
    sessions = [s for s in wk if s.kind != "rest"]
    mob_by_day: dict[date, float] = {}
    for s in wk:
        mob_by_day[s.day] = mob_by_day.get(s.day, 0) + s.mobility_min

    def entry(done, target, unit):
        return {"done": done, "target": target, "unit": unit}

    return {
        "strength": entry(sum(s.strength_sets > 0 for s in wk), q.strength_sessions, "sessions"),
        "power": entry(sum(s.ground_contacts for s in wk), q.ground_contacts, "contacts"),
        "cardio_easy": entry(sum(s.easy_min for s in wk), q.easy_min, "min"),
        "cardio_hard": entry(sum(s.hard_min > 0 for s in wk), q.hard_sessions, "sessions"),
        "mobility": entry(sum(m >= q.mobility_day_min for m in mob_by_day.values()), q.mobility_days, "days"),
        "mobility_long": entry(int(any(s.mobility_min >= q.mobility_long_min for s in wk)), 1, "sessions"),
        "stretch": entry(sum(s.stretch_min >= q.stretch_min for s in sessions), len(sessions), "sessions"),
    }


def remaining(status) -> dict[str, float]:
    """Fraction of each quota still to do, 0 to 1."""
    return {k: max(0.0, 1 - v["done"] / v["target"]) if v["target"] else 0.0 for k, v in status.items()}


# ---- recovery and deload (rules 7 and 8) ---------------------------------

RECOVERY_TESTS = (  # metric, unit, is it bad against the baseline, message
    ("resting_hr", lambda v, m: v > m + 5, "resting HR {v:.0f} bpm, more than 5 above your baseline of {m:.0f}"),
    ("hrv_ms", lambda v, m: v < 0.85 * m, "HRV {v:.0f} ms, more than 15% below your baseline of {m:.0f}"),
)


def baseline(recovery: list[Recovery], day: date, metric: str, bad) -> float | None:
    """Median of the last 7 unflagged readings in the 28 days before `day`; None with fewer than 3.

    Flagged readings stay out, so a sustained rise (illness) can't become its own baseline."""
    clean: list[Recovery] = []
    readings = sorted((r for r in recovery if day - timedelta(days=2 * BASELINE_DAYS) <= r.day < day
                       and getattr(r, metric) is not None), key=lambda r: r.day)
    for r in readings:  # shortcut: readings over 56 days old count as clean; fine unless a rise lasts two months
        base = [getattr(x, metric) for x in clean if x.day >= r.day - timedelta(days=BASELINE_DAYS)][-BASELINE_READINGS:]
        if len(base) < 3 or not bad(getattr(r, metric), median(base)):
            clean.append(r)
    base = [getattr(x, metric) for x in clean if x.day >= day - timedelta(days=BASELINE_DAYS)][-BASELINE_READINGS:]
    return median(base) if len(base) >= 3 else None


def recovery_flags(recovery: list[Recovery], day: date, carry: bool = True) -> list[str]:
    """Rule 8. With no reading today, yesterday's flags carry over: a missed sync is not a clean bill of health."""
    today = next((r for r in recovery if r.day == day), None)
    if today is None:
        if not carry:
            return []
        y = recovery_flags(recovery, day - timedelta(days=1), carry=False)
        return [f"no reading today; yesterday's {f}" for f in y]
    flags = []
    for metric, bad, msg in RECOVERY_TESTS:
        v, m = getattr(today, metric), baseline(recovery, day, metric, bad)
        if v is not None and m is not None and bad(v, m):
            flags.append(msg.format(v=v, m=m))
    if today.sleep_h is not None and today.sleep_h < 6:
        flags.append(f"{today.sleep_h:.1f} h sleep, under 6 h")
    return flags


def recovery_note(recovery: list[Recovery], day: date) -> str | None:
    """Says when the recovery check had nothing to go on, so no data never looks like good data."""
    if any(r.day == day for r in recovery):
        return None
    return "No resting HR, HRV or sleep for today yet, so the recovery check was skipped."


def deload_start(history: list[Logged], day: date) -> date | None:
    """First day of a deload still running on `day`. Deload sessions under 7 days apart are one deload."""
    days = sorted({s.day for s in history if s.deload and s.day < day}, reverse=True)
    if not days or (day - days[0]).days >= 7:
        return None
    start = days[0]
    for d in days[1:]:
        if (start - d).days >= 7:
            break
        start = d
    return start if (day - start).days < 7 else None


def training_week(history: list[Logged], day: date) -> int:
    """Training week number of `day`: 1 + weeks of 2+ sessions since the last deload or empty week."""
    if not history:
        return 1
    first, n, w = week_start(min(s.day for s in history)), 0, week_start(day) - timedelta(days=7)
    while w >= first:
        wk = [s for s in history if w <= s.day < w + timedelta(days=7) and s.kind != "rest"]
        if not wk or any(s.deload for s in wk):
            break
        n += len(wk) >= 2
        w -= timedelta(days=7)
    return n + 1


def deload_reason(history: list[Logged], recovery: list[Recovery], day: date) -> str | None:
    """Rule 7: deload in training week 4-6, forced at 6, earlier if flags persist 3+ days. Lasts 7 days."""
    if deload_start(history, day):
        return "deload week already under way"
    if all(recovery_flags(recovery, day - timedelta(days=i)) for i in range(3)):
        return "recovery flags three days running"
    week_no = training_week(history, day)
    if week_no >= 6:
        return f"training week {week_no} since your last deload"
    if week_no >= 4 and any(recovery_flags(recovery, day - timedelta(days=i)) for i in range(1, 8)):
        return f"training week {week_no} with recovery flags in the last 7 days"
    return None


def deloaded(plan: Plan) -> Plan:
    """Half the sets and contacts, rounded down to whole ones; the session is shorter by the sets dropped."""
    blocks = tuple(replace(b, amount=float(b.amount // 2)) if b.modality in ("power", "strength") else b
                   for b in plan.blocks)
    saved = sum(a.amount - b.amount for a, b in zip(plan.blocks, blocks) if b.unit == "sets")
    return replace(plan, deload=True, blocks=blocks, minutes=plan.minutes - saved * SET_MIN)


def deload_quotas(q: Quotas) -> Quotas:
    """A deload halves contacts per session, so the week's contact target halves too, and it bans hard cardio,
    so that target is nought; sessions stay."""
    return replace(q, ground_contacts=q.ground_contacts // 2, hard_sessions=0)


# ---- running volume (rule 6) ---------------------------------------------

def run_km_left(history: list[Logged], day: date) -> float:
    ws = week_start(day)
    last = sum(s.run_km for s in history if ws - timedelta(days=7) <= s.day < ws)
    this = sum(s.run_km for s in history if ws <= s.day <= day)
    return max(0.0, max(last * RUN_GROWTH, RUN_FLOOR_KM) - this)


def for_running(plan: Plan, km_left: float) -> Plan:
    """Rule 6 for easy cardio: offer a run only when its distance fits under the cap; otherwise ride or row."""
    cond = next((b for b in plan.blocks if b.modality == "cardio_easy"), None)
    if cond is None or cond.amount / EASY_PACE_MIN_PER_KM > km_left:
        return plan
    detail = "long run, Zone 2" if plan.kind == "long_run" else "Zone 2 run, ride or row"
    title = "Long easy run" if plan.kind == "long_run" else plan.title
    return replace(plan, title=title, blocks=tuple(replace(b, detail=detail) if b is cond else b for b in plan.blocks))


# ---- activity and heart rate ----------------------------------------------

ACTIVITIES = ("row", "ride", "run")
# Target heart rate as a share of maximum: Zone 2, and the last minute of a hard interval (the segments say so).
HR_ZONES = {"cardio_easy": (0.60, 0.70), "cardio_hard": (0.90, 0.95)}


def cardio_km(plan: Plan) -> float:
    """Distance the plan's cardio would cover as a run.
    shortcut: easy pace for hard minutes too, so intervals count a little short; learn paces from logs later."""
    return sum(b.amount for b in plan.blocks if b.modality.startswith("cardio")) / EASY_PACE_MIN_PER_KM


def with_activity(plan: Plan, activity: str | None) -> Plan:
    """Name one activity in the cardio blocks, as chosen for the day: "Zone 2 run" rather than "run, ride or row"."""
    if activity is None or not any(b.modality.startswith("cardio") for b in plan.blocks):
        return plan
    def named(b):
        if b.modality == "cardio_easy":
            return replace(b, detail=f"long {activity}, Zone 2" if plan.kind == "long_run" else f"Zone 2 {activity}")
        if b.modality == "cardio_hard":
            return replace(b, detail=f"{b.detail}, {activity}")
        return b
    title = f"Long easy {activity}" if plan.kind == "long_run" else plan.title
    return replace(plan, title=title, blocks=tuple(named(b) for b in plan.blocks))


def activity_violation(plan: Plan, activity: str | None, km_left: float) -> str | None:
    """Rule 6 for a chosen run: it must fit under the week's running cap like any other run."""
    if activity == "run" and (km := cardio_km(plan)) > km_left:
        return f"a {km:.1f} km run is over the {km_left:.1f} km left this week under the 10% rule; ride or row"
    return None


def zone_bpm(modality: str, max_hr: float | None) -> dict | None:
    """The heart-rate band for a modality, in bpm, from `max_hr`; None without a band or a max."""
    zone = HR_ZONES.get(modality)
    return {"low": round(zone[0] * max_hr), "high": round(zone[1] * max_hr)} if zone and max_hr else None


def hr_targets(plan: Plan, max_hr: float | None) -> list[dict | None]:
    """Target heart rate for each block, in bpm, from `max_hr`; None where a block has no target."""
    return [zone_bpm(b.modality, max_hr) for b in plan.blocks]


# ---- hard rules ----------------------------------------------------------

# What sore legs rule out (S9): heavy lower body (A, C), jumps (A, B) and intervals.
SORE_LEGS_OUT = ("power_strength_a", "power_strength_b", "strength_c", "intervals")


def violations(kind: str, history: list[Logged], recovery: list[Recovery], day: date,
               flags: list[str] | None = None, deload: str | None = None, sore_legs: bool = False) -> list[str]:
    """Every hard rule `kind` would break on `day`. Empty means allowed."""
    flags = recovery_flags(recovery, day) if flags is None else flags
    out = []
    if sore_legs and kind in SORE_LEGS_OUT:
        out.append("legs marked sore today: no heavy lower body, jumps or intervals")
    yesterday = on(history, day - timedelta(days=1))
    if flags and kind not in GATED_KINDS:
        out.append("recovery flags today limit you to easy cardio, mobility or rest")
    if kind == "intervals":
        if any(s.heavy_lower for s in yesterday + on(history, day)):
            out.append("heavy lower-body lifting in the last 24 h")
        if any(s.hard_min > 0 for s in yesterday):
            out.append("hard cardio yesterday; never two hard days running")
        recent = [s for s in history if day - timedelta(days=6) <= s.day <= day]
        hard = sum(s.hard_min for s in recent) + INTERVAL_HARD_MIN
        total = hard + sum(s.easy_min for s in recent)
        if hard / total > HARD_SHARE_MAX:
            out.append(f"would put hard cardio at {hard / total:.0%} of the last 7 days, above 20%")
        if deload:
            out.append("no hard cardio in a deload")
    return out


def fit_lifts(plan: Plan, minutes: float) -> Plan | None:
    """Drop whole lifts from the end of the strength block, keeping at least the first; None if that won't fit."""
    b = next(b for b in plan.blocks if b.unit == "sets")
    head, _, names = b.detail.partition(": ")
    lifts = names.split(", ")
    per_lift = b.amount / len(lifts)
    keep = min(len(lifts), int((minutes - plan.minutes + b.amount * SET_MIN) // (per_lift * SET_MIN)))
    if keep < 1:
        return None
    amount = float(round(per_lift * keep))
    return replace(plan, minutes=plan.minutes - (b.amount - amount) * SET_MIN, blocks=tuple(
        replace(x, amount=amount, detail=f"{head}: {', '.join(lifts[:keep])}") if x is b else x
        for x in plan.blocks))


def fit(plan: Plan, minutes: float | None) -> Plan | None:
    """Shrink the flexible block to fit the time available, or None if it can't keep its minimum.

    Conditioning keeps 15 min; a mobility session keeps 10, the daily mobility quota, dropping its cool-down under
    15 min; a lift keeps its first lift."""
    if minutes is None or plan.minutes <= minutes:
        return plan
    if plan.kind in LIFTS:
        return fit_lifts(plan, minutes)
    flex = next((b for b in plan.blocks if b.name == "conditioning"
                 or (plan.kind == "mobility_30" and b.name == "warm-up")), None)
    if flex is None:
        return None
    fixed = plan.minutes - flex.amount
    if plan.kind == "mobility_30" and 10 <= minutes < fixed + 10:  # S6: the whole slot is mobility, no cool-down
        return replace(plan, title=f"{minutes:g} min mobility", minutes=minutes,
                       blocks=(replace(flex, amount=minutes),))
    if minutes - fixed < (15 if flex.name == "conditioning" else 10):
        return None
    amount = minutes - fixed
    detail = f"{int(amount // 5)} x 3 min hard, 2 min easy" if flex.modality == "cardio_hard" else flex.detail
    title = f"{amount:g} min mobility" if plan.kind == "mobility_30" else plan.title
    return replace(plan, title=title, minutes=minutes, blocks=tuple(
        replace(b, amount=amount, detail=detail) if b is flex else b for b in plan.blocks))


def plan_for(kind: str, deload: str | None, minutes: float | None, km_left: float = 0.0,
             kit: str = "home") -> Plan | None:
    plan = with_kit(PLANS[kind], kit)
    plan = fit(deloaded(plan) if deload else plan, minutes)
    return plan and for_running(plan, km_left)


# ---- recommender ---------------------------------------------------------

@dataclass(frozen=True)
class Recommendation:
    day: date
    mode: str
    choice: Plan
    alternative: Plan | None
    reasons: tuple[str, ...]
    flags: tuple[str, ...]
    deload: str | None
    run_km_left: float
    blocked: dict[str, list[str]]
    recovery_note: str | None = None
    kit: str = "home"
    sore_legs: bool = False


def gain(plan: Plan, quota: str, q: Quotas) -> float:
    """Share of a weekly quota one session of `plan` supplies: minutes and contacts by amount, the rest whole.

    Uses the plan as offered, so a deloaded or shortened session counts for what it is."""
    unit = {"cardio_easy": ("cardio_easy", q.easy_min), "power": ("power", q.ground_contacts)}.get(quota)
    if unit is None:
        return 1.0
    amount = sum(b.amount for b in plan.blocks if b.modality == unit[0])
    return amount / unit[1] if unit[1] else 0.0


def score(plan: Plan, rem: dict[str, float], history: list[Logged], day: date, q: Quotas = Quotas()) -> float:
    """How much of what's still owed this week `plan` would fill. Rest is a flat REST_SCORE."""
    kind = plan.kind
    if kind == "rest":
        return REST_SCORE
    fills = FILLS[kind]
    # Judgement call: no lifting two days running, nor twice in a day, so strength and power earn nothing then.
    if any(s.strength_sets > 0 for s in on(history, day - timedelta(days=1)) + on(history, day)):
        fills = tuple(f for f in fills if f not in ("strength", "power"))
    # Intervals grow more urgent as the week runs out (Mon x1, Sun x3), so 80/20 windows don't skip a week.
    total = sum(min(rem[f], gain(plan, f, q)) * (1 + day.weekday() / 3 if f == "cardio_hard" else 1) for f in fills)
    if kind in LIFTS:  # rotate A, B and C: each repeat this week costs a quarter
        total -= 0.25 * sum(s.kind == kind for s in history if week_start(day) <= s.day < day)
    return total


# ---- mood (prescribe mode) ------------------------------------------------

MOODS = ("strength", "power", "cardio_easy", "cardio_hard", "mobility", "rest")
MOOD_NAMES = {"strength": "lifting", "power": "something explosive", "cardio_easy": "easy cardio",
              "cardio_hard": "hard cardio", "mobility": "mobility", "rest": "a rest"}
MOOD_WEIGHT = 1.0  # one wanted modality outweighs any single quota's pull, so the mood leads


def mood_fills(kind: str) -> set[str]:
    """The moods a session is for. Every session's warm-up fills the daily mobility quota, so only a session
    with the long mobility flow counts as mobility."""
    fills = set(FILLS[kind]) - {"mobility", "mobility_long"}
    return fills | ({"mobility"} if "mobility_long" in FILLS[kind] else set()) | ({"rest"} if kind == "rest" else set())


def mood_summary(mood: dict) -> str:
    """One plain sentence of what was understood, built from the parsed fields, never the user's words."""
    parts = []
    if mood.get("want"):
        parts.append("in the mood for " + " or ".join(MOOD_NAMES[m] for m in mood["want"]))
    if mood.get("avoid"):
        parts.append("not " + " or ".join(MOOD_NAMES[m] for m in mood["avoid"]))
    if mood.get("intensity"):
        parts.append(f"keeping it {mood['intensity']}")
    if mood.get("sore_legs"):
        parts.append("sparing sore legs")
    if mood.get("minutes"):
        parts.append(f"{mood['minutes']} min")
    if mood.get("activity"):
        parts.append(f"{mood['activity']} for cardio")
    return ("You're " + ", ".join(parts)) if parts else "Nothing to go on"


def mood_pick(ranked: list[str], plans: dict[str, Plan], mood: dict, base) -> tuple[str | None, str]:
    """The allowed session that best fits the mood, then the week's quotas: wanted moods add MOOD_WEIGHT
    each, avoided ones rule a session out, "easy" rules out lifting, jumps and hard cardio, "hard" wants them.
    Sore legs rule out jumps, heavy lower-body lifts and intervals.
    Returns (kind or None if nothing fits, reason)."""
    want, avoid = set(mood.get("want") or []), set(mood.get("avoid") or [])
    if mood.get("intensity") == "easy":
        avoid |= {"cardio_hard", "power", "strength"}
    elif mood.get("intensity") == "hard":
        want |= {"cardio_hard", "power"} - avoid
    fits = [k for k in ranked if not (mood_fills(k) & avoid)
            and not (mood.get("sore_legs") and (PLANS[k].heavy_lower or k == "intervals" or "power" in FILLS[k]))]
    if not fits:
        return None, "Nothing allowed today fits that mood, so this is the engine's pick"
    best = max(fits, key=lambda k: (MOOD_WEIGHT * len(mood_fills(k) & want) + base(k), -ranked.index(k)))
    if want and not (mood_fills(best) & want):
        return best, f"Nothing allowed today gives you {' or '.join(MOOD_NAMES[m] for m in sorted(want))}; " \
                     f"{PLANS[best].title} is the closest"
    return best, f"{mood_summary(mood)}: {PLANS[best].title} fits best"


def recommend(day: date, history: list[Logged], recovery: list[Recovery], quotas: Quotas = Quotas(),
              mode: str = "react", minutes: float | None = None, mood: dict | None = None, kit: str = "home",
              sore_legs: bool = False) -> Recommendation:
    """React: the week's data decides. Prescribe: your mood leads, if you've given one; otherwise the
    weekly template. The hard rules apply either way. `minutes` is the slot; `kit` swaps exercises (S25);
    `sore_legs` rules out SORE_LEGS_OUT (S9)."""
    flags = recovery_flags(recovery, day)
    deload = deload_reason(history, recovery, day)
    status = week_status(history, day, deload_quotas(quotas) if deload else quotas)
    rem = remaining(status)
    km_left = run_km_left(history, day)
    trained_today = any(s.kind != "rest" for s in on(history, day))

    allowed: dict[str, Plan] = {}
    blocked: dict[str, list[str]] = {}
    for kind in KINDS:
        v = violations(kind, history, recovery, day, flags, deload, sore_legs)
        plan = plan_for(kind, deload, minutes, km_left, kit)
        if plan is None:
            v.append(f"doesn't fit in {minutes:.0f} min")
        if trained_today and kind not in ("rest", "mobility_30"):
            v.append("already trained today")
        if v:
            blocked[kind] = v
        else:
            allowed[kind] = plan
    q = deload_quotas(quotas) if deload else quotas
    # S6: a slot given means a session wanted, so rest only wins when nothing else fits it (or you've trained).
    ranked = sorted(allowed, key=lambda k: (minutes is not None and not trained_today and k == "rest",
                                            -score(allowed[k], rem, history, day, q)))  # stable: ties keep KINDS order

    reasons = []
    lifted_yesterday = any(s.strength_sets > 0 for s in on(history, day - timedelta(days=1)))
    if trained_today:
        reasons.append("You've already trained today; anything more is optional")
    if mode == "prescribe" and mood and ranked:
        picked, why = mood_pick(ranked, allowed, mood, lambda k: score(allowed[k], rem, history, day, q))
        choice = picked or ranked[0]
        reasons.append(why)
    elif mode == "prescribe":
        want = TEMPLATE[day.weekday()]
        if want in allowed:
            choice = want
            reasons.append(f"{PLANS[want].title} is today's slot in your weekly template")
        else:
            # Don't stack lifts: skip them if yesterday was a lift or tomorrow's slot is one.
            stack = lifted_yesterday or TEMPLATE[(day.weekday() + 1) % 7] in LIFTS
            choice = next((k for k in ranked if not (stack and k in LIFTS)), ranked[0])
            reasons.append(f"Template says {PLANS[want].title}, but: {'; '.join(blocked[want])}")
    elif all(any(s.kind != "rest" for s in on(history, day - timedelta(days=i)))
             for i in range(1, MAX_TRAINING_STREAK + 1)):
        choice = "rest"
        reasons.append(f"{MAX_TRAINING_STREAK} days of training in a row; today is a rest day")
    else:
        choice = ranked[0]
        if lifted_yesterday and choice not in LIFTS:
            reasons.append("Not lifting: you lifted yesterday")
    alt = next((k for k in ranked if k != choice), None)

    names = {"strength": "strength", "power": "power", "cardio_easy": "Zone 2", "cardio_hard": "intervals",
             "mobility": "mobility days", "mobility_long": "long mobility session"}
    for f in FILLS[choice]:
        s = status[f]
        if rem[f] > 0:
            reasons.append(f"{names[f]}: {s['done']:g} of {s['target']:g} {s['unit']} done this week")
    if flags:
        reasons.append("Recovery: " + "; ".join(flags))
    if deload:
        reasons.append(f"Deload: {deload}; lifting and jumping volume halved")
    if sore_legs:  # say what changed, against the same day with fresh legs
        was = recommend(day, history, recovery, quotas, mode, minutes, mood, kit).choice
        reasons.insert(0, f"Sore legs: {was.title} swapped for {PLANS[choice].title}; no heavy lower body, jumps or "
                          "intervals today" if was.kind != choice else
                          f"Sore legs: {was.title} stands; it has no heavy lower body, jumps or intervals")
    return Recommendation(day, mode, allowed[choice], allowed.get(alt), tuple(reasons), tuple(flags), deload,
                          km_left, blocked, recovery_note(recovery, day), kit, sore_legs)


# ---- nudges --------------------------------------------------------------

# Field on Logged, days without it before saying so, what to call it. The weekly quotas ask for each inside
# 7 days, so 10 is a missed week with slack; hard cardio gets 14 because a deload week bans it.
STALE = (
    ("ground_contacts", 10, "anything explosive"),
    ("strength_sets", 10, "any strength work"),
    ("hard_min", 14, "any hard cardio"),
    ("easy_min", 10, "any easy cardio"),
    ("mobility_min", 7, "any mobility work"),
)


def stale(history: list[Logged], day: date) -> list[str]:
    """What hasn't been trained for longer than its limit, longest gap first. Nothing with no history.

    A modality never logged counts from the first session logged, so a new log isn't nagged in week one.
    It only tells: the weekly quotas already steer the recommender towards what's owed."""
    past = [s for s in history if s.day <= day]
    if not past:
        return []
    first, gaps = min(s.day for s in past), []
    for field, limit, name in STALE:
        gap = (day - max((s.day for s in past if getattr(s, field) > 0), default=first)).days
        if gap > limit:
            gaps.append((gap, f"You've not done {name} in {gap} days"))
    return [msg for _, msg in sorted(gaps, key=lambda g: -g[0])]


# ---- lift progression (rule 5) -------------------------------------------

def e1rm(load_kg: float, reps: int) -> float:
    """Epley estimate of one-rep max."""
    return load_kg * (1 + reps / 30) if reps > 1 else load_kg


def next_load(sets: list[tuple[int, float]], rep_low: int = 6, rep_high: int = 10,
              step_kg: float = 2.5) -> tuple[float, int]:
    """Double progression: add load once every set hits the top of the range, else chase one more rep.

    `sets` is [(reps, load_kg), ...] from the last session. Returns (load_kg, target_reps)."""
    load = min(l for _, l in sets)
    if all(r >= rep_high for r, _ in sets):
        return load + step_kg, rep_low
    return load, min(rep_high, min(r for r, _ in sets) + 1)
