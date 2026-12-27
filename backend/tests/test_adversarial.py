"""Regression cases for training load, scheduling and recovery."""
from datetime import timedelta

import pytest

from fitness.rules import (EASY_PACE_MIN_PER_KM, GATED_KINDS, LONG_RUN_MIN, Logged, Quotas, deload_reason,
                           plan_for, recommend, recovery_flags, violations, week_start, week_status)
from test_rules import MON, SAT, SUN, TUE, WED, baseline, base_week, d, lift, steady, z2

LIFTS = ("power_strength_a", "power_strength_b", "strength_c")


def as_logged(plan, day, runner=True):
    """Log a plan exactly as prescribed, the way the iOS app's SessionLog(plan:) does."""
    kw = dict(strength_sets=0, ground_contacts=0, easy_min=0.0, hard_min=0.0, mobility_min=0.0, stretch_min=0.0)
    field = {"power": "ground_contacts", "cardio_easy": "easy_min", "cardio_hard": "hard_min",
             "mobility": "mobility_min", "stretch": "stretch_min"}
    for b in plan.blocks:
        if b.modality == "strength":
            if b.unit == "sets":
                kw["strength_sets"] += int(b.amount)
        else:
            kw[field[b.modality]] += b.amount
    km = kw["easy_min"] / EASY_PACE_MIN_PER_KM if runner else 0.0
    return Logged(day, plan.kind, run_km=km, heavy_lower=plan.heavy_lower, deload=plan.deload, **kw)


def simulate(mode, weeks, runner=True, start=MON):
    """Follow the recommendation every day with steady recovery. Returns (history, list of daily choices)."""
    hist, picks = [], []
    for i in range(7 * weeks):
        day = start + timedelta(days=i)
        r = recommend(day, hist, [], mode=mode)
        hist.append(as_logged(r.choice, day, runner))
        picks.append((day, r.choice.kind, r.deload))
    return hist, picks


def unmet(hist, sunday):
    s = week_status(hist, sunday, Quotas())
    return {k: f"{v['done']:g}/{v['target']:g}" for k, v in s.items() if v["done"] < v["target"]}


# ---- prescribe mode --------------------------------------------------------

@pytest.mark.parametrize("quota", ["power", "cardio_easy", "cardio_hard"])
def test_prescribe_template_meets_quotas_in_a_settled_week(quota):
    hist, _ = simulate("prescribe", 3)
    assert quota not in unmet(hist, d(SUN, 14))


def test_prescribe_template_ever_reaches_the_long_run():
    _, picks = simulate("prescribe", 4)
    assert any(k == "long_run" for _, k, _ in picks)


# ---- react mode ------------------------------------------------------------

def test_react_takes_at_least_one_rest_day_a_week():
    _, picks = simulate("react", 4)
    for w in range(4):
        assert any(k == "rest" for day, k, _ in picks[7 * w:7 * w + 7]), f"week {w + 1}"


def test_react_rotates_strength_sessions():
    _, picks = simulate("react", 4)
    assert {"power_strength_b", "strength_c"} & {k for _, k, _ in picks}


def test_react_meets_hard_cardio_quota_every_week():
    hist, _ = simulate("react", 5)
    for w in range(1, 5):  # week 1 has no easy base, so skip it
        assert "cardio_hard" not in unmet(hist, d(SUN, 7 * w)), f"week {w + 1}"


def test_deload_week_does_not_add_lifting_sessions():
    _, picks = simulate("react", 6)
    deload_lifts = [k for _, k, dl in picks if dl and k in LIFTS]
    assert deload_lifts and len(deload_lifts) <= 3


# ---- two sessions in a day ---------------------------------------------------

def test_no_intervals_same_day_as_heavy_lower():
    hist = [z2(d(MON, -3), 60), z2(d(MON, -2), 60), lift(MON)]
    assert any("heavy lower" in v for v in violations("intervals", hist, [], MON))


def test_react_does_not_offer_a_second_lift_the_same_day():
    assert recommend(MON, [lift(MON)], []).choice.kind not in LIFTS


def test_prescribe_fallback_does_not_put_lifts_on_consecutive_days():
    # Monday missed; Wednesday lifted, Thursday mobility. Friday's intervals are blocked by 80/20.
    hist = [z2(TUE, 60), lift(WED, heavy=False), Logged(d(WED, 1), "mobility_30", mobility_min=30, stretch_min=5)]
    fri = recommend(d(WED, 2), hist, [], mode="prescribe")
    hist.append(as_logged(fri.choice, d(WED, 2)))
    sat = recommend(SAT, hist, [], mode="prescribe")
    assert not (fri.choice.kind in LIFTS and sat.choice.kind in LIFTS)


# ---- running volume (rule 6) -------------------------------------------------

def test_long_run_possible_from_the_floor():
    assert violations("long_run", [], [], SAT) == []


def test_long_run_not_blocked_for_a_rower():
    last_week = [z2(d(MON, -7 + i), 60) for i in range(0, 6, 2)]  # 180 min of rowing, 0 km
    assert violations("long_run", last_week, [], SAT) == []


def test_zone2_respects_running_cap():
    hist = [z2(MON, 60, km=9.0), z2(WED, 45, km=7.0)]  # 16 km against a 10 km floor, nothing last week
    zone2 = plan_for("zone2", None, None)
    blocked = violations("zone2", hist, [], d(WED, 1))
    assert blocked or "run" not in zone2.blocks[1].detail


# ---- recovery (rule 8) -------------------------------------------------------

def test_sustained_raised_resting_hr_stays_flagged():
    rec = [steady(d(MON, -i)) for i in range(1, 8)] + [steady(d(MON, i), rhr=58) for i in range(5)]
    assert recovery_flags(rec, d(MON, 4))


def test_missing_healthkit_today_does_not_clear_recent_flags():
    rec = baseline(MON) + [steady(MON, sleep=5), steady(TUE, hrv=60)]
    assert recommend(WED, [], rec).choice.kind in GATED_KINDS


# ---- deload (rule 7) ---------------------------------------------------------

def test_deload_triggered_on_sunday_lasts_more_than_a_day():
    past = base_week(d(MON, -7))
    rec = baseline(d(SUN, -2)) + [steady(d(SUN, -i), sleep=5) for i in (2, 1, 0)]
    r = recommend(SUN, past, rec)
    assert r.deload == "recovery flags three days running"
    hist = past + [as_logged(r.choice, SUN)]
    assert deload_reason(hist, [], d(SUN, 1)) is not None


def test_break_is_not_counted_towards_the_deload_cycle():
    hist = [s for w in (6, 5, 4) for s in base_week(d(MON, -7 * w))]  # 3 weeks training, 3 weeks off
    assert deload_reason(hist, [], MON) is None


# ---- time available ----------------------------------------------------------

def test_twenty_minutes_offers_mobility_not_rest():
    r = recommend(TUE, [lift(MON)], [], minutes=20)
    assert r.choice.kind != "rest"


def test_shrunk_intervals_detail_matches_its_minutes():
    cond = plan_for("intervals", None, 40).blocks[2]
    assert cond.amount >= 25 or "5 x 3" not in cond.detail


def test_simulation_logs_match_week_status():
    """Sanity check on the harness itself: one react week logs what week_status counts."""
    hist, picks = simulate("react", 1)
    assert len(picks) == 7 and week_start(picks[-1][0]) == MON
    assert week_status(hist, SUN, Quotas())["strength"]["done"] == 3
    assert LONG_RUN_MIN / EASY_PACE_MIN_PER_KM > 10
