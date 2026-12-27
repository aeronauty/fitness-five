from datetime import date, timedelta

import pytest

from fitness.modality import classify
from fitness.rules import (BLOCK_ORDER, GATED_KINDS, PLANS, TEMPLATE, Block, Logged, Quotas, Recovery, deload_reason,
                           e1rm, make_plan, next_load, plan_for, recommend, recovery_flags, run_km_left, violations,
                           week_status)

MON = date(2026, 11, 2)  # a Monday
TUE, WED, THU, FRI, SAT, SUN = (MON + timedelta(days=i) for i in range(1, 7))


def d(day, n):
    return day + timedelta(days=n)


def lift(day, heavy=True, **kw):
    return Logged(day, "power_strength_a", strength_sets=15, ground_contacts=40, mobility_min=10, stretch_min=5,
                  heavy_lower=heavy, **kw)


def z2(day, minutes=45, km=0.0, **kw):
    return Logged(day, "zone2", easy_min=minutes, mobility_min=10, stretch_min=5, run_km=km, **kw)


def hard(day, **kw):
    return Logged(day, "intervals", hard_min=25, mobility_min=10, stretch_min=5, **kw)


def steady(day, rhr=50, hrv=80, sleep=7.5):
    return Recovery(day, rhr, hrv, sleep)


def baseline(day, days=7):
    return [steady(d(day, -i)) for i in range(1, days + 1)]


def base_week(monday, **kw):
    """A normal training week: Mon lift, Tue Z2, Wed lift, Thu mobility, Fri intervals, Sat lift + long run."""
    return [lift(monday, **kw), z2(d(monday, 1), **kw), lift(d(monday, 2), heavy=False, **kw),
            Logged(d(monday, 3), "mobility_30", mobility_min=30, stretch_min=5, **kw), hard(d(monday, 4), **kw),
            lift(d(monday, 5), **kw), z2(d(monday, 5), minutes=75, **kw)]


# Rule 1 ------------------------------------------------------------------

def test_every_template_runs_power_then_strength_then_conditioning():
    for plan in PLANS.values():
        names = [b.name for b in plan.blocks]
        assert names == sorted(names, key=BLOCK_ORDER.index), plan.kind


def test_make_plan_sorts_scrambled_blocks():
    p = make_plan("x", "x", 30, [Block("conditioning", "cardio_easy", 20, "min"), Block("power", "power", 30, "contacts"),
                                 Block("cool-down", "stretch", 5, "min"), Block("strength", "strength", 5, "sets")])
    assert [b.name for b in p.blocks] == ["power", "strength", "conditioning", "cool-down"]


# Rule 2 ------------------------------------------------------------------

def test_no_intervals_within_24h_of_heavy_lower_body():
    week = [z2(d(THU, -5), 60), z2(d(THU, -3), 60), lift(THU)]
    assert "heavy lower-body lifting in the last 24 h" in violations("intervals", week, [], FRI)


def test_upper_body_lift_does_not_block_intervals():
    week = [z2(d(THU, -5), 60), z2(d(THU, -3), 60), lift(THU, heavy=False)]
    assert violations("intervals", week, [], FRI) == []


# Rule 3 ------------------------------------------------------------------

def test_never_two_hard_days_running():
    week = [z2(MON, 90), z2(TUE, 90), hard(WED)]
    assert any("two hard days" in v for v in violations("intervals", week, [], THU))


# Rule 4 ------------------------------------------------------------------

def test_80_20_blocks_intervals_on_thin_easy_volume():
    v = violations("intervals", [z2(TUE, 45)], [], FRI)
    assert any("above 20%" in x for x in v)


def test_80_20_allows_intervals_with_two_hours_easy():
    assert violations("intervals", [z2(MON, 60), z2(WED, 60)], [], FRI) == []


# Rule 5 ------------------------------------------------------------------

def test_double_progression_adds_load_only_when_every_set_tops_out():
    assert next_load([(10, 80), (10, 80), (10, 80)]) == (82.5, 6)
    assert next_load([(10, 80), (10, 80), (8, 80)]) == (80, 9)


def test_e1rm_epley():
    assert e1rm(100, 1) == 100
    assert e1rm(100, 10) == pytest.approx(133.33, abs=0.01)


# Rule 6 ------------------------------------------------------------------

def test_running_capped_at_ten_percent_over_last_week():
    hist = [z2(d(MON, -6), 60, km=20), z2(MON, 60, km=15)]
    assert run_km_left(hist, WED) == pytest.approx(7.0)
    # Over the cap the long session is still offered, as a ride or row rather than a run.
    assert "run" not in plan_for("long_run", None, None, run_km_left(hist, SAT)).blocks[1].detail
    assert plan_for("long_run", None, None, 12).blocks[1].detail == "long run, Zone 2"


def test_running_floor_after_a_week_off():
    assert run_km_left([], MON) == 12.0  # one long run's worth


# Rule 7 ------------------------------------------------------------------

def five_weeks():
    return [s for w in range(5, 0, -1) for s in base_week(d(MON, -7 * w))]


def test_deload_forced_in_week_six():
    assert "training week 6" in deload_reason(five_weeks(), [], MON)


def test_no_deload_in_week_three():
    hist = [s for w in (2, 1) for s in base_week(d(MON, -7 * w))]
    assert deload_reason(hist, [], MON) is None


def test_week_four_deloads_early_on_a_recovery_flag():
    hist = [s for w in (3, 2, 1) for s in base_week(d(MON, -7 * w))]
    rec = baseline(d(MON, -2)) + [steady(d(MON, -2), sleep=5)]
    assert "week 4 with recovery flags" in deload_reason(hist, rec, MON)


def test_three_flagged_days_trigger_deload():
    rec = baseline(d(MON, -2)) + [steady(d(MON, -i), sleep=5) for i in (2, 1, 0)]
    assert deload_reason([], rec, MON) == "recovery flags three days running"


def test_last_deload_resets_the_count():
    hist = five_weeks()
    hist = [s if s.day < d(MON, -14) else Logged(**{**s.__dict__, "deload": True}) for s in hist]
    hist = [s for s in hist if s.day < d(MON, -7)]
    assert deload_reason(hist, [], MON) is None


def test_deload_halves_volume_and_drops_intervals():
    hist = five_weeks()
    r = recommend(MON, hist, [], mode="prescribe")
    assert r.deload and r.choice.deload
    strength = next(b for b in r.choice.blocks if b.modality == "strength")
    assert strength.amount == PLANS["power_strength_a"].blocks[2].amount // 2  # whole sets
    assert "no hard cardio in a deload" in recommend(FRI, hist, [], mode="react").blocked["intervals"]


# Rule 8 ------------------------------------------------------------------

@pytest.mark.parametrize("today, words", [
    (steady(WED, rhr=56), "resting HR"),
    (steady(WED, hrv=66), "HRV"),
    (steady(WED, sleep=5.5), "sleep"),
])
def test_recovery_gating_downgrades_the_day(today, words):
    rec = baseline(WED) + [today]
    flags = recovery_flags(rec, WED)
    assert len(flags) == 1 and words in flags[0]
    r = recommend(WED, [], rec, mode="prescribe")
    assert r.choice.kind in GATED_KINDS and r.alternative.kind in GATED_KINDS
    assert "power_strength_b" in r.blocked


def test_small_changes_do_not_gate():
    rec = baseline(WED) + [steady(WED, rhr=55, hrv=69, sleep=6)]
    assert recovery_flags(rec, WED) == []


def test_baseline_needs_three_readings():
    rec = [steady(d(WED, -1)), steady(WED, rhr=60)]
    assert recovery_flags(rec, WED) == []


# Recommender -------------------------------------------------------------

def test_react_fresh_week_starts_with_power_and_strength():
    r = recommend(MON, [], [])
    assert r.choice.kind == "power_strength_a"
    assert r.alternative and r.alternative.kind != r.choice.kind


def test_react_does_not_lift_two_days_running():
    r = recommend(TUE, [lift(MON)], [])
    assert r.choice.kind not in ("power_strength_a", "power_strength_b", "strength_c")


def test_prescribe_follows_template():
    assert recommend(TUE, [lift(MON)], [], mode="prescribe").choice.kind == "zone2"
    assert recommend(SUN, [], [], mode="prescribe").choice.kind == "long_run"


def test_prescribe_falls_back_when_template_breaks_a_rule():
    r = recommend(FRI, [], [], mode="prescribe")  # no easy volume yet, so 80/20 blocks intervals
    assert r.choice.kind != "intervals"
    assert r.reasons[0].startswith("Template says Intervals + core, but")


def test_prescribe_sunday_long_run_is_a_run_only_under_the_cap():
    assert recommend(SAT, [lift(MON), lift(WED, heavy=False)], [], mode="prescribe").choice.kind == "strength_c"
    fresh = recommend(SUN, [], [], mode="prescribe").choice
    assert fresh.title == "Long easy run"  # the 12 km floor covers one long run
    spent = recommend(SUN, [z2(TUE, 60, km=10)], [], mode="prescribe").choice
    assert spent.kind == "long_run" and "ride or row" in spent.blocks[1].detail


def test_short_on_time_shrinks_conditioning():
    r = recommend(TUE, [lift(MON)], [], minutes=30)
    assert r.choice.minutes <= 30
    assert "power_strength_a" in r.blocked


def test_week_status_counts_against_quotas():
    s = week_status(base_week(MON), SUN, Quotas())
    assert s["strength"]["done"] == 3
    assert s["power"]["done"] == 120
    assert s["cardio_easy"]["done"] == 120
    assert s["cardio_hard"]["done"] == 1
    assert s["mobility"]["done"] == 6
    assert s["mobility_long"]["done"] == 1
    assert s["stretch"]["done"] == s["stretch"]["target"] == 7


# Modality back-fill --------------------------------------------------------

@pytest.mark.parametrize("cat, name, tags, flagged", [
    ("strength", "Barbell Squat", {"strength"}, False),
    ("strength", "Power Clean", {"strength"}, True),
    ("strength", "Front Squat (Clean Grip)", {"strength"}, False),
    ("plyometrics", "Box Jump", {"power"}, False),
    ("stretching", "Arm Circles", {"mobility"}, False),
    ("stretching", "Calves-SMR", {"mobility"}, False),
    ("stretching", "Quad Stretch", {"stretch"}, False),
    ("cardio", "Prowler Sprint", {"cardio_hard"}, False),
    ("cardio", "Rowing, Stationary", {"cardio_easy", "cardio_hard"}, False),
    ("strongman", "Tire Flip", {"strength"}, True),
])
def test_classify(cat, name, tags, flagged):
    got, review = classify({"category": cat, "name": name})
    assert got == tags and (review is not None) == flagged


def test_template_meets_quotas_on_paper():
    """The prescribe template, summed block by block, reaches every default quota but stretch."""
    q, plans = Quotas(), [PLANS[k] for k in TEMPLATE.values()]
    amount = lambda m: sum(b.amount for p in plans for b in p.blocks if b.modality == m)
    assert amount("power") >= q.ground_contacts and amount("cardio_easy") >= q.easy_min
    assert sum(p.kind in ("power_strength_a", "power_strength_b", "strength_c") for p in plans) >= q.strength_sessions
    assert sum(p.kind == "intervals" for p in plans) >= q.hard_sessions


def test_react_rests_after_six_training_days():
    hist = [z2(d(MON, i), 45) for i in range(6)]
    r = recommend(SUN, hist, [])
    assert r.choice.kind == "rest" and "6 days of training in a row" in r.reasons[0]


def test_no_reading_today_is_said_out_loud():
    assert recommend(WED, [], baseline(WED)).recovery_note.startswith("No resting HR")
    assert recommend(WED, [], baseline(WED) + [steady(WED)]).recovery_note is None


def test_template_has_a_rest_day_and_the_long_mobility_flow():
    plans = [PLANS[k] for k in TEMPLATE.values()]
    assert "rest" in TEMPLATE.values()
    assert any(b.modality == "mobility" and b.amount >= Quotas().mobility_long_min for p in plans for b in p.blocks)


def test_short_day_keeps_the_first_lift():
    plan = plan_for("power_strength_a", None, 40)
    strength = next(b for b in plan.blocks if b.modality == "strength")
    assert (strength.amount, strength.detail, plan.minutes) == (5, "A: squat", 40)
    assert plan_for("power_strength_a", None, 25) is None


def test_deload_rounds_to_whole_sets_and_contacts():
    plan = plan_for("power_strength_a", "test", None)
    assert all(b.amount == int(b.amount) for b in plan.blocks)
    assert plan.minutes < PLANS["power_strength_a"].minutes


# ---- nudges and benchmarks ----------------------------------------------

def test_stale_names_what_has_lapsed_longest_first():
    from fitness.benchmarks import RETEST_DAYS, TESTS, due
    from fitness.rules import stale
    d0 = date(2026, 11, 2)
    assert stale([], d0) == []
    hist = [Logged(d0, "power_strength_a", strength_sets=15, ground_contacts=50, mobility_min=10),
            Logged(d0 + timedelta(days=9), "strength_c", strength_sets=15, mobility_min=10)]
    assert stale(hist, d0 + timedelta(days=10)) == []                       # explosive at 10 days: on the limit
    assert stale(hist, d0 + timedelta(days=11)) == [
        "You've not done anything explosive in 11 days", "You've not done any easy cardio in 11 days"]
    assert stale(hist, d0 + timedelta(days=1)) == []                        # week one: never-logged isn't nagged

    assert due({}, d0) is TESTS[0]                                          # never done: catalogue order
    done = {t.key: d0 - timedelta(days=i) for i, t in enumerate(TESTS)}
    assert due(done, d0) is None                                            # one today already
    done = {k: v - timedelta(days=1) for k, v in done.items()}
    assert due(done, d0) is None                                            # all inside 28 days
    assert due(done, d0 + timedelta(days=RETEST_DAYS - len(TESTS))) is TESTS[-1]  # the oldest, once 28 days old


def test_measure_nudge_and_correlations():
    from fitness.insights import MIN_WEEKS, correlations, measure_nudges
    d0 = date(2026, 6, 1)  # a Monday
    assert measure_nudges({}, d0) == ["You've not measured your blood pressure yet"]
    assert measure_nudges({"bp_systolic": d0 - timedelta(days=7)}, d0) == []
    assert measure_nudges({"bp_systolic": d0 - timedelta(days=8)}, d0) == [
        "You've not measured your blood pressure in 8 days"]

    # 16 weeks: easy minutes rise and fall, and systolic pressure follows the previous four weeks' total.
    weekly = [60, 60, 120, 180, 180, 120, 60, 60, 120, 180, 240, 180, 120, 60, 120, 180]
    hist = [Logged(d0 + timedelta(weeks=i), "zone2", easy_min=m, strength_sets=5) for i, m in enumerate(weekly)]
    bp = {d0 + timedelta(weeks=i, days=2): 135 - sum(weekly[i - 4:i]) / 40 for i in range(4, 16)}
    end = d0 + timedelta(weeks=16)
    found = correlations(hist, {"bp_systolic": bp}, end)
    assert [(c["exposure"], c["outcome"]) for c in found] == [("easy_min", "bp_systolic")]  # constant strength: no pair
    assert found[0]["r"] == -1.0 and found[0]["weeks"] == 12
    assert found[0]["sentence"].startswith("In weeks after more easy cardio, your systolic blood pressure was lower")
    # Readings from before the log began are dropped (training unknown, not zero), leaving too few weeks.
    old = {d0 - timedelta(weeks=i): 140.0 + i for i in range(1, 30)}
    assert correlations(hist, {"bp_systolic": old}, end) == []
    assert correlations(hist, {"bp_systolic": dict(list(bp.items())[:MIN_WEEKS - 1])}, end) == []
    assert correlations([], {"bp_systolic": bp}, end) == []


def test_mood_leads_prescribe_within_the_hard_rules():
    from fitness.rules import mood_summary, recommend
    d = date(2026, 11, 4)  # a Wednesday, nothing logged
    explosive = recommend(d, [], [], mode="prescribe", mood={"want": ["power"]})
    assert explosive.choice.kind in ("power_strength_a", "power_strength_b")
    assert "something explosive" in explosive.reasons[0]
    easy = recommend(d, [], [], mode="prescribe", mood={"want": ["mobility"], "intensity": "easy"})
    assert easy.choice.kind in ("mobility_30", "zone2")
    no_lift = recommend(d, [], [], mode="prescribe", mood={"avoid": ["strength"], "want": ["cardio_hard"]})
    assert no_lift.choice.kind == "intervals" or "Nothing allowed" in no_lift.reasons[0]
    # A wish can't break a hard rule: recovery flags limit the day to easy work whatever the mood.
    flagged = recommend(d, [], [Recovery(d, sleep_h=4)], mode="prescribe", mood={"want": ["power"]})
    assert flagged.choice.kind in GATED_KINDS and "Nothing allowed today gives you" in flagged.reasons[0]
    assert recommend(d, [], [], mode="react", mood={"want": ["power"]}).reasons == recommend(d, [], [], mode="react").reasons
    assert mood_summary({"want": ["power"], "minutes": 30}) == "You're in the mood for something explosive, 30 min"


def test_sore_legs_mood_spares_the_legs():
    from fitness.rules import PLANS, recommend
    d = date(2026, 11, 4)
    r = recommend(d, [], [], mode="prescribe", mood={"want": ["strength"], "sore_legs": True})
    assert not PLANS[r.choice.kind].heavy_lower and r.choice.kind != "intervals" and "power" not in r.choice.kind


# ---- user stories: short slots, sore legs, kit, deload targets ----------

@pytest.mark.parametrize("minutes", [10, 12, 15, 20, 25])
@pytest.mark.parametrize("hist", [[], "full week"])
def test_any_slot_of_ten_minutes_buys_a_session(minutes, hist):
    """S6: 10 min or more is never rest, even with every mobility quota already met."""
    hist = base_week(d(MON, -7)) + [Logged(d(MON, i), "mobility_30", mobility_min=30, stretch_min=5)
                                    for i in range(5)] if hist else []
    r = recommend(SAT, hist, [], minutes=minutes)
    assert r.choice.kind != "rest" and r.choice.minutes <= minutes
    assert sum(b.amount for b in r.choice.blocks if b.modality == "mobility") >= 10  # moves the daily quota


def test_ten_minutes_is_all_mobility():
    plan = plan_for("mobility_30", None, 10)
    assert [(b.modality, b.amount) for b in plan.blocks] == [("mobility", 10)]
    assert plan_for("mobility_30", None, 15).blocks[-1].name == "cool-down"


def test_short_lifting_day_keeps_main_lifts():
    """S7: 40 min on a lifting day keeps lifts from the front; nothing beyond the slot."""
    for kind in ("power_strength_a", "power_strength_b", "strength_c"):
        plan = plan_for(kind, None, 40)
        first = PLANS[kind].blocks[[b.unit for b in PLANS[kind].blocks].index("sets")].detail.split(", ")[0]
        assert plan.minutes <= 40 and first in next(b.detail for b in plan.blocks if b.unit == "sets")


def test_sore_legs_rule_out_heavy_lower_jumps_and_intervals():
    """S9: marked sore, no lift with heavy legs or jumps and no intervals; the reasons say what changed."""
    fresh = recommend(MON, [], [])
    r = recommend(MON, [], [], sore_legs=True)
    assert fresh.choice.kind == "power_strength_a"
    assert r.choice.kind not in ("power_strength_a", "power_strength_b", "strength_c", "intervals")
    assert not any(b.modality == "power" for b in r.choice.blocks)
    for kind in ("power_strength_a", "power_strength_b", "strength_c", "intervals"):
        assert any("legs marked sore" in v for v in r.blocked[kind])
    assert r.reasons[0].startswith(f"Sore legs: {fresh.choice.title} swapped for {r.choice.title}")


def test_sore_legs_in_prescribe_say_why_the_template_moved():
    r = recommend(MON, [], [], mode="prescribe", sore_legs=True)
    assert r.choice.kind != "power_strength_a" and any("legs marked sore" in x for x in r.reasons)


def test_deload_targets_match_the_lighter_week():
    """S22: in a deload the rings show half the contacts and no interval session."""
    from fitness.rules import deload_quotas
    q = deload_quotas(Quotas())
    assert (q.ground_contacts, q.hard_sessions, q.strength_sessions) == (50, 0, 3)


# Exercises that need the home set-up: a barbell, rack, pull-up bar, box, med ball or anchored band.
HOME_ONLY = {"back_squat", "bench_press", "barbell_row", "overhead_press", "pull_up", "romanian_deadlift", "deadlift",
             "incline_bench_press", "box_jump", "medball_chest_pass", "medball_slam", "pallof_press"}
MACHINES = {"easy_row_or_bike", "rowing", "cycling", "cardio_interval"}


@pytest.mark.parametrize("kit", ["dumbbells", "bodyweight"])
def test_kit_swaps_exercises_and_keeps_every_amount(kit):
    """S25: away, no barbell, box or med ball; every block keeps its amount, so the rules and quotas hold."""
    from fitness.content import segment
    from fitness.rules import LIFT_IDS, lifts_in, with_kit
    home_ids = {LIFT_IDS[n] for n in ("squat", "bench press", "row", "overhead press", "pull-up",
                                      "Romanian deadlift (light)", "deadlift", "incline press")}
    for kind, home in PLANS.items():
        away = with_kit(home, kit)
        assert [(b.name, b.modality, b.amount, b.unit) for b in away.blocks] == \
               [(b.name, b.modality, b.amount, b.unit) for b in home.blocks]
        assert not {ex for _, ex, _ in lifts_in(away)} & home_ids  # progression tracked apart
        for b in away.blocks:
            used = {it["exercise"] for it in (segment(b.segment) or {"items": []})["items"]}
            assert not used & HOME_ONLY, (kind, b.segment)
            if kit == "bodyweight" and b.name != "conditioning":  # cardio swaps to a run by activity
                assert not used & MACHINES, (kind, b.segment)
    assert recommend(MON, [], [], kit=kit).choice.blocks[2].segment == f"strength_a_{kit}"
