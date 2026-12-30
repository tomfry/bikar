#!/usr/bin/env python3
"""Writes most of the workout library, and the one-line notes of the 35 sessions written by hand.

Bikar's workouts are JSON files in Packages/BikarCore/Sources/BikarCore/Resources/Workouts (docs/workout-format.md,
docs/agents/writing-workouts.md). Thirty-five are written by hand, and this script writes the rest: each session is
described below in a few lines (its warm-up, its blocks of work, its cool-down and the words that are its own), and the
script gives every step its calls the way the hand-written ones have them: a call when each effort starts and 15 seconds
before it, focus and form through the work, a count-down at the end of each effort, the recoveries, a bigger push for
the last set and the last effort, and what you built in the cool-down. Every call is checked against the rules the app
holds a script to (12 seconds apart, never quiet for more than two and a half minutes, words that fit the screen), and
every file is written exactly as Bikar's own writer writes it (`WorkoutFile.encode`), so the app reads it back
byte for byte.

    python3 Tools/workouts/make_library.py          # writes the files
    python3 Tools/workouts/make_library.py --check  # checks them, writes nothing

Plain Python 3, nothing to install. The sessions are Bikar's own: not taken from any other app's library.
"""

import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
FOLDER = os.path.join(HERE, "..", "..", "Packages", "BikarCore", "Sources", "BikarCore", "Resources", "Workouts")

# ----------------------------------------------------------------------------------------------------------------------
# Words

ONES = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
TENS = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]


def words(n):
    """A whole number as it's said: 110 is 'a hundred and ten'."""
    if n < 20:
        return ONES[n]
    if n < 100:
        return TENS[n // 10] + ("" if n % 10 == 0 else "-" + ONES[n % 10])
    h, rest = divmod(n, 100)
    head = "a hundred" if h == 1 else ONES[h] + " hundred"
    return head if rest == 0 else head + " and " + words(rest)


def length(secs):
    """'4 min', '30 s', '1:30'."""
    if secs % 60 == 0:
        return "%d min" % (secs // 60)
    if secs < 60:
        return "%d s" % secs
    return "%d:%02d" % (secs // 60, secs % 60)


def said_length(secs):
    """'four minutes', 'thirty seconds', 'a minute and a half', 'a minute fifteen'."""
    if secs == 60:
        return "a minute"
    if secs == 90:
        return "a minute and a half"
    if secs % 60 == 0:
        return words(secs // 60) + " minutes"
    if secs < 60:
        return words(secs) + " seconds"
    m = "a minute" if secs // 60 == 1 else words(secs // 60) + " minutes"
    return "%s %s" % (m, words(secs % 60))


def count_word(n):
    return words(n).capitalize()


# ----------------------------------------------------------------------------------------------------------------------
# The model


class Call:
    def __init__(self, anchor, t, text, detail=None, say=None, style=None):
        self.anchor, self.t, self.text, self.detail, self.say, self.style = anchor, t, text, detail, say, style


class Step:
    def __init__(self, role, secs, power=None, ramp=None, cue=None, cadence=None, label=None, free=None, zone=None):
        self.role, self.secs = role, secs
        self.frm, self.to = (power, power) if power is not None else ramp
        self.cue, self.cadence, self.label, self.free, self.zone = cue, cadence, label, free, zone
        self.calls = []
        self.group = None      # a set block's id: its efforts share a set
        self.ctx = {}

    @property
    def is_work(self):
        return self.role == "work"

    @property
    def top(self):
        return max(self.frm, self.to)


# Lines that fit any workout, taken in turn so a session doesn't repeat itself.
WARM = [("SPIN THE LEGS", "Light gear, quick and easy"), ("LOOSEN UP", "Drop your shoulders, soft hands"),
        ("BREATHE DEEP", "Long, slow breaths as it warms up"), ("DRINK", "A few sips before the work starts"),
        ("FIND YOUR RHYTHM", "Smooth pedalling, 85 to 95 rpm"), ("WAKE THEM UP", "Let the legs turn over freely"),
        ("SIT TALL", "Open the chest. Relax the arms")]
STEADY = [("FIND A RHYTHM", "Smooth, even pedalling"), ("RELAX", "Loose hands, soft elbows"),
          ("DRINK", "Little and often"), ("BREATHE", "Calm and steady. You could chat"),
          ("FORM CHECK", "Knees in line, smooth circles"), ("STAY SMOOTH", "Even pressure through every stroke"),
          ("EAT SOMETHING", "A bite every half hour on long rides"), ("SHOULDERS DOWN", "Let the tension go"),
          ("CADENCE", "85 to 95 rpm. Light and quick"), ("SIT BACK", "Weight on the sit bones, not the hands")]
# Steady riding on the longest days (four and five hours): the lines above, with others between them for hours on the
# trainer (hands, feet, saddle, heat, food, patience), so the same line comes round half as often.
LONG = [line for pair in zip(STEADY, [
    ("CHANGE YOUR GRIP", "Tops, hoods, tops. Keep the hands moving"), ("ONE HOUR AT A TIME", "Don't count the hours. Ride this one"),
    ("STAY COOL", "Keep air moving. Heat costs energy"), ("EAT EARLY", "Fuel before you feel hungry"),
    ("ROLL THE SHOULDERS", "Up, back and down. Then relax"), ("STILL EASY?", "You should be able to talk in sentences"),
    ("STAND FOR A MOMENT", "A few strokes up. Ease the saddle"), ("WRIGGLE YOUR TOES", "Ease any hot spots in your shoes"),
    ("A BOTTLE AN HOUR", "More if it's warm. Sip, don't gulp"), ("PATIENCE", "The hours do the work, not the watts")])
        for line in pair]
REST = [("SPIN EASY", "Let the legs refill"), ("DRINK", "Sip while it's easy"), ("RESET", "Mind on the next one"),
        ("SHAKE OUT", "Loose hands, relaxed shoulders"), ("BREATHE", "Slow it right down"),
        ("STAY LOOSE", "Easy gear, quick legs")]
COOL = [("SPIN IT OUT", "Easy gear. Let your heart rate fall"), ("STRETCH", "Sit up tall, roll your shoulders"),
        ("DRINK", "Start refuelling now"), ("BREATHE OUT", "Long, slow breaths")]

# Through the work, by kind: (title, detail, push?). A push is said in the push style; the rest are pointers on form.
BANKS = {
    "tempo": [("STEADY", "Firm, not frantic", False), ("SETTLE", "A few words at a time, no more", False),
              ("DRINK", "Little and often", False), ("SMOOTH", "Even pressure through every stroke", False),
              ("RHYTHM", "Lock onto a cadence and keep it", False), ("RELAX", "Unclench your jaw. Soft hands", False),
              ("HOLD IT", "Same pace. No drifting", True)],
    "sweet": [("SETTLE IN", "Hard but controlled. Breathe deep", False),
              ("RELAX UP TOP", "Loose shoulders, still upper body", False),
              ("SMOOTH", "Round pedal strokes, even pressure", False), ("DRINK", "A sip now, while it's steady", False),
              ("FOCUS", "Just this minute. Then the next", True), ("STAY PATIENT", "Sweet spot rewards the steady", True),
              ("BREATHE", "Long breaths out, from the belly", False)],
    "threshold": [("FIND THE RHYTHM", "Deep, steady breathing", False), ("HOLD THE LINE", "Legs burn but hold", True),
                  ("STAY TALL", "Chest open, breathe from the belly", False), ("FOCUS", "One minute at a time", True),
                  ("RELAX YOUR GRIP", "Power from the legs, not the arms", False),
                  ("EVEN PACE", "No surges. Same watts all the way", True)],
    "vo2": [("SETTLE", "Deep, rhythmic breathing", False), ("BREATHE", "Out hard, in deep", True),
            ("STAY SEATED", "Power through the pedals", False), ("COUNT STROKES", "Not seconds", True),
            ("HOLD IT", "Don't let it fade", True), ("RELAX THE FACE", "Tension costs watts", False)],
    "anaerobic": [("DRIVE", "Quick feet, big power", True), ("HOLD IT", "It's meant to burn", True),
                  ("STAY ON IT", "Don't back off now", True), ("BREATHE", "Big breaths. Keep turning", True)],
    "climb": [("SEATED", "Hands on the tops, chest open", False), ("PUSH THROUGH", "Drive over the top of the stroke", True),
              ("GRIND", "Steady torque. No rocking", True), ("BREATHE", "Belly breaths. Shoulders low", False),
              ("STAY ROUND", "Pull through the bottom too", False), ("HEAD UP", "Eyes on the road ahead", False)],
    "cadence": [("SMOOTH CIRCLES", "No bouncing in the saddle", False), ("QUICK FEET", "Pull through the bottom", False),
                ("STAY RELAXED", "Loose hips, still upper body", False), ("HOLD THE REVS", "Don't let it sag", True)],
    "endurance": [("STEADY", "All-day pace. Easy breathing", False), ("RELAX", "Loose hands, soft elbows", False),
                  ("SMOOTH", "Even pressure all the way round", False), ("HOLD IT", "Firm and steady", True)],
    "stand": [("TALL AND LOOSE", "Hips over the pedals, light hands", False),
              ("LET IT SWAY", "Let the bike rock gently under you", False),
              ("STRETCH OUT", "Long back. Let the heels drop", False), ("BREATHE", "Open the chest while you're up", False),
              ("HOLD IT", "Firm and steady", True)],
}
LAST = [("LAST ONE", "Make it your best", True), ("DIG IN", "This is where it counts", True),
        ("STAY ON IT", "Don't let the power drift", True), ("STAY STRONG", "Every minute here counts", True),
        ("NEARLY THERE", "The last of the work", True)]


def cycle(bank, k):
    return bank[k % len(bank)]


class Workout:
    order = 35

    def __init__(self, wid, name, focus, minutes, summary, note, bank=STEADY):
        """`bank`: the lines for steady riding (STEADY, or LONG on the longest days)."""
        self.id, self.name, self.focus, self.minutes, self.summary, self.note = wid, name, focus, minutes, summary, note
        self.bank = bank
        Workout.order += 1
        self.order = Workout.order
        self.steps = []
        self.finish = None
        self.groups = 0
        self.lines = 0     # turns through the banks, so each session reads a little differently
        self._cool = None

    # Building ------------------------------------------------------------------------------------------------------

    def warmup(self, mins, intro, plan, to=72, openers=1, secs=None):
        """`intro`: (detail, say) for the first line; `plan`: (text, detail, say) for the last."""
        secs = secs or mins * 60
        s = Step("warmup", secs, ramp=(45, to))
        s.calls.append(Call("at", 3, "WARM UP", intro[0], intro[1]))
        t, k = 90, self.lines
        while t <= secs - 100:
            text, detail = cycle(WARM, k)
            s.calls.append(Call("at", t, text, detail))
            t, k = t + 90, k + 1
        s.calls.append(Call("at", secs - 70, plan[0], plan[1], plan[2] if len(plan) > 2 else None))
        self.steps.append(s)
        for n in range(openers):
            o = Step("warmup", 20, power=95, cue="spin", cadence=100)
            o.calls.append(Call("at", 0, "OPENER" if n == 0 else "ONE MORE OPENER", "20 s quick at 100 rpm",
                                "Opener. Quick feet." if n == 0 else "One more opener."))
            self.steps.append(o)
            self.steps.append(Step("warmup", 40, power=60))
        return self

    def steady(self, secs, power, label, intro, lines=(), cadence=None, zone=None, free=None, outro=None):
        """Steady riding (not an effort): `intro` (text, detail, say) at its start, then a line every 100 s or so.
        `lines` go first, in order; `outro` (text, detail, say) last, before what comes next."""
        s = Step("steady", secs, power=power, label=label, cadence=cadence, zone=zone, free=free)
        s.calls.append(Call("at", 3, intro[0], intro[1], intro[2] if len(intro) > 2 else None))
        own = list(lines)
        t = 100
        stops = []
        while t <= secs - 30:
            stops.append(t)
            t += 100
        if outro and stops:
            stops[-1] = max(min(stops[-1], secs - 30), 15)
        for n, t in enumerate(stops):
            if outro and n == len(stops) - 1:
                s.calls.append(Call("at", t, outro[0], outro[1], outro[2] if len(outro) > 2 else None))
            elif own:
                line = own.pop(0)
                s.calls.append(Call("at", t, line[0], line[1], line[2] if len(line) > 2 else None))
            else:
                text, detail = cycle(self.bank, self.lines)
                self.lines += 1
                s.calls.append(Call("at", t, text, detail))
        self.steps.append(s)
        return self

    def efforts(self, reps, on, power=None, off=0, off_power=50, label="Effort", noun="EFFORT", kind="threshold",
                cue=None, cadence=None, free=None, sets=1, set_rest=0, set_rest_power=50, pattern=None, ramp=None,
                go=None, plan=None, rest_label=None, rest_cadence=None, ready=None):
        """`reps` efforts of `on` seconds at `power`% (or a `ramp` (from, to)), with `off` seconds at `off_power`
        between them, in `sets` sets with `set_rest` between. A `pattern` makes each rep several efforts back to
        back: [(seconds, power, label, cue or None, word), …], `word` being what's called as that part starts, and
        a sixth, the part's own cadence, where the parts differ in it. As the parts change cadence, the call 30 s
        before says the next one.
        `plan`: what the effort is for, said before the first ("4 min at 110%. Controlled start"). `ready`: (text,
        detail, say) said 15 s before the first instead, where a pattern's first part isn't the whole story."""
        parts = pattern or [(on, power, label, cue, None)]
        for k in range(sets):
            self.groups += 1
            g = self.groups
            for r in range(reps):
                for j, part in enumerate(parts):
                    secs, pw, lab, cu, word = part[:5]
                    sprint = (cu or cue) == "sprint" and secs <= 30
                    st = Step("work", secs, power=pw if ramp is None or pattern else None,
                              ramp=ramp if ramp is not None and not pattern else None,
                              cue=cu if cu is not None else cue, cadence=part[5] if len(part) > 5 else cadence,
                              label=lab, free=True if sprint else free)
                    st.group = g
                    st.ctx = dict(rep=r + 1, reps=reps, set=k + 1, sets=sets, part=j, word=word, noun=noun, kind=kind,
                                  go=go, plan=plan, ready=ready if k == 0 and r == 0 and j == 0 else None)
                    self.steps.append(st)
                if r < reps - 1 and off > 0:
                    rs = Step("rest", off, power=off_power, label=rest_label, cadence=rest_cadence)
                    rs.group = g
                    rs.ctx = dict(rep=r + 1, reps=reps, set=k + 1, sets=sets, noun=noun)
                    self.steps.append(rs)
            if k < sets - 1 and set_rest > 0:
                rs = Step("rest", set_rest, power=set_rest_power, label=rest_label)
                rs.ctx = dict(rep=reps, reps=reps, set=k + 1, sets=sets, noun=noun, between_sets=True)
                self.steps.append(rs)
        return self

    def rest(self, secs, power=50, intro=None, lines=()):
        """A recovery standing on its own (between two kinds of work)."""
        rs = Step("rest", secs, power=power)
        rs.ctx = dict(own=intro, lines=list(lines))
        self.steps.append(rs)
        return self

    def cooldown(self, done, built, final):
        """`done`: (text, detail, say) as it starts; `built`: (detail, say), what the session built; `final`: the
        finish (text, detail, say). The cool-down takes whatever time is left of the session's minutes."""
        self._cool = (done, built)
        self.finish = final
        return self

    # Scripting -----------------------------------------------------------------------------------------------------

    def build(self):
        used = sum(s.secs for s in self.steps)
        cool = self.minutes * 60 - used
        assert 180 <= cool <= 900, "%s: %d s left for the cool-down" % (self.id, cool)
        c = Step("cooldown", cool, ramp=(60, 40))
        done, built = self._cool
        c.calls.append(Call("at", 3, done[0], done[1], done[2]))
        t, k = 100, 0
        while t <= cool - 75:
            if k == 0:
                c.calls.append(Call("at", t, "WHAT YOU BUILT", built[0], built[1]))
            else:
                text, detail = cycle(COOL, k - 1)
                c.calls.append(Call("at", t, text, detail))
            t, k = t + 90, k + 1
        if k == 0:
            raise AssertionError("%s: the cool-down is too short to say what you built" % self.id)
        if cool >= 150:
            c.calls.append(Call("toGo", 60, "ALMOST DONE", "One minute. Easy spin"))
        self.steps.append(c)
        self.script_work()
        return self

    def script_work(self):
        steps = self.steps
        works = [i for i, s in enumerate(steps) if s.is_work]
        last = works[-1]
        # Sets as the app numbers them: a set block's efforts share one; any other effort is a set of its own.
        set_of, order = {}, []
        for i in works:
            key = ("g", steps[i].group) if steps[i].group is not None and \
                sum(1 for j in works if steps[j].group == steps[i].group) > 1 else ("one", i)
            set_of[i] = key
            if key not in order:
                order.append(key)
        last_set_first = next(i for i in works if set_of[i] == order[-1])
        n_works = len(works)
        effort_no = {i: n + 1 for n, i in enumerate(works)}
        for i, s in enumerate(steps):
            prev = steps[i - 1] if i > 0 else None
            nxt = steps[i + 1] if i + 1 < len(steps) else None
            if s.is_work:
                self.script_effort(i, s, prev, nxt, last=(i == last), last_set=(i == last_set_first and i != last and len(order) > 1),
                                   number=effort_no[i], total=n_works)
            elif s.role == "rest":
                after = [j for j in works if j > i]
                lx = steps[last].ctx
                self.script_rest(i, s, prev, nxt, next_is_last=bool(after) and all(
                    steps[j].group == steps[last].group and steps[j].ctx.get("rep") == lx.get("rep") and
                    steps[j].ctx.get("set") == lx.get("set") for j in after))

    def script_effort(self, i, s, prev, nxt, last, last_set, number, total):
        x = s.ctx
        d = s.secs
        pct = int(s.top)
        cue = s.cue or "effort"
        noun = x["noun"]
        first_part = x["part"] == 0
        kind = x["kind"]
        bank = BANKS[kind]
        # What it is.
        level = "free ride" if s.free else ("%d%%" % pct if s.frm == s.to else "%d to %d%%" % (s.frm, s.to))
        if s.free and (cue == "sprint" or d <= 30):
            what = "%s flat out" % length(d)
        elif s.free:
            what = "%s, as hard as you can hold" % length(d)
        else:
            what = "%s at %s" % (length(d), level)
        if s.cadence:
            what += " · %d rpm" % s.cadence
        # 15 s to get ready, where there's time.
        if first_part and prev is not None and not prev.is_work and prev.secs >= 27 and (prev.secs >= 45 or prev.role in ("warmup", "steady")):
            if last:
                single = x["reps"] == 1 and x["sets"] == 1
                text, detail, say = "LAST ONE", (x.get("plan") if single else None) or what, "Last one in fifteen. Make it count."
                if noun == "TEST":
                    text, say = "THE TEST", "The test in fifteen. Pace it evenly."
                elif noun not in ("EFFORT",):
                    text = "LAST %s" % noun if len("LAST %s" % noun) <= 22 else "LAST ONE"
            elif last_set:
                text, detail, say = "LAST SET", what, "Last set in fifteen."
            elif x["rep"] == 1 and x["sets"] > 1:
                text, detail, say = "SET %d OF %d" % (x["set"], x["sets"]), x.get("plan") or what, \
                    "Set %s in fifteen." % words(x["set"])
            elif x["reps"] == 1:
                text = "GET READY" if noun == "EFFORT" else "%s NEXT" % noun
                detail, say = x.get("plan") or what, "%s in fifteen. %s" % (noun.capitalize(), said_what(s))
            else:
                text = "%s %d OF %d" % (noun, x["rep"], x["reps"])
                if len(text) > 22:
                    text = "%d OF %d" % (x["rep"], x["reps"])
                detail = (x.get("plan") or what) if x["rep"] == 1 else what
                say = "%s %s in fifteen." % (noun.capitalize(), words(x["rep"])) if x["rep"] > 1 else \
                    "First %s in fifteen. %s" % (noun.lower(), said_what(s))
            if len(detail) > 48:
                detail = what
            if x.get("ready"):
                text, detail, say = x["ready"]
            s.calls.append(Call("before", 15, text, detail, say))
        # The start.
        word = x.get("word")
        go = word or x.get("go") or {"sprint": "SPRINT!", "climb": "CLIMB!", "spin": "SPIN IT UP!"}.get(cue, "GO!")
        if last and ("LAST" in go or "FINAL" in go):
            text = go
            say = "Last one! Make it count."
        elif last:
            text = ("LAST ONE · " + go) if len("LAST ONE · " + go) <= 22 else "LAST ONE!"
            if word:
                text = ("LAST ONE · " + word) if len("LAST ONE · " + word) <= 22 else ("LAST " + word) if len("LAST " + word) <= 22 else "LAST ONE!"
            say = "Last one! Make it count."
        elif last_set and first_part:
            text = ("LAST SET · " + go) if len("LAST SET · " + go) <= 22 else "LAST SET!"
            say = "Last set! " + go.capitalize().rstrip("!") + "!"
        else:
            text = go
            if not word and x["reps"] >= 6 and x["sets"] >= 1 and d <= 60 and len("%s · %d OF %d" % (go.rstrip("!"), x["rep"], x["reps"])) <= 22:
                text = "%s · %d OF %d" % (go.rstrip("!"), x["rep"], x["reps"])
            say = go.capitalize().rstrip("!") + "!"
        if cue == "sprint" and s.cadence:
            detail = "Flat out from %d rpm, seated" % s.cadence
        elif cue == "sprint" or s.free and d <= 30:
            detail = "Everything you've got for %s" % length(d)
        elif s.free:
            detail = "As hard as you can hold, %s" % length(d)
        elif s.cadence:
            detail = "%s · %d rpm" % (level if not s.free else "Free", s.cadence)
        else:
            detail = "%s for %s" % (level.capitalize() if s.free else level, said_length(d)) if len(
                "%s for %s" % (level, said_length(d))) <= 48 else what
        s.calls.append(Call("at", 0, text, detail, say if (first_part or last) else None))
        # Through it.
        k0 = number + self.lines
        push = lambda line: line[2] or last
        next_work = nxt is not None and nxt.is_work
        if 25 <= d < 60:
            line = cycle(LAST if last else bank, k0)
            s.calls.append(Call("at", round(d / 2), line[0], line[1], None, None if push(line) else "info"))
        elif 60 <= d < 120:
            line = cycle(LAST if last else bank, k0)
            s.calls.append(Call("at", 30, line[0], line[1], "Dig in!" if last else None, None if push(line) else "info"))
            if not next_work:
                s.calls.append(Call("toGo", 10, "10 SECONDS!" if last else "10 SECONDS", "Empty the tank" if last else "Nearly there",
                                    "Ten seconds! Empty the tank!" if last else None))
        elif d >= 120:
            marks = []
            if d >= 240:
                marks.append((round(d / 2), ("HALFWAY", "Half of the last effort. Dig in" if last else "Hold it right there"),
                              "Halfway. Dig in." if last else "Halfway. Hold it."))
            left = 300
            while d >= 600 and left <= d - 150:
                if not any(abs(m[0] - (d - left)) < 45 for m in marks):
                    marks.append((d - left, ("%d MIN TO GO" % (left // 60), "The last of the work. Stay on it" if last else "Same steady pressure"),
                                  "%s minutes to go." % words(left // 60).capitalize()))
                left += 300
            for t, (text, detail), say in marks:
                s.calls.append(Call("at", t, text, detail, say))
            t, k = 60, 0
            while t <= d - 55:
                if not any(abs(m[0] - t) < 30 for m in marks):
                    if k == 0 and s.cadence:
                        s.calls.append(Call("at", t, "%d RPM" % s.cadence, "Hold the cadence. Round, even strokes", None, None if last else "info"))
                    else:
                        line = cycle(LAST if last and t > d / 2 else bank, k0 + k)
                        s.calls.append(Call("at", t, line[0], line[1], None, None if push(line) else "info"))
                    k += 1
                t += 90
            if next_work and nxt.group is not None and nxt.group == s.group and nxt.cadence and s.cadence \
                    and nxt.cadence != s.cadence:
                # The next part of the same effort changes cadence: say which, not a count-down.
                s.calls.append(Call("toGo", 30, "%d RPM NEXT" % nxt.cadence,
                                    "Lighter gear, quicker feet. Same power" if nxt.cadence > s.cadence
                                    else "Bigger gear, slower feet. Same power", None, "info"))
            else:
                s.calls.append(Call("toGo", 30, "30 SECONDS!" if last else "30 SECONDS",
                                    "The last 30 of the work. Hold it" if last else "Hold it to the end",
                                    "Thirty seconds! The last of the work!" if last else "Thirty seconds."))
            if not next_work:
                s.calls.append(Call("toGo", 10, "10 SECONDS!" if last else "10 SECONDS", "Empty the tank" if last else "Nearly there",
                                    "Ten seconds! Empty the tank!" if last else None))
        self.lines += 1

    def script_rest(self, i, s, prev, nxt, next_is_last):
        x = s.ctx
        if "own" in x and x["own"] is not None:
            own = x["own"]
            s.calls.append(Call("at", 3, own[0], own[1], own[2] if len(own) > 2 else None))
            lines = list(x.get("lines", []))
            t = 78
            while t <= s.secs - 30:
                line = lines.pop(0) if lines else cycle(REST, self.lines)
                self.lines += 1
                s.calls.append(Call("at", t, line[0], line[1], None, "info" if line[0] in ("RESET",) else None))
                t += 75
            return
        if s.secs < 45:
            return
        noun = x.get("noun", "EFFORT")
        riding = s.frm >= 60 and not x.get("between_sets")
        if riding:
            what = (s.label or "steady").lower()
            first = ("BACK TO STEADY", ("One %s left. %s until then" % (noun.lower(), length(s.secs))) if next_is_last
                     else "%s of %s until the next" % (length(s.secs), what), "Back to steady.")
        elif x.get("between_sets"):
            first = ("SET %d DONE" % x["set"], "%s easy before the next set" % length(s.secs).replace(" min", " minutes"),
                     "Set %s done. Spin easy." % words(x["set"]))
        elif next_is_last:
            first = ("ONE LEFT", "Recover well. The last is the big one", "One left. Recover well.")
        else:
            title = "%s %d DONE" % (noun, x["rep"])
            if len(title) > 22:
                title = "%d DONE" % x["rep"]
            first = (title, "Spin easy. %s to recover" % said_length(s.secs).capitalize(), "%s done. Spin easy." % (
                "%s %s" % (noun.capitalize(), words(x["rep"]))))
        if s.cadence:
            first = (first[0], "Spin easy at %d rpm" % s.cadence, first[2])
        if len(first[1]) > 48:
            first = (first[0], "Spin easy and recover", first[2])
        s.calls.append(Call("at", 3, *first))
        t = 78
        while t <= s.secs - 30:
            text, detail = cycle(self.bank if riding else REST, self.lines)
            self.lines += 1
            s.calls.append(Call("at", t, text, detail, None, "info" if text == "RESET" else None))
            t += 100 if riding else 75


def said_what(s):
    if s.free:
        return "%s, as hard as you can hold." % said_length(s.secs).capitalize()
    return "%s at %s percent." % (said_length(s.secs).capitalize(), words(int(s.top)))


# ----------------------------------------------------------------------------------------------------------------------
# Writing, exactly as WorkoutFile.encode writes


def number(x):
    r = round(x * 100) / 100
    return str(int(r)) if r == int(r) else repr(r)


def jstr(s):
    out = '"'
    for ch in s:
        if ch == '"':
            out += '\\"'
        elif ch == "\\":
            out += "\\\\"
        elif ch == "\n":
            out += "\\n"
        elif ch == "\t":
            out += "\\t"
        elif ch == "\r":
            out += "\\r"
        elif ord(ch) < 0x20:
            out += "\\u%04x" % ord(ch)
        else:
            out += ch
    return out + '"'


def jtime(t, always=False):
    if t != int(t):
        return number(t)
    s = int(t)
    if s < 60 and not always:
        return str(s)
    h, m, sec = s // 3600, (s % 3600) // 60, s % 60
    return '"%d:%02d:%02d"' % (h, m, sec) if h > 0 else '"%d:%02d"' % (m, sec)


def pair(k, v):
    return '"%s": %s' % (k, v)


DEFAULT_LABEL = {"warmup": "Warm up", "work": "Effort", "rest": "Easy", "steady": "Steady", "cooldown": "Cool down"}


def default_style(role, anchor, t):
    if anchor == "before":
        return "info"
    if role == "work":
        return "go" if anchor == "at" and t == 0 else "push"
    if role in ("rest", "cooldown"):
        return "relax"
    return "info"


def step_lines(s, indent):
    head = [pair("type", jstr(s.role)), pair("duration", jtime(s.secs, True))]
    if s.frm == s.to:
        head.append(pair("power", number(s.frm)))
    else:
        head += [pair("from", number(s.frm)), pair("to", number(s.to))]
    cue = s.cue or ("effort" if s.role == "work" else "steady")
    if cue != ("effort" if s.role == "work" else "steady"):
        head.append(pair("cue", jstr(cue)))
    if s.cadence:
        head.append(pair("cadence", str(s.cadence)))
    if s.zone:
        head.append(pair("heartZone", str(s.zone)))
    default = "Opener" if s.role == "warmup" and cue == "spin" else DEFAULT_LABEL[s.role]
    if s.label and s.label != default:
        head.append(pair("label", jstr(s.label)))
    if s.free is not None:
        head.append(pair("free", "true" if s.free else "false"))
    if not s.calls:
        head.append(pair("calls", "[]"))
        return [indent + "{ " + ", ".join(head) + " }"]
    out = [indent + "{", indent + "  " + ", ".join(head) + ",", indent + '  "calls": [']
    for k, c in enumerate(s.calls):
        parts = [pair({"at": "at", "toGo": "toGo", "before": "before"}[c.anchor], jtime(c.t))]
        style = c.style or default_style(s.role, c.anchor, c.t)
        if style != default_style(s.role, c.anchor, c.t):
            parts.append(pair("style", jstr(style)))
        parts.append(pair("text", jstr(c.text)))
        if c.detail is not None:
            parts.append(pair("detail", jstr(c.detail)))
        if c.say is not None:
            parts.append(pair("say", jstr(c.say)))
        out.append(indent + "    { " + ", ".join(parts) + " }" + ("," if k < len(s.calls) - 1 else ""))
    out += [indent + "  ]", indent + "}"]
    return out


def with_comma(lines):
    return lines[:-1] + [lines[-1] + ","]


def encode(w):
    lines = ["{"]
    head = [pair("format", jstr("bikar-workout")), pair("version", "1"), pair("id", jstr(w.id)), pair("name", jstr(w.name)),
            pair("focus", jstr(w.focus))]
    if w.summary:
        head.append(pair("summary", jstr(w.summary)))
    if w.note:
        head.append(pair("note", jstr(w.note)))
    head.append(pair("order", str(w.order)))
    lines += ["  " + h + "," for h in head]
    lines.append('  "steps": [')
    items = []
    i, steps = 0, w.steps
    while i < len(steps):
        s = steps[i]
        members = [j for j, t in enumerate(steps) if t.is_work and s.group is not None and t.group == s.group]
        if s.is_work and len(members) > 1:
            block = list(range(i, members[-1] + 1))
            out = ["    {", '      "type": "set",', '      "steps": [']
            inner = [step_lines(steps[j], "        ") for j in block]
            for k, x in enumerate(inner):
                out += with_comma(x) if k < len(inner) - 1 else x
            out += ["      ]", "    }"]
            items.append(out)
            i = members[-1] + 1
        else:
            assert not (s.role == "rest" and s.group is not None and i > 0 and steps[i - 1].group == s.group and
                        any(t.is_work and t.group == s.group for t in steps[i + 1:])), "%s: a rest inside a set" % w.id
            items.append(step_lines(s, "    "))
            i += 1
    for k, item in enumerate(items):
        lines += with_comma(item) if k < len(items) - 1 else item
    lines.append("  ],")
    text, detail, say = w.finish
    lines.append('  "finish": { ' + ", ".join([pair("text", jstr(text)), pair("detail", jstr(detail)), pair("say", jstr(say))]) + " }")
    lines.append("}")
    return "\n".join(lines) + "\n"


# ----------------------------------------------------------------------------------------------------------------------
# Checking, as the app's tests do


def check(w):
    problems = []
    starts, t = [], 0
    for s in w.steps:
        starts.append(t)
        t += s.secs
    total = t
    if total != w.minutes * 60:
        problems.append("lasts %d s, not %d min" % (total, w.minutes))
    if w.steps[0].role != "warmup" or w.steps[-1].role != "cooldown" or w.steps[-1].secs < 180:
        problems.append("must warm up first and cool down (3 min or more) last")
    cues = []
    for i, s in enumerate(w.steps):
        for c in s.calls:
            if c.anchor == "at":
                at = starts[i] + c.t if (c.t == 0 or c.t < s.secs - 2) else None
            elif c.anchor == "toGo":
                at = starts[i] + s.secs - c.t if c.t <= s.secs - 3 else None
            else:
                at = starts[i] - c.t
            if at is None or at <= 0 or at > total:
                problems.append("step %d: %s doesn't fit" % (i + 1, c.text))
                continue
            cues.append((at, i, c))
            if len(c.text) > 22:
                problems.append("%r is over 22 characters" % c.text)
            if c.detail and len(c.detail) > 48:
                problems.append("%r is over 48 characters" % c.detail)
            if c.say and len(c.say) > 110:
                problems.append("%r is over 110 characters" % c.say)
        if s.cadence and not any(str(s.cadence) in (c.text + " " + (c.detail or "")) for c in s.calls):
            problems.append("step %d asks for %d rpm and nothing says so" % (i + 1, s.cadence))
        if s.role == "work" and not any(c.anchor == "at" and c.t == 0 for c in s.calls):
            problems.append("step %d: nothing said as the effort starts" % (i + 1))
        if not (30 <= s.frm <= 200 and 30 <= s.to <= 200):
            problems.append("step %d: a target out of range" % (i + 1))
    cues.sort(key=lambda x: x[0])
    times = [c[0] for c in cues] + [total]
    for a, b in zip(cues, cues[1:]):
        if b[0] - a[0] < 12:
            problems.append("%r at %d and %r at %d are under 12 s apart" % (a[2].text, a[0], b[2].text, b[0]))
    prev = 0
    for t in times:
        if t - prev > 150:
            problems.append("quiet for %d s from %d" % (t - prev, prev))
        prev = t
    if not cues or cues[0][0] > 5 or w.steps[cues[0][1]].role != "warmup":
        problems.append("doesn't open with the warm-up")
    if sum(1 for c in cues if w.steps[c[1]].role == "warmup") < 3:
        problems.append("fewer than three lines in the warm-up")
    last = max(i for i, s in enumerate(w.steps) if s.is_work)
    go = [c for c in w.steps[last].calls if c.anchor == "at" and c.t == 0]
    if not go or not ("LAST" in go[0].text or "FINAL" in go[0].text):
        problems.append("the last effort starts with %r" % (go[0].text if go else None))
    for p in problems:
        print("%s: %s" % (w.id, p))
    return not problems


# ----------------------------------------------------------------------------------------------------------------------
# The sessions

def library():
    out = []

    def add(w):
        try:
            out.append(w.build())
        except AssertionError as e:
            print("NOT BUILT: %s" % e)

    # Recovery ------------------------------------------------------------------------------------------------------
    add(Workout("recovery-45-easy", "Easy Does It", "recovery", 45, "Easy spinning with four light spin-ups",
                "A gentle ride that clears tired legs without adding fatigue.")
        .warmup(6, ("Easy all the way today. No hurry", "Easy all the way today. Nothing to prove."),
                ("THE PLAN", "Easy spinning, four light spin-ups", "Easy spinning, with four light spin-ups along the way."), to=60, openers=0)
        .steady(900, 55, "Easy", ("EASY SPIN", "55%. As easy as it looks", "Easy spin. As easy as it looks."),
                [("BREATHE", "In through the nose if you can"), ("WHY IT HELPS", "Blood through the legs clears the ache"),
                 ("RELAX", "Loose grip, low shoulders")])
        .efforts(4, 60, 62, 240, 52, label="Spin-up", noun="SPIN-UP", kind="cadence", cue="spin", cadence=105,
                 plan="1 min at 105 rpm. Light pressure", rest_label="Easy")
        .cooldown(("COOL DOWN", "Legs flushed. That's the job done", "Cool down. Legs flushed, job done."),
                  ("Easy days make the hard ones work", "Easy days are what make the hard ones work."),
                  ("RIDE COMPLETE", "Easy Does It · legs refreshed", "Ride complete. Legs refreshed.")))

    add(Workout("recovery-45", "Loose Legs", "recovery", 45, "Easy riding with three quick-feet blocks",
                "Quick, light pedalling keeps the legs supple on a day off the hard stuff.")
        .warmup(6, ("Loose legs today. Light and easy", "Warm up easy. Loose legs today."),
                ("THE PLAN", "Easy riding, three blocks of quick feet", "Easy riding, with three blocks of quick feet."), to=60, openers=0)
        .steady(540, 55, "Easy", ("EASY", "55%. Conversation pace", "Easy now. Conversation pace."))
        .efforts(3, 120, 60, 360, 52, label="Quick feet", noun="BLOCK", kind="cadence", cue="spin", cadence=105,
                 plan="2 min at 105 rpm. Feather-light", rest_label="Easy")
        .cooldown(("COOL DOWN", "Supple legs. Nothing more needed", "Cool down. Supple legs, nothing more needed."),
                  ("Quick feet keep the legs supple", "Quick feet keep tired legs supple."),
                  ("RIDE COMPLETE", "Loose Legs · easy day done", "Ride complete. Easy day done.")))

    add(Workout("recovery-60", "Sunday Paper", "recovery", 60, "An easy hour with five short spin-ups",
                "An hour of easy spinning: long enough to feel better, easy enough to cost nothing.")
        .warmup(8, ("An easy hour. Settle in", "Warm up easy. An easy hour today."),
                ("THE PLAN", "Easy hour, five short spin-ups", "An easy hour, with five short spin-ups."), to=60, openers=0)
        .steady(1260, 56, "Easy", ("EASY HOUR", "56%. You could read the paper", "Easy now. You could read the paper at this pace."),
                [("WHY IT HELPS", "Easy miles help you recover"), ("BREATHE", "Slow and calm")])
        .efforts(5, 20, 70, 300, 54, label="Spin-up", noun="SPIN-UP", kind="cadence", cue="spin", cadence=110,
                 plan="20 s at 110 rpm. Quick, not hard", rest_label="Easy")
        .cooldown(("COOL DOWN", "An easy hour, done right", "Cool down. An easy hour, done right."),
                  ("Recovery is when the fitness lands", "Recovery is when the fitness from hard days lands."),
                  ("RIDE COMPLETE", "Sunday Paper · an easy hour", "Ride complete. An easy hour.")))

    add(Workout("recovery-30-flush", "Flush", "recovery", 30, "Easy riding with three 1 min high-cadence flushes",
                "Short and easy: high-cadence flushes move tired blood without loading the legs.")
        .warmup(5, ("Short and easy. Three flushes", "Warm up easy. Short and easy today."),
                ("THE PLAN", "Easy riding, three high-cadence flushes", "Easy riding, with three high-cadence flushes."), to=58, openers=0)
        .steady(300, 54, "Easy", ("EASY", "54%. Barely any pressure", "Easy now. Barely any pressure."))
        .efforts(3, 60, 58, 180, 52, label="Flush", noun="FLUSH", kind="cadence", cue="spin", cadence=110,
                 plan="1 min at 110 rpm. Feather-light", rest_label="Easy")
        .cooldown(("COOL DOWN", "Flushed out. Easy now", "Cool down. Flushed out."),
                  ("Fresh legs for the next hard day", "That's fresh legs for the next hard day."),
                  ("RIDE COMPLETE", "Flush · legs cleared", "Ride complete. Legs cleared.")))

    # Endurance -----------------------------------------------------------------------------------------------------
    add(Workout("endurance-45", "Base Miles", "endurance", 45, "Steady endurance with three 1 min tempo lifts",
                "A short, steady ride that adds to your aerobic base when time is tight.")
        .warmup(7, ("Base miles today. Steady and easy", "Warm up easy. Steady base miles today."),
                ("SETTLE IN", "Endurance next: steady, all-day pace", "Endurance next. Steady, all-day pace."), openers=0)
        .steady(540, 68, "Endurance", ("ENDURANCE", "68%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Steady riding builds your aerobic base"), ("DRINK", "Little and often")])
        .efforts(3, 60, 85, 360, 68, label="Tempo lift", noun="LIFT", kind="tempo",
                 plan="1 min at 85%. A gentle lift", rest_label="Endurance")
        .cooldown(("COOL DOWN", "Base miles in the bank", "Cool down. Base miles in the bank."),
                  ("Every steady mile builds the base", "Every steady mile builds the base everything sits on."),
                  ("RIDE COMPLETE", "Base Miles · 45 steady minutes", "Ride complete. Forty-five steady minutes.")))

    add(Workout("endurance-60-z2", "Easy Engine", "endurance", 60, "40 min in heart zone 2 with four cadence lifts",
                "Riding by heart rate keeps the easy days easy, however tired or fresh you are.")
        .warmup(8, ("A steady hour by heart rate today", "Warm up easy. A steady hour by heart rate today."),
                ("HEART ZONE 2", "The power moves to keep you in zone 2", "Zone two next. The power moves to keep you there."), openers=0)
        .steady(1200, 66, "Endurance", ("ZONE 2", "Heart zone 2 · easy and chatty", "Zone two now. Easy and chatty."),
                [("HOW IT WORKS", "Heart too high? The power eases off"), ("NO STRAP?", "Then it rides at 66%: all-day pace"),
                 ("DRINK", "Little and often"), ("WHY ZONE 2", "Easy hours build the aerobic engine")], zone=2)
        .efforts(4, 30, 75, 120, 66, label="Cadence lift", noun="LIFT", kind="cadence", cadence=100, rest_label="Endurance",
                 plan="30 s at 100 rpm. Light, quick")
        .steady(840, 66, "Endurance", ("BACK TO ZONE 2", "Heart zone 2 to the end", "Back to zone two."), zone=2)
        .cooldown(("COOL DOWN", "An hour on the aerobic engine", "Cool down. An hour on the aerobic engine."),
                  ("Easy by heart rate keeps easy days easy", "Riding by heart rate keeps the easy days easy."),
                  ("RIDE COMPLETE", "Easy Engine · zone 2 hour", "Ride complete. A zone two hour.")))

    add(Workout("endurance-60-fartlek", "Speed Play", "endurance", 60, "Endurance with six short changes of pace",
                "Steady riding broken up by short lifts in pace: an endurance hour that never goes stale.")
        .warmup(8, ("Endurance, with some speed play", "Warm up easy. Endurance with some speed play."),
                ("THE PLAN", "Steady riding, six changes of pace", "Steady riding, with six changes of pace."), openers=0)
        .steady(300, 68, "Endurance", ("ENDURANCE", "68%: settle into a rhythm", "Endurance now."))
        .efforts(6, 90, 88, 240, 68, label="Lift", noun="LIFT", kind="tempo", rest_label="Endurance",
                 plan="90 s at 88%. Up a gear, then back")
        .steady(420, 68, "Endurance", ("BACK TO STEADY", "68% to the end of the hour", "Back to steady."))
        .cooldown(("COOL DOWN", "Six lifts and a steady hour", "Cool down. Six lifts and a steady hour."),
                  ("Changes of pace keep long rides sharp", "Changes of pace keep the long rides sharp."),
                  ("RIDE COMPLETE", "Speed Play · six lifts done", "Ride complete. Six lifts done.")))

    add(Workout("endurance-75", "Country Lanes", "endurance", 75, "Endurance with three 3 min tempo lifts",
                "A long steady ride with a few firmer stretches, like rolling country lanes.")
        .warmup(8, ("Country lanes today. Easy start", "Warm up easy. Country lanes today."),
                ("SETTLE IN", "Long and steady, three tempo lifts", "Long and steady, with three tempo lifts."), openers=0)
        .steady(900, 68, "Endurance", ("ENDURANCE", "68%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Long steady rides build endurance"), ("DRINK", "Every ten minutes or so")])
        .efforts(3, 180, 82, 600, 68, label="Tempo", noun="LIFT", kind="tempo", rest_label="Endurance",
                 plan="3 min at 82%. A rolling lane")
        .steady(480, 68, "Endurance", ("STEADY HOME", "68% to the cool-down", "Steady home now."))
        .cooldown(("COOL DOWN", "75 minutes of country lanes", "Cool down. Seventy-five minutes of country lanes."),
                  ("Long and steady makes you last", "Long and steady is what makes you last."),
                  ("RIDE COMPLETE", "Country Lanes · 75 minutes", "Ride complete. Seventy-five minutes.")))

    add(Workout("endurance-90-cad", "Smooth Operator", "endurance", 90, "Endurance with cadence drills every 10 minutes",
                "Ninety steady minutes, with drills that keep your pedalling smooth as you tire.")
        .warmup(9, ("90 steady minutes with drills", "Warm up easy. Ninety steady minutes with drills."),
                ("SETTLE IN", "Endurance with a drill every 10 min", "Endurance next, with a drill every ten minutes."), openers=0)
        .steady(600, 68, "Endurance", ("ENDURANCE", "68%: steady, all-day pace", "Endurance now."))
        .efforts(6, 60, 70, 540, 68, label="Cadence drill", noun="DRILL", kind="cadence", cadence=110, rest_label="Endurance",
                 plan="1 min at 110 rpm. Smooth, no bounce")
        .steady(360, 68, "Endurance", ("STEADY HOME", "Endurance to the cool-down", "Steady home now."))
        .cooldown(("COOL DOWN", "90 minutes, still pedalling smoothly", "Cool down. Ninety minutes and still smooth."),
                  ("Smooth pedalling saves energy late on", "Smooth pedalling saves energy when you're tired."),
                  ("RIDE COMPLETE", "Smooth Operator · 90 minutes", "Ride complete. Ninety smooth minutes.")))

    add(Workout("endurance-120-steady", "The Distance", "endurance", 120, "Two hours of endurance with short spin-ups",
                "Two steady hours: the long, patient work that builds an aerobic engine.")
        .warmup(10, ("Two steady hours. Start gently", "Warm up easy. Two steady hours today."),
                ("SETTLE IN", "Endurance with a spin-up every 15 min", "Endurance next, with a spin-up every fifteen minutes."), openers=0)
        .steady(900, 68, "Endurance", ("ENDURANCE", "68%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Long steady rides build endurance"), ("DRINK", "Every ten minutes or so"),
                 ("EAT", "Start eating early on long rides")])
        .efforts(6, 30, 75, 870, 68, label="Spin-up", noun="SPIN-UP", kind="cadence", cue="spin", cadence=110, rest_label="Endurance",
                 plan="30 s at 110 rpm. Quick, light")
        .steady(480, 68, "Endurance", ("STEADY HOME", "68% to the cool-down", "Steady home now."))
        .cooldown(("COOL DOWN", "Two hours in the saddle. Superb", "Cool down. Two hours in the saddle."),
                  ("Long rides build the engine", "Long rides build the engine everything runs on."),
                  ("RIDE COMPLETE", "The Distance · two hours", "Ride complete. Two hours, done.")))

    add(Workout("endurance-120-finish", "Fast Finish", "endurance", 120, "100 min endurance, then 12 min tempo",
                "Long and steady, then firmer when you're tired: practice for the end of a long day.")
        .warmup(10, ("Two hours. The sting's at the end", "Warm up easy. Two hours, with the sting at the end."),
                ("SETTLE IN", "Endurance first. Tempo at the end", "Endurance first. The tempo comes at the end."), openers=0)
        .steady(5400, 68, "Endurance", ("ENDURANCE", "68%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Tempo on tired legs is race practice"), ("DRINK", "Every ten minutes or so"),
                 ("EAT", "Start eating early on long rides")],
                outro=("TEMPO SOON", "12 min at 82% to finish", "Tempo soon. Twelve minutes to finish."))
        .efforts(1, 720, 82, label="Tempo", noun="TEMPO", kind="tempo", plan="12 min at 82%. Strong to the end")
        .cooldown(("COOL DOWN", "A fast finish on tired legs", "Cool down. A fast finish on tired legs."),
                  ("Strength when tired wins long days", "Strength when you're tired is what wins long days."),
                  ("RIDE COMPLETE", "Fast Finish · two hours", "Ride complete. Two hours with a fast finish.")))

    add(Workout("endurance-150", "Long Weekend", "endurance", 150, "Two and a half hours of endurance with tempo touches",
                "A big weekend ride indoors: steady endurance with a few firmer touches to stay switched on.")
        .warmup(12, ("A long one. Settle in early", "Warm up easy. A long one today, so settle in early."),
                ("SETTLE IN", "Endurance, tempo touches every 20 min", "Endurance next, with tempo every twenty minutes."), openers=0)
        .steady(960, 67, "Endurance", ("ENDURANCE", "67%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Long rides build endurance"), ("DRINK", "Every ten minutes or so"),
                 ("EAT", "A bite every half hour")])
        .efforts(6, 120, 80, 1080, 67, label="Tempo", noun="TOUCH", kind="tempo", rest_label="Endurance",
                 plan="2 min at 80%. Firm, then back")
        .steady(780, 67, "Endurance", ("STEADY HOME", "67% to the cool-down", "Steady home now."))
        .cooldown(("COOL DOWN", "Two and a half hours. Huge", "Cool down. Two and a half hours. Huge."),
                  ("Long days build the deepest base", "Long days build the deepest base there is."),
                  ("RIDE COMPLETE", "Long Weekend · 2½ hours", "Ride complete. Two and a half hours.")))

    add(Workout("endurance-180", "Century Prep", "endurance", 180, "Three hours of endurance with a spin-up every half hour",
                "Three hours in the saddle: the time on the bike a long sportive asks for.")
        .warmup(12, ("Three hours. Start very easy", "Warm up easy. Three hours today. Start very easy."),
                ("SETTLE IN", "Endurance, a spin-up every 30 min", "Endurance next, with a spin-up every half hour."), openers=0)
        .steady(1680, 66, "Endurance", ("ENDURANCE", "66%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Hours in the saddle build endurance"), ("DRINK", "Every ten minutes or so"),
                 ("EAT", "A bite every half hour")])
        .efforts(5, 60, 72, 1740, 66, label="Spin-up", noun="SPIN-UP", kind="cadence", cue="spin", cadence=105, rest_label="Endurance",
                 plan="1 min at 105 rpm. Wake the legs")
        .steady(420, 66, "Endurance", ("STEADY HOME", "66% to the cool-down", "Steady home now."))
        .cooldown(("COOL DOWN", "Three hours in the saddle", "Cool down. Three hours in the saddle."),
                  ("Big days make long events feel short", "Big days like this make long events feel short."),
                  ("RIDE COMPLETE", "Century Prep · three hours", "Ride complete. Three hours.")))

    # Tempo ---------------------------------------------------------------------------------------------------------
    add(Workout("tempo-30", "Cruise Control", "tempo", 30, "15 min of tempo in one go",
                "A short tempo block: firm, steady pressure that builds strength without wrecking you.")
        .warmup(8, ("One tempo block today", "Warm up easy. One tempo block today."),
                ("THE PLAN", "15 min at 82%. Firm and steady", "Fifteen minutes at tempo. Firm and steady."))
        .efforts(1, 900, 82, label="Tempo", noun="TEMPO", kind="tempo", plan="15 min at 82%. Settle in early")
        .cooldown(("COOL DOWN", "15 minutes of tempo. Well held", "Cool down. Fifteen minutes of tempo."),
                  ("Tempo builds strength for long efforts", "Tempo builds the strength for long efforts."),
                  ("WORKOUT COMPLETE", "Cruise Control · 15 min tempo", "Workout complete. Fifteen minutes of tempo.")))

    add(Workout("tempo-45-steps", "Tempo Steps", "tempo", 45, "Tempo blocks of 6, 8 and 10 min at 78, 82 and 86%",
                "Three tempo blocks, each longer and firmer: a gentle climb in effort.")
        .warmup(7, ("Three tempo steps today", "Warm up easy. Three tempo steps today."),
                ("THE PLAN", "6, 8, then 10 min, each a step up", "Six, eight, then ten minutes, each a step up."), openers=0)
        .efforts(1, 360, 78, label="Tempo", noun="STEP", kind="tempo", plan="6 min at 78%. The first step")
        .rest(120, 55, ("STEP 1 DONE", "Two minutes easy", "Step one done."))
        .efforts(1, 480, 82, label="Tempo", noun="STEP", kind="tempo", plan="8 min at 82%. The middle step")
        .rest(120, 55, ("ONE LEFT", "The longest step is next", "One left. The longest is next."))
        .efforts(1, 600, 86, label="Tempo", noun="STEP", kind="tempo", plan="10 min at 86%. The top step")
        .cooldown(("COOL DOWN", "Three steps climbed", "Cool down. Three steps climbed."),
                  ("Firmer as you tire: real strength", "Getting firmer as you tire builds real strength."),
                  ("WORKOUT COMPLETE", "Tempo Steps · top step reached", "Workout complete. Top step reached.")))

    add(Workout("tempo-60", "The Ticker", "tempo", 60, "3 × 12 min tempo, 3 min easy between",
                "Three solid tempo blocks: the steady strength that carries you through long rides.")
        .warmup(8, ("Three 12-minute tempo blocks", "Warm up easy. Three twelve-minute tempo blocks today."),
                ("THE PLAN", "12 min at 83%, 3 min easy. Three times", "Twelve minutes at tempo, three easy, three times."))
        .efforts(3, 720, 83, 180, 55, label="Tempo", noun="BLOCK", kind="tempo", plan="12 min at 83%. Firm, not frantic")
        .cooldown(("COOL DOWN", "36 minutes of tempo. Solid", "Cool down. Thirty-six minutes of tempo."),
                  ("Tempo makes steady riding stronger", "Tempo makes your steady riding stronger."),
                  ("WORKOUT COMPLETE", "The Ticker · 3 × 12 tempo", "Workout complete. Three tempo blocks.")))

    add(Workout("tempo-60-heavy", "Heavy Tempo", "tempo", 60, "4 × 8 min tempo at 70 rpm, 3 min easy between",
                "Tempo at a low cadence builds the muscular strength to push big gears for a long time.")
        .warmup(8, ("Heavy tempo: low cadence, firm pace", "Warm up easy. Heavy tempo today: low cadence."),
                ("THE PLAN", "8 min at 82% and 70 rpm. Four times", "Eight minutes at tempo and seventy rpm, four times."))
        .efforts(4, 480, 82, 180, 55, label="Heavy tempo", noun="BLOCK", kind="climb", cadence=70,
                 plan="8 min at 82%, 70 rpm. Stay seated", rest_cadence=95)
        .cooldown(("COOL DOWN", "Four heavy blocks. Strong legs", "Cool down. Four heavy blocks."),
                  ("Low cadence builds pedalling strength", "Low cadence work builds pedalling strength."),
                  ("WORKOUT COMPLETE", "Heavy Tempo · four blocks", "Workout complete. Four heavy blocks.")))

    add(Workout("tempo-90", "Long Cruise", "tempo", 90, "2 × 25 min tempo, 5 min easy between",
                "Two long tempo blocks for riders building toward long events.")
        .warmup(10, ("Two long tempo blocks today", "Warm up easy. Two long tempo blocks today."),
                ("THE PLAN", "25 min at 80%, twice", "Twenty-five minutes at tempo, twice."))
        .efforts(2, 1500, 80, 300, 55, label="Tempo", noun="BLOCK", kind="tempo", plan="25 min at 80%. Settle in")
        .steady(900, 66, "Endurance", ("ENDURANCE", "66%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "50 minutes of tempo. Big work", "Cool down. Fifty minutes of tempo."),
                  ("Long tempo builds race-day stamina", "Long tempo builds stamina for race day."),
                  ("WORKOUT COMPLETE", "Long Cruise · 2 × 25 tempo", "Workout complete. Two long tempo blocks.")))

    add(Workout("tempo-120", "All Day Pace", "tempo", 120, "3 × 20 min tempo inside two hours of endurance",
                "Two hours with an hour of tempo in them: strength and stamina in one long session.")
        .warmup(10, ("Two hours, an hour of it tempo", "Warm up easy. Two hours today, an hour of it tempo."),
                ("SETTLE IN", "Endurance first, then three tempo blocks", "Endurance first, then three tempo blocks."), openers=0)
        .steady(900, 67, "Endurance", ("ENDURANCE", "67%: all-day pace", "Endurance now."))
        .efforts(3, 1200, 80, 300, 62, label="Tempo", noun="BLOCK", kind="tempo", plan="20 min at 80%. Firm and steady")
        .steady(1200, 66, "Endurance", ("ENDURANCE", "66% to the cool-down", "Endurance now. Steady home."))
        .cooldown(("COOL DOWN", "An hour of tempo in two. Superb", "Cool down. An hour of tempo in two hours."),
                  ("Tempo on long days builds stamina", "Tempo on long days builds deep stamina."),
                  ("WORKOUT COMPLETE", "All Day Pace · 3 × 20 tempo", "Workout complete. Three tempo blocks.")))

    # Sweet spot ----------------------------------------------------------------------------------------------------
    add(Workout("ss-20", "Quick Fix", "sweet-spot", 20, "10 min of sweet spot in a short session",
                "When twenty minutes is all there is: one block just under threshold.")
        .warmup(5, ("One sweet spot block. Short and good", "Warm up easy. One sweet spot block today."),
                ("THE PLAN", "10 min at 90%. Hard but controlled", "Ten minutes at ninety percent."), openers=0)
        .efforts(1, 600, 90, label="Sweet spot", noun="BLOCK", kind="sweet", plan="10 min at 90%. Controlled start")
        .cooldown(("COOL DOWN", "Ten minutes of sweet spot. Done", "Cool down. Ten minutes of sweet spot."),
                  ("Short sessions still add up", "Short sessions like this still add up."),
                  ("WORKOUT COMPLETE", "Quick Fix · 10 min sweet spot", "Workout complete. A quick fix.")))

    add(Workout("ss-45", "Golden Pair", "sweet-spot", 45, "2 × 12 min sweet spot, 4 min easy between",
                "Two solid sweet spot blocks: a lot of benefit for a session that fits a lunch hour.")
        .warmup(8, ("Two 12-minute sweet spot blocks", "Warm up easy. Two twelve-minute sweet spot blocks."),
                ("SWEET SPOT", "90%: hard but controlled", "Sweet spot is hard but controlled."))
        .efforts(2, 720, 90, 240, 55, label="Sweet spot", noun="BLOCK", kind="sweet", plan="12 min at 90%. No heroics")
        .cooldown(("COOL DOWN", "24 minutes of sweet spot", "Cool down. Twenty-four minutes of sweet spot."),
                  ("Sweet spot: big gains, little fatigue", "Sweet spot gives big gains for little fatigue."),
                  ("WORKOUT COMPLETE", "Golden Pair · 2 × 12", "Workout complete. Two golden blocks.")))

    add(Workout("ss-45-spin", "Sweet and Spun", "sweet-spot", 45, "3 × 8 min sweet spot at 100 rpm, 3 min easy between",
                "Sweet spot at a quick cadence: hard work for the heart and lungs, kinder on the legs.")
        .warmup(8, ("Sweet spot at a quick cadence", "Warm up easy. Sweet spot at a quick cadence today."),
                ("THE PLAN", "8 min at 89% and 100 rpm. Three times", "Eight minutes at eighty-nine percent and a hundred rpm."))
        .efforts(3, 480, 89, 180, 55, label="Sweet spot", noun="BLOCK", kind="cadence", cadence=100,
                 plan="8 min at 89%, 100 rpm. Light feet")
        .cooldown(("COOL DOWN", "Three quick sweet spot blocks", "Cool down. Three quick sweet spot blocks."),
                  ("Quick cadence spares the legs", "A quick cadence spares the legs for tomorrow."),
                  ("WORKOUT COMPLETE", "Sweet and Spun · three blocks", "Workout complete. Sweet and spun.")))

    add(Workout("ss-60-2x20", "Syrup", "sweet-spot", 60, "2 × 20 min sweet spot, 5 min easy between",
                "Two long sweet spot blocks: the classic way to raise your threshold without burning out.")
        .warmup(8, ("Two 20-minute sweet spot blocks", "Warm up easy. Two twenty-minute sweet spot blocks."),
                ("THE PLAN", "20 min at 88%, twice", "Twenty minutes at eighty-eight percent, twice."))
        .efforts(2, 1200, 88, 300, 55, label="Sweet spot", noun="BLOCK", kind="sweet", plan="20 min at 88%. Patient start")
        .cooldown(("COOL DOWN", "40 minutes of sweet spot. Big", "Cool down. Forty minutes of sweet spot."),
                  ("Long sweet spot raises your threshold", "Long sweet spot blocks raise your threshold."),
                  ("WORKOUT COMPLETE", "Syrup · 2 × 20 sweet spot", "Workout complete. Two long blocks.")))

    add(Workout("ss-75", "Molasses", "sweet-spot", 75, "3 × 15 min sweet spot, 5 min easy between",
                "Three long sweet spot blocks: a big, steady dose of threshold-building work.")
        .warmup(9, ("Three 15-minute sweet spot blocks", "Warm up easy. Three fifteen-minute sweet spot blocks."),
                ("THE PLAN", "15 min at 90%, three times", "Fifteen minutes at ninety percent, three times."))
        .efforts(3, 900, 90, 300, 55, label="Sweet spot", noun="BLOCK", kind="sweet", plan="15 min at 90%. Even pace")
        .cooldown(("COOL DOWN", "45 minutes of sweet spot", "Cool down. Forty-five minutes of sweet spot."),
                  ("Big sweet spot days lift everything", "Big sweet spot days lift everything."),
                  ("WORKOUT COMPLETE", "Molasses · 3 × 15", "Workout complete. Three long blocks.")))

    add(Workout("ss-75-rise", "Rising Tide", "sweet-spot", 75, "3 × 14 min, each rising from 86 to 94%",
                "Blocks that rise slowly through sweet spot teach you to hold steady as it gets harder.")
        .warmup(9, ("Three rising blocks today", "Warm up easy. Three rising blocks today."),
                ("THE PLAN", "14 min from 86 to 94%. Three times", "Fourteen minutes rising from eighty-six to ninety-four percent."))
        .efforts(3, 840, ramp=(86, 94), off=300, off_power=55, label="Rising", noun="BLOCK", kind="sweet",
                 plan="14 min from 86 to 94%. Rise with it")
        .cooldown(("COOL DOWN", "Three rising tides ridden", "Cool down. Three rising tides ridden."),
                  ("Holding steady as it rises: strength", "Holding steady as it gets harder builds strength."),
                  ("WORKOUT COMPLETE", "Rising Tide · three blocks", "Workout complete. Three rising blocks.")))

    add(Workout("ss-90-comb", "Honeycomb", "sweet-spot", 90, "4 × 12 min sweet spot, 4 min easy between, then endurance",
                "Four sweet spot blocks with steady riding after: a big training day that's still controlled.")
        .warmup(10, ("Four 12-minute sweet spot blocks", "Warm up easy. Four twelve-minute sweet spot blocks."),
                ("THE PLAN", "12 min at 90%, four times", "Twelve minutes at ninety percent, four times."))
        .efforts(4, 720, 90, 240, 55, label="Sweet spot", noun="BLOCK", kind="sweet", plan="12 min at 90%. Controlled start")
        .steady(540, 66, "Endurance", ("ENDURANCE", "66%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "48 minutes of sweet spot", "Cool down. Forty-eight minutes of sweet spot."),
                  ("Volume at sweet spot builds threshold", "Volume at sweet spot builds threshold."),
                  ("WORKOUT COMPLETE", "Honeycomb · 4 × 12", "Workout complete. Four blocks.")))

    # Threshold -----------------------------------------------------------------------------------------------------
    add(Workout("thr-30", "Straight Line", "threshold", 30, "One 12 min block at threshold",
                "A single threshold block: short session, real work.")
        .warmup(8, ("One threshold block today", "Warm up easy. One threshold block today."),
                ("THRESHOLD", "On the limit, but holding. Pace it evenly", "Threshold is right on the limit. Pace it evenly."))
        .efforts(1, 720, 100, label="Threshold", noun="BLOCK", kind="threshold", plan="12 min at 100%. Even from the start")
        .cooldown(("COOL DOWN", "12 minutes at threshold. Strong", "Cool down. Twelve minutes at threshold."),
                  ("A higher threshold lifts everything", "A higher threshold lifts everything."),
                  ("WORKOUT COMPLETE", "Straight Line · 12 at threshold", "Workout complete. Twelve at threshold.")))

    add(Workout("thr-45-steps", "Climbing the Wall", "threshold", 45, "3 × 9 min, each 3 min at 95, 100 and 105%",
                "Blocks that step up through threshold teach you to push on when it gets harder.")
        .warmup(6, ("Three blocks that climb through threshold", "Warm up easy. Three blocks that climb through threshold."),
                ("THE PLAN", "3 min at 95, 100, then 105%. Three times", "Three minutes each at ninety-five, a hundred and a hundred and five."))
        .efforts(3, 0, off=180, off_power=55, noun="BLOCK", kind="threshold",
                 pattern=[(180, 95, "Under", None, None), (180, 100, "Threshold", None, "STEP UP"), (180, 105, "Over", None, "TOP STEP")],
                 plan="9 min: 95, 100, then 105%")
        .cooldown(("COOL DOWN", "Three walls climbed", "Cool down. Three walls climbed."),
                  ("Pushing on as it rises builds grit", "Pushing on as it gets harder builds grit."),
                  ("WORKOUT COMPLETE", "Climbing the Wall · done", "Workout complete. Three walls climbed.")))

    add(Workout("thr-60", "The Tightrope", "threshold", 60, "3 × 10 min at 98%, 5 min easy between",
                "Three threshold blocks: the core session for raising the power you can hold.")
        .warmup(9, ("Three 10-minute threshold blocks", "Warm up easy. Three ten-minute threshold blocks."),
                ("THRESHOLD", "98%: on the limit, holding", "Threshold today. On the limit, but holding."))
        .efforts(3, 600, 98, 300, 55, label="Threshold", noun="BLOCK", kind="threshold", plan="10 min at 98%. Even pace")
        .cooldown(("COOL DOWN", "30 minutes at threshold", "Cool down. Thirty minutes at threshold."),
                  ("Threshold work raises your ceiling", "Threshold work raises the power you can hold."),
                  ("WORKOUT COMPLETE", "The Tightrope · 3 × 10", "Workout complete. Three blocks on the tightrope.")))

    add(Workout("thr-60-floats", "Floats", "threshold", 60, "3 × 8 min at 95% with a 30 s surge every 2 min",
                "Threshold blocks broken by surges: practice for holding on after an attack.")
        .warmup(9, ("Threshold blocks with surges in them", "Warm up easy. Threshold blocks with surges in them."),
                ("THE PLAN", "90 s at 95%, 30 s at 115%. Four times", "Ninety seconds at threshold, thirty seconds over, four times."))
        .efforts(3, 0, off=300, off_power=55, noun="BLOCK", kind="threshold",
                 pattern=[(90, 95, "Float", None, None), (30, 115, "Surge", None, "SURGE!")] * 4,
                 plan="8 min: 90 s at 95%, 30 s at 115%")
        .steady(480, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "Twelve surges, held every time", "Cool down. Twelve surges, held every time."),
                  ("Recovering at threshold wins races", "Recovering at threshold is what wins races."),
                  ("WORKOUT COMPLETE", "Floats · three blocks", "Workout complete. Three blocks of floats.")))

    add(Workout("thr-75-3x15", "The Long Edge", "threshold", 75, "3 × 15 min at 95%, 5 min easy between",
                "Long blocks just under threshold: the work that makes an hour at your limit possible.")
        .warmup(9, ("Three 15-minute blocks near threshold", "Warm up easy. Three fifteen-minute blocks near threshold."),
                ("THE PLAN", "15 min at 95%, three times", "Fifteen minutes at ninety-five percent, three times."))
        .efforts(3, 900, 95, 300, 55, label="Threshold", noun="BLOCK", kind="threshold", plan="15 min at 95%. Patient start")
        .cooldown(("COOL DOWN", "45 minutes on the edge", "Cool down. Forty-five minutes on the edge."),
                  ("Long threshold blocks build stamina", "Long threshold blocks build stamina at your limit."),
                  ("WORKOUT COMPLETE", "The Long Edge · 3 × 15", "Workout complete. Three long blocks.")))

    add(Workout("thr-90", "Hour of Power", "threshold", 90, "4 × 12 min at 98%, 4 min easy between",
                "Forty-eight minutes at threshold: a big day for a big step in fitness.")
        .warmup(10, ("Four 12-minute threshold blocks", "Warm up easy. Four twelve-minute threshold blocks."),
                ("THE PLAN", "12 min at 98%, four times", "Twelve minutes at threshold, four times."))
        .efforts(4, 720, 98, 240, 55, label="Threshold", noun="BLOCK", kind="threshold", plan="12 min at 98%. Even pace")
        .steady(480, 66, "Endurance", ("ENDURANCE", "66%: spin it out steady", "Endurance now. Spin it out."))
        .cooldown(("COOL DOWN", "48 minutes at threshold. Huge", "Cool down. Forty-eight minutes at threshold."),
                  ("Big threshold days lift your hour", "Big threshold days lift your hour of power."),
                  ("WORKOUT COMPLETE", "Hour of Power · 4 × 12", "Workout complete. Four blocks at threshold.")))

    add(Workout("thr-90-2x25", "Deep Red", "threshold", 90, "2 × 25 min at 94%, 8 min easy between",
                "Two long blocks at the top of sweet spot: hard, steady and very effective.")
        .warmup(10, ("Two 25-minute blocks at 94%", "Warm up easy. Two twenty-five minute blocks today."),
                ("THE PLAN", "25 min at 94%, twice", "Twenty-five minutes at ninety-four percent, twice."))
        .efforts(2, 1500, 94, 480, 55, label="Threshold", noun="BLOCK", kind="threshold", plan="25 min at 94%. Settle in")
        .steady(720, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "50 minutes in the deep red", "Cool down. Fifty minutes in the deep red."),
                  ("Long blocks build threshold stamina", "Long blocks like these build threshold stamina."),
                  ("WORKOUT COMPLETE", "Deep Red · 2 × 25", "Workout complete. Two deep red blocks.")))

    # VO2 max -------------------------------------------------------------------------------------------------------
    add(Workout("vo2-45", "Heavy Breathing", "vo2", 45, "5 × 3 min at 115%, 3 min easy between",
                "Three-minute efforts above threshold: the classic way to raise your aerobic ceiling.")
        .warmup(8, ("Five 3-minute efforts today", "Warm up easy. Five three-minute efforts today."),
                ("THE PLAN", "3 min at 115%, 3 min easy. Five times", "Three minutes hard, three easy, five times."))
        .efforts(5, 180, 115, 180, 50, label="VO₂", noun="EFFORT", kind="vo2", plan="3 min at 115%. Controlled start")
        .cooldown(("COOL DOWN", "15 minutes of VO₂ work", "Cool down. Fifteen hard minutes in the bank."),
                  ("Hard threes raise your aerobic ceiling", "Hard threes raise your aerobic ceiling."),
                  ("WORKOUT COMPLETE", "Heavy Breathing · 5 × 3", "Workout complete. Five hard efforts.")))

    add(Workout("vo2-60-30s", "Thirty Thirty", "vo2", 60, "3 sets of 8 × 30 s at 125%, 30 s easy",
                "Short on, short off: lots of time near your limit with breathing kept high.")
        .warmup(9, ("Three sets of 30 on, 30 off", "Warm up easy. Three sets of thirty on, thirty off."),
                ("THE PLAN", "30 s at 125%, 30 s easy. Eight times", "Thirty seconds hard, thirty easy, eight times a set."))
        .efforts(8, 30, 125, 30, 50, label="30 on", noun="EFFORT", kind="vo2", sets=3, set_rest=300,
                 plan="8 × 30 s at 125%. Even pacing")
        .steady(600, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now."))
        .cooldown(("COOL DOWN", "24 efforts. Lungs well worked", "Cool down. Twenty-four efforts done."),
                  ("Short repeats keep breathing high", "Short repeats keep your breathing high for longer."),
                  ("WORKOUT COMPLETE", "Thirty Thirty · 24 efforts", "Workout complete. Twenty-four efforts.")))

    add(Workout("vo2-60-2min", "Two Minute Warning", "vo2", 60, "8 × 2 min at 118%, 2 min easy between",
                "Two-minute efforts well above threshold, repeated until the breathing is everything.")
        .warmup(10, ("Eight 2-minute efforts today", "Warm up easy. Eight two-minute efforts today."),
                ("THE PLAN", "2 min at 118%, 2 min easy. Eight times", "Two minutes hard, two easy, eight times."))
        .efforts(8, 120, 118, 120, 50, label="VO₂", noun="EFFORT", kind="vo2", plan="2 min at 118%. Smooth start")
        .steady(420, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now."))
        .cooldown(("COOL DOWN", "16 minutes of VO₂ work", "Cool down. Sixteen hard minutes."),
                  ("Repeats like these lift your ceiling", "Repeats like these lift your aerobic ceiling."),
                  ("WORKOUT COMPLETE", "Two Minute Warning · 8 × 2", "Workout complete. Eight hard efforts.")))

    add(Workout("vo2-75", "Big Lungs", "vo2", 75, "6 × 4 min at 112%, 4 min easy between",
                "Six long VO₂ efforts: a big session for a big aerobic ceiling.")
        .warmup(10, ("Six 4-minute efforts today", "Warm up easy. Six four-minute efforts today."),
                ("THE PLAN", "4 min at 112%, 4 easy. Six times", "Four minutes hard, four easy, six times."))
        .efforts(6, 240, 112, 240, 50, label="VO₂", noun="EFFORT", kind="vo2", plan="4 min at 112%. Controlled start")
        .steady(720, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "24 minutes of VO₂ work", "Cool down. Twenty-four hard minutes."),
                  ("Long VO₂ efforts build a big engine", "Long VO2 efforts build a big engine."),
                  ("WORKOUT COMPLETE", "Big Lungs · 6 × 4", "Workout complete. Six big efforts.")))

    add(Workout("vo2-75-desc", "Downstairs", "vo2", 75, "Efforts of 5, 4, 3, 2 and 1 min, harder as they shorten",
                "Shorter and harder each time: hard VO₂ work that gets more intense as you tire.")
        .warmup(10, ("Five efforts, shorter and harder", "Warm up easy. Five efforts, shorter and harder each time."),
                ("THE PLAN", "5, 4, 3, 2, then 1 min. Harder each time", "Five, four, three, two, then one minute."))
        .efforts(1, 300, 108, label="VO₂", noun="EFFORT", kind="vo2", plan="5 min at 108%. The longest first")
        .rest(240, 50, ("STEP 1 DONE", "Four minutes easy", "One down."))
        .efforts(1, 240, 111, label="VO₂", noun="EFFORT", kind="vo2", plan="4 min at 111%")
        .rest(240, 50, ("STEP 2 DONE", "Four minutes easy", "Two down."))
        .efforts(1, 180, 114, label="VO₂", noun="EFFORT", kind="vo2", plan="3 min at 114%")
        .rest(180, 50, ("STEP 3 DONE", "Three minutes easy", "Three down."))
        .efforts(1, 120, 117, label="VO₂", noun="EFFORT", kind="vo2", plan="2 min at 117%")
        .rest(180, 50, ("ONE LEFT", "The shortest and hardest is next", "One left. The shortest and the hardest."))
        .efforts(1, 60, 125, label="VO₂", noun="EFFORT", kind="vo2", plan="1 min at 125%. Everything")
        .steady(1500, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now."))
        .cooldown(("COOL DOWN", "All the way downstairs", "Cool down. All the way downstairs."),
                  ("Harder as you tire: a big engine", "Getting harder as you tire builds a big engine."),
                  ("WORKOUT COMPLETE", "Downstairs · five efforts", "Workout complete. Five steps down.")))

    add(Workout("vo2-90", "Altitude", "vo2", 90, "2 sets of 4 × 3 min at 115%, then endurance",
                "Two sets of hard threes with steady riding after: a big VO₂ day with time to recover in it.")
        .warmup(10, ("Two sets of four 3-minute efforts", "Warm up easy. Two sets of four three-minute efforts."),
                ("THE PLAN", "3 min at 115%, 3 easy. Four a set", "Three minutes hard, three easy, four a set."))
        .efforts(4, 180, 115, 180, 50, label="VO₂", noun="EFFORT", kind="vo2", sets=2, set_rest=480,
                 plan="4 × 3 min at 115%. Controlled starts")
        .steady(840, 66, "Endurance", ("ENDURANCE", "66%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "24 minutes of VO₂ work", "Cool down. Twenty-four hard minutes."),
                  ("Sets like these lift your ceiling", "Sets like these lift your aerobic ceiling."),
                  ("WORKOUT COMPLETE", "Altitude · 8 × 3", "Workout complete. Eight hard efforts.")))

    # Anaerobic -----------------------------------------------------------------------------------------------------
    add(Workout("ana-30", "Knife Edge", "anaerobic", 30, "6 × 45 s at 135%, 2:15 easy between",
                "Short, sharp efforts well over threshold: the punch you need on a short climb.")
        .warmup(7, ("Six sharp efforts today", "Warm up easy. Six sharp efforts today."),
                ("THE PLAN", "45 s at 135%, 2:15 easy. Six times", "Forty-five seconds hard, then easy, six times."))
        .efforts(6, 45, 135, 135, 50, label="Anaerobic", noun="EFFORT", kind="anaerobic", plan="45 s at 135%. Hard from the start")
        .cooldown(("COOL DOWN", "Six sharp efforts. Well done", "Cool down. Six sharp efforts."),
                  ("Sharp efforts build a punch", "Sharp efforts build a punch for short climbs."),
                  ("WORKOUT COMPLETE", "Knife Edge · six efforts", "Workout complete. Six sharp efforts.")))

    add(Workout("ana-45", "Red Mist", "anaerobic", 45, "3 sets of 5 × 1 min at 130%, 1 min easy",
                "Minute efforts in sets: the burn of a hard race, and the practice of going again.")
        .warmup(7, ("Three sets of minute efforts", "Warm up easy. Three sets of minute efforts."),
                ("THE PLAN", "1 min at 130%, 1 min easy. Five a set", "A minute hard, a minute easy, five a set."))
        .efforts(5, 60, 130, 60, 50, label="Anaerobic", noun="EFFORT", kind="anaerobic", sets=3, set_rest=180,
                 plan="5 × 1 min at 130%. Commit to each")
        .cooldown(("COOL DOWN", "15 hard minutes. Through the mist", "Cool down. Fifteen hard minutes."),
                  ("Going again and again wins races", "Going again and again is what wins races."),
                  ("WORKOUT COMPLETE", "Red Mist · 15 efforts", "Workout complete. Fifteen hard efforts.")))

    add(Workout("ana-45-burn", "Burn Rate", "anaerobic", 45, "10 × 1 min at 135%, 2 min easy between",
                "Ten hard minutes above threshold, with time to recover between each one.")
        .warmup(8, ("Ten 1-minute efforts today", "Warm up easy. Ten one-minute efforts today."),
                ("THE PLAN", "1 min at 135%, 2 easy. Ten times", "A minute hard, two easy, ten times."))
        .efforts(10, 60, 135, 120, 50, label="Anaerobic", noun="EFFORT", kind="anaerobic", plan="1 min at 135%. Hard and even")
        .cooldown(("COOL DOWN", "Ten hard minutes. Burned through", "Cool down. Ten hard minutes."),
                  ("Repeated hard minutes build capacity", "Repeated hard minutes build your anaerobic capacity."),
                  ("WORKOUT COMPLETE", "Burn Rate · ten efforts", "Workout complete. Ten efforts.")))

    add(Workout("ana-60-ladder", "Lactic Ladder", "anaerobic", 60, "2 ladders of 30, 45, 60 and 90 s, harder as they shorten",
                "Efforts from half a minute to a minute and a half, twice: every kind of hard.")
        .warmup(10, ("Two ladders of hard efforts", "Warm up easy. Two ladders of hard efforts."),
                ("THE PLAN", "30, 45, 60, then 90 s. Twice", "Thirty, forty-five, sixty, then ninety seconds. Twice."))
        .efforts(1, 30, 150, label="Anaerobic", noun="RUNG", kind="anaerobic", plan="30 s at 150%. The first rung")
        .rest(120, 50, ("RUNG 1 DONE", "Two minutes easy", "Rung one done."))
        .efforts(1, 45, 140, label="Anaerobic", noun="RUNG", kind="anaerobic", plan="45 s at 140%")
        .rest(150, 50, ("RUNG 2 DONE", "Two and a half minutes easy", "Rung two done."))
        .efforts(1, 60, 130, label="Anaerobic", noun="RUNG", kind="anaerobic", plan="1 min at 130%")
        .rest(180, 50, ("RUNG 3 DONE", "Three minutes easy", "Rung three done."))
        .efforts(1, 90, 122, label="Anaerobic", noun="RUNG", kind="anaerobic", plan="90 s at 122%. Top of the ladder")
        .rest(360, 50, ("LADDER DONE", "Six minutes easy. Then again", "First ladder done. Six minutes easy."))
        .efforts(1, 30, 150, label="Anaerobic", noun="RUNG", kind="anaerobic", plan="30 s at 150%. Second ladder")
        .rest(120, 50, ("RUNG 1 DONE", "Two minutes easy", "Rung one done."))
        .efforts(1, 45, 140, label="Anaerobic", noun="RUNG", kind="anaerobic", plan="45 s at 140%")
        .rest(150, 50, ("RUNG 2 DONE", "Two and a half minutes easy", "Rung two done."))
        .efforts(1, 60, 130, label="Anaerobic", noun="RUNG", kind="anaerobic", plan="1 min at 130%")
        .rest(180, 50, ("ONE LEFT", "The top rung is next", "One left. The top rung."))
        .efforts(1, 90, 122, label="Anaerobic", noun="RUNG", kind="anaerobic", plan="90 s at 122%. Top rung")
        .steady(720, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "Two ladders climbed", "Cool down. Two ladders climbed."),
                  ("Every length of hard, trained", "Every length of hard effort, trained."),
                  ("WORKOUT COMPLETE", "Lactic Ladder · two ladders", "Workout complete. Two ladders.")))

    add(Workout("ana-60", "Repeat Offender", "anaerobic", 60, "12 × 1 min at 128%, 1 min easy, in two sets",
                "Twelve hard minutes with short recoveries: you learn to go deep and still go again.")
        .warmup(10, ("Two sets of six hard minutes", "Warm up easy. Two sets of six hard minutes."),
                ("THE PLAN", "1 min at 128%, 1 min easy. Six a set", "A minute hard, a minute easy, six a set."))
        .efforts(6, 60, 128, 60, 50, label="Anaerobic", noun="EFFORT", kind="anaerobic", sets=2, set_rest=360,
                 plan="6 × 1 min at 128%. Even efforts")
        .steady(600, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now."))
        .cooldown(("COOL DOWN", "Twelve hard minutes. Again and again", "Cool down. Twelve hard minutes."),
                  ("Recovering fast between efforts", "This trains you to recover fast between efforts."),
                  ("WORKOUT COMPLETE", "Repeat Offender · 12 efforts", "Workout complete. Twelve efforts.")))

    add(Workout("ana-75", "Deep Water", "anaerobic", 75, "3 sets of 6 × 45 s at 140%, 75 s easy, with tempo between",
                "Sets of hard efforts with tempo between them: race-like, and very hard.")
        .warmup(10, ("Three sets of hard 45s", "Warm up easy. Three sets of hard forty-fives."),
                ("THE PLAN", "45 s at 140%, 75 s easy. Six a set", "Forty-five seconds hard, seventy-five easy, six a set."))
        .efforts(6, 45, 140, 75, 50, label="Anaerobic", noun="EFFORT", kind="anaerobic", sets=3, set_rest=420, set_rest_power=70,
                 plan="6 × 45 s at 140%. Commit")
        .steady(600, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "18 hard efforts. Deep water", "Cool down. Eighteen hard efforts."),
                  ("Hard sets build a racer's capacity", "Hard sets build a racer's capacity."),
                  ("WORKOUT COMPLETE", "Deep Water · 18 efforts", "Workout complete. Eighteen efforts.")))

    # Sprints -------------------------------------------------------------------------------------------------------
    add(Workout("sprint-30-kick", "Kickdown", "sprint", 30, "6 × 10 s sprints from a low cadence, long recoveries",
                "Sprints from a slow roll: they build the jump that gets a sprint going.")
        .warmup(6, ("Six short, sharp jumps today", "Warm up easy. Six short, sharp jumps today."),
                ("THE PLAN", "10 s flat out from a slow roll. Six", "Ten seconds flat out from a slow roll, six times."))
        .efforts(6, 10, 180, 170, 50, label="Sprint", noun="SPRINT", kind="anaerobic", cue="sprint", free=True,
                 plan="10 s flat out. Big gear, jump")
        .cooldown(("COOL DOWN", "Six jumps. Snappy legs", "Cool down. Six jumps done."),
                  ("The jump is what starts a sprint", "The jump is what gets a sprint going."),
                  ("WORKOUT COMPLETE", "Kickdown · six jumps", "Workout complete. Six jumps.")))

    add(Workout("sprint-45", "Flying Laps", "sprint", 45, "8 × 20 s sprints, 3 min easy between",
                "Sprints with full recoveries: every one at full power, not a tired copy of the last.")
        .warmup(8, ("Eight flat-out sprints today", "Warm up easy. Eight flat-out sprints today."),
                ("THE PLAN", "20 s flat out, 3 min easy. Eight times", "Twenty seconds flat out, three minutes easy, eight times."))
        .efforts(8, 20, 170, 180, 50, label="Sprint", noun="SPRINT", kind="anaerobic", cue="sprint", free=True,
                 plan="20 s flat out. Explode")
        .cooldown(("COOL DOWN", "Eight flying laps", "Cool down. Eight flying laps."),
                  ("Full recoveries make every sprint count", "Full recoveries make every sprint count."),
                  ("WORKOUT COMPLETE", "Flying Laps · eight sprints", "Workout complete. Eight sprints.")))

    add(Workout("sprint-45-leadout", "Lead-Out", "sprint", 45, "5 × 1 min at 110% into a 15 s sprint",
                "A fast lead-out, then the sprint: how most races are won.")
        .warmup(8, ("Five lead-outs and sprints", "Warm up easy. Five lead-outs and sprints today."),
                ("THE PLAN", "1 min fast, then 15 s flat out. Five", "A minute fast, then fifteen seconds flat out, five times."))
        .efforts(5, 0, off=240, off_power=50, noun="LEAD-OUT", kind="anaerobic",
                 pattern=[(60, 110, "Lead-out", None, None), (15, 170, "Sprint", "sprint", "SPRINT!")],
                 plan="1 min at 110%, then sprint", free=None)
        .cooldown(("COOL DOWN", "Five lead-outs, five sprints", "Cool down. Five lead-outs, five sprints."),
                  ("Sprinting when tired wins races", "Sprinting off a fast lead-out is how races are won."),
                  ("WORKOUT COMPLETE", "Lead-Out · five sprints", "Workout complete. Five sprints.")))

    add(Workout("sprint-60", "Track Day", "sprint", 60, "3 sets of 4 × 15 s sprints, then endurance",
                "Three sets of sprints with steady riding to finish: peak power, then the base under it.")
        .warmup(10, ("Three sets of sprints today", "Warm up easy. Three sets of sprints today."),
                ("THE PLAN", "15 s flat out, 1:45 easy. Four a set", "Fifteen seconds flat out, four a set."))
        .efforts(4, 15, 175, 105, 50, label="Sprint", noun="SPRINT", kind="anaerobic", cue="sprint", free=True, sets=3, set_rest=300,
                 plan="4 × 15 s flat out")
        .steady(720, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now."))
        .cooldown(("COOL DOWN", "Twelve sprints. Fast legs", "Cool down. Twelve sprints."),
                  ("Sprints build peak power", "Sprints build your peak power."),
                  ("WORKOUT COMPLETE", "Track Day · 12 sprints", "Workout complete. Twelve sprints.")))

    add(Workout("sprint-60-gear", "Big Gear Starts", "sprint", 60, "8 × 20 s seated sprints from 60 rpm, 3 min easy",
                "Seated sprints from a slow cadence build the force to jump hard out of a corner.")
        .warmup(10, ("Eight big-gear starts today", "Warm up easy. Eight big gear starts today."),
                ("THE PLAN", "20 s seated, flat out from 60 rpm", "Twenty seconds seated, flat out, from sixty rpm."))
        .efforts(8, 20, 160, 180, 50, label="Sprint", noun="START", kind="anaerobic", cue="sprint", free=True, cadence=60,
                 plan="20 s seated from 60 rpm")
        .steady(660, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now."))
        .cooldown(("COOL DOWN", "Eight big-gear starts", "Cool down. Eight big gear starts."),
                  ("Force from low cadence: a fast jump", "Force from a low cadence makes a fast jump."),
                  ("WORKOUT COMPLETE", "Big Gear Starts · eight", "Workout complete. Eight starts.")))

    add(Workout("sprint-75", "Sprinter's Day", "sprint", 75, "3 sets of 3 × 30 s at 150%, with endurance",
                "Longer sprints in sets: the power to hold a sprint all the way to the line.")
        .warmup(10, ("Three sets of 30 s sprints", "Warm up easy. Three sets of thirty second sprints."),
                ("THE PLAN", "30 s flat out, 4 min easy. Three a set", "Thirty seconds flat out, three a set."))
        .efforts(3, 30, 150, 240, 50, label="Sprint", noun="SPRINT", kind="anaerobic", cue="sprint", free=True, sets=3, set_rest=420,
                 plan="3 × 30 s flat out")
        .steady(600, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now."))
        .cooldown(("COOL DOWN", "Nine long sprints", "Cool down. Nine long sprints."),
                  ("Long sprints hold their speed", "Long sprints hold their speed to the line."),
                  ("WORKOUT COMPLETE", "Sprinter's Day · nine sprints", "Workout complete. Nine sprints.")))

    # Cadence -------------------------------------------------------------------------------------------------------
    add(Workout("cadence-20", "Quick Feet", "cadence", 20, "5 × 1 min at 110 rpm, 1 min easy between",
                "A short drill session for smooth, quick pedalling.")
        .warmup(5, ("Five quick-feet drills today", "Warm up easy. Five quick feet drills today."),
                ("THE PLAN", "1 min at 110 rpm, light. Five times", "A minute at a hundred and ten rpm, five times."), to=65, openers=0)
        .efforts(5, 60, 70, 60, 55, label="Quick feet", noun="DRILL", kind="cadence", cue="spin", cadence=110,
                 plan="1 min at 110 rpm. Light pressure")
        .cooldown(("COOL DOWN", "Five drills. Quick feet", "Cool down. Five drills done."),
                  ("Quick feet are efficient feet", "Quick feet are efficient feet."),
                  ("WORKOUT COMPLETE", "Quick Feet · five drills", "Workout complete. Quick feet.")))

    add(Workout("cadence-45", "Spin Cycle", "cadence", 45, "Two cadence pyramids from 90 to 120 rpm and back",
                "Cadence climbing step by step and back down: smoothness at every speed.")
        .warmup(7, ("Two cadence pyramids today", "Warm up easy. Two cadence pyramids today."),
                ("THE PLAN", "2 min each at 90, 100, 110, 120 rpm", "Two minutes each at ninety, a hundred, a hundred and ten and a hundred and twenty."),
                to=65, openers=0)
        .efforts(1, 120, 70, label="90 rpm", noun="PYRAMID", kind="cadence", cue="spin", cadence=90, plan="2 min at 90 rpm. The base")
        .efforts(1, 120, 70, label="100 rpm", noun="STEP", kind="cadence", cue="spin", cadence=100, go="UP TO 100!")
        .efforts(1, 120, 70, label="110 rpm", noun="STEP", kind="cadence", cue="spin", cadence=110, go="UP TO 110!")
        .efforts(1, 120, 70, label="120 rpm", noun="STEP", kind="cadence", cue="spin", cadence=120, go="TOP: 120!")
        .efforts(1, 120, 70, label="110 rpm", noun="STEP", kind="cadence", cue="spin", cadence=110, go="DOWN TO 110")
        .efforts(1, 120, 70, label="100 rpm", noun="STEP", kind="cadence", cue="spin", cadence=100, go="DOWN TO 100")
        .rest(240, 55, ("PYRAMID DONE", "Four minutes easy", "First pyramid done."))
        .efforts(1, 120, 70, label="90 rpm", noun="PYRAMID", kind="cadence", cue="spin", cadence=90, plan="2 min at 90 rpm. Again")
        .efforts(1, 120, 70, label="100 rpm", noun="STEP", kind="cadence", cue="spin", cadence=100, go="UP TO 100!")
        .efforts(1, 120, 70, label="110 rpm", noun="STEP", kind="cadence", cue="spin", cadence=110, go="UP TO 110!")
        .efforts(1, 120, 70, label="120 rpm", noun="STEP", kind="cadence", cue="spin", cadence=120, go="TOP: 120!")
        .efforts(1, 120, 70, label="110 rpm", noun="STEP", kind="cadence", cue="spin", cadence=110, go="DOWN TO 110")
        .efforts(1, 120, 70, label="100 rpm", noun="STEP", kind="cadence", cue="spin", cadence=100, go="DOWN TO 100")
        .cooldown(("COOL DOWN", "Two pyramids. Smooth at every speed", "Cool down. Two pyramids."),
                  ("Smooth at any cadence", "Smooth pedalling at any cadence."),
                  ("WORKOUT COMPLETE", "Spin Cycle · two pyramids", "Workout complete. Two pyramids.")))

    add(Workout("cadence-45-low", "Big Gear", "cadence", 45, "5 × 4 min at 80% and 60 rpm, 2 min easy at 95 rpm",
                "Low-cadence efforts build pedalling force, the strength behind climbing and accelerating.")
        .warmup(8, ("Five big-gear efforts today", "Warm up easy. Five big gear efforts today."),
                ("THE PLAN", "4 min at 60 rpm, 2 min quick. Five", "Four minutes at sixty rpm, two quick, five times."))
        .efforts(5, 240, 80, 120, 55, label="Big gear", noun="EFFORT", kind="climb", cadence=60, rest_cadence=95,
                 plan="4 min at 80%, 60 rpm. Seated")
        .cooldown(("COOL DOWN", "Five big-gear efforts", "Cool down. Five big gear efforts."),
                  ("Force at low cadence: stronger legs", "Force at low cadence builds stronger legs."),
                  ("WORKOUT COMPLETE", "Big Gear · five efforts", "Workout complete. Five big gear efforts.")))

    add(Workout("cadence-60", "Pedal Clinic", "cadence", 60, "Spin-ups, big-gear efforts and smooth tempo, twice through",
                "A full pedalling clinic: quick, slow and smooth, so every cadence feels natural.")
        .warmup(8, ("Spin, grind and smooth, twice", "Warm up easy. Spin, grind and smooth, twice through."),
                ("THE PLAN", "Spin-ups, big gear, then smooth tempo", "Spin-ups, big gear, then smooth tempo."), to=65, openers=0)
        .efforts(3, 60, 70, 60, 55, label="Spin-up", noun="SPIN-UP", kind="cadence", cue="spin", cadence=115,
                 plan="1 min at 115 rpm. Light")
        .rest(120, 55, ("SPIN-UPS DONE", "Big gear next", "Spin-ups done. Big gear next."))
        .efforts(2, 180, 82, 120, 55, label="Big gear", noun="BIG GEAR", kind="climb", cadence=60, plan="3 min at 82%, 60 rpm")
        .rest(120, 55, ("BIG GEAR DONE", "Smooth tempo next", "Big gear done. Smooth tempo next."))
        .efforts(1, 300, 80, label="Smooth tempo", noun="TEMPO", kind="cadence", cadence=95, plan="5 min at 80%, 95 rpm")
        .rest(180, 55, ("ROUND 1 DONE", "Three minutes, then again", "Round one done."))
        .efforts(3, 60, 70, 60, 55, label="Spin-up", noun="SPIN-UP", kind="cadence", cue="spin", cadence=115,
                 plan="1 min at 115 rpm. Round two")
        .rest(120, 55, ("SPIN-UPS DONE", "Big gear next", "Spin-ups done."))
        .efforts(2, 180, 82, 120, 55, label="Big gear", noun="BIG GEAR", kind="climb", cadence=60, plan="3 min at 82%, 60 rpm")
        .rest(120, 55, ("ONE LEFT", "Smooth tempo to finish", "One left. Smooth tempo."))
        .efforts(1, 300, 80, label="Smooth tempo", noun="TEMPO", kind="cadence", cadence=95, plan="5 min at 80%, 95 rpm")
        .cooldown(("COOL DOWN", "Quick, slow and smooth. Done", "Cool down. Clinic done."),
                  ("Every cadence, natural", "Every cadence should feel natural now."),
                  ("WORKOUT COMPLETE", "Pedal Clinic · two rounds", "Workout complete. Two rounds.")))

    add(Workout("cadence-75", "Rev Range", "cadence", 75, "3 rounds of 3 min at 85, 100 and 70 rpm",
                "Tempo at three cadences, three times: control of your pedalling at any speed.")
        .warmup(9, ("Tempo at three cadences, three times", "Warm up easy. Tempo at three cadences, three times."),
                ("THE PLAN", "3 min each at 85, 100 and 70 rpm", "Three minutes each at eighty-five, a hundred and seventy rpm."))
        .efforts(3, 0, off=300, off_power=55, noun="ROUND", kind="cadence",
                 pattern=[(180, 80, "85 rpm", None, None), (180, 80, "100 rpm", None, "UP TO 100"), (180, 80, "70 rpm", None, "DOWN TO 70")],
                 plan="9 min at 80%: 85, 100, then 70 rpm")
        .steady(1200, 65, "Endurance", ("ENDURANCE", "65%: any cadence you like", "Endurance now. Any cadence you like."))
        .cooldown(("COOL DOWN", "Three rounds through the revs", "Cool down. Three rounds through the revs."),
                  ("Control at every cadence", "Control at every cadence makes you efficient."),
                  ("WORKOUT COMPLETE", "Rev Range · three rounds", "Workout complete. Three rounds.")))

    # Climbing ------------------------------------------------------------------------------------------------------
    add(Workout("climb-60", "Hairpins", "climbing", 60, "5 × 6 min seated climbs at 92% and 70 rpm",
                "Seated climbs at a low cadence: the strength for long hills, without leaving the saddle.")
        .warmup(9, ("Five seated climbs today", "Warm up easy. Five seated climbs today."),
                ("THE PLAN", "6 min at 92% and 70 rpm. Five times", "Six minutes at ninety-two percent and seventy rpm, five times."))
        .efforts(5, 360, 92, 180, 55, label="Climb", noun="CLIMB", kind="climb", cue="climb", cadence=70, rest_cadence=95,
                 plan="6 min at 92%, 70 rpm. Seated")
        .cooldown(("COOL DOWN", "Five hairpins climbed", "Cool down. Five hairpins climbed."),
                  ("Seated strength for long climbs", "Seated strength for long climbs."),
                  ("WORKOUT COMPLETE", "Hairpins · five climbs", "Workout complete. Five climbs.")))

    add(Workout("climb-90", "Col Day", "climbing", 90, "3 × 15 min climbs at 88%, each with a kick at the top",
                "Long climbs with a hard finish: what the last kilometre of a mountain pass asks for.")
        .warmup(10, ("Three long climbs today", "Warm up easy. Three long climbs today."),
                ("THE PLAN", "14 min at 88%, then 1 min at 110%", "Fourteen minutes at eighty-eight, then a minute hard."))
        .efforts(3, 0, off=360, off_power=55, noun="CLIMB", kind="climb", cadence=75,
                 pattern=[(840, 88, "Climb", "climb", None), (60, 110, "Summit", "climb", "SUMMIT!")],
                 plan="15 min climb, 75 rpm")
        .steady(900, 65, "Endurance", ("ENDURANCE", "65%: steady to the end", "Endurance now. Steady to the end."))
        .cooldown(("COOL DOWN", "Three cols climbed", "Cool down. Three cols climbed."),
                  ("Long climbs, strong finishes", "Long climbs with strong finishes."),
                  ("WORKOUT COMPLETE", "Col Day · three cols", "Workout complete. Three cols.")))

    add(Workout("climb-150", "Alpine Day", "climbing", 150, "Three 20 min climbs at 85% inside a long day",
                "A long mountain day indoors: three long climbs with steady valley roads between.")
        .warmup(12, ("A mountain day. Three long climbs", "Warm up easy. A mountain day, with three long climbs."),
                ("SETTLE IN", "Valley road first, then the climbs", "The valley road first, then the climbs."), openers=0)
        .steady(900, 66, "Valley", ("VALLEY ROAD", "66%: steady to the first climb", "The valley road. Steady to the first climb."))
        .efforts(3, 1200, 85, 900, 66, label="Climb", noun="CLIMB", kind="climb", cue="climb", cadence=75, rest_label="Valley",
                 plan="20 min at 85%, 75 rpm")
        .steady(1500, 66, "Valley", ("VALLEY ROAD", "66%: steady home", "The valley road. Steady home."))
        .cooldown(("COOL DOWN", "An hour of climbing. Huge", "Cool down. An hour of climbing."),
                  ("Long climbs build mountain legs", "Long climbs build mountain legs."),
                  ("RIDE COMPLETE", "Alpine Day · three climbs", "Ride complete. Three alpine climbs.")))

    # Race simulation -----------------------------------------------------------------------------------------------
    add(Workout("race-45", "Breakaway", "mixed", 45, "An attack, a long hold in the break, a bridge and a sprint",
                "A breakaway in miniature: the jump, the long hold, and the finish.")
        .warmup(8, ("A breakaway today. Jump and hold", "Warm up easy. A breakaway today."),
                ("THE PLAN", "Attack, hold the break, then sprint", "Attack, hold the break, then sprint for it."))
        .efforts(1, 60, 130, label="Attack", noun="ATTACK", kind="anaerobic", go="ATTACK!", plan="1 min at 130%. Go clear")
        .efforts(1, 600, 98, label="The break", noun="BREAK", kind="threshold", go="HOLD THE GAP")
        .rest(180, 60, ("CAUGHT", "Sit in. Recover in the bunch", "Caught. Sit in and recover."))
        .efforts(1, 90, 120, label="Bridge", noun="BRIDGE", kind="anaerobic", go="BRIDGE!", plan="90 s at 120%. Get across")
        .efforts(1, 300, 92, label="Chase", noun="CHASE", kind="threshold", go="KEEP IT GOING")
        .rest(120, 60, ("SIT IN", "Save it for the sprint", "Sit in. Save it for the sprint."))
        .efforts(1, 20, 170, label="Sprint", noun="SPRINT", kind="anaerobic", cue="sprint", free=True, plan="20 s flat out to the line")
        .cooldown(("COOL DOWN", "Attacked, bridged, sprinted", "Cool down. Attacked, bridged and sprinted."),
                  ("Races are won by changes of pace", "Races are won by changes of pace."),
                  ("RACE COMPLETE", "Breakaway · raced and done", "That's the race. Well ridden.")))

    add(Workout("race-75", "Road Race", "mixed", 75, "Tempo with attacks, two climbs and a sprint finish",
                "A road race on the trainer: steady pace, sudden attacks, climbs and a sprint.")
        .warmup(10, ("A road race today", "Warm up easy. A road race today."),
                ("THE PLAN", "Tempo, attacks, two climbs, a sprint", "Tempo, attacks, two climbs and a sprint."))
        .steady(1200, 78, "Bunch", ("IN THE BUNCH", "78%: sitting in at race pace", "In the bunch. Race pace."))
        .efforts(3, 30, 140, 150, 75, label="Attack", noun="ATTACK", kind="anaerobic", go="ATTACK!", rest_label="Bunch",
                 plan="30 s at 140%. Follow the move")
        .rest(300, 70, ("BUNCH", "Back in the wheels", "Back in the bunch."))
        .efforts(2, 480, 95, 300, 70, label="Climb", noun="CLIMB", kind="climb", cue="climb", rest_label="Bunch",
                 plan="8 min at 95%. The race climbs")
        .rest(240, 70, ("RUN-IN", "Into the finish. Stay near the front", "The run in. Stay near the front."))
        .efforts(1, 20, 170, label="Sprint", noun="SPRINT", kind="anaerobic", cue="sprint", free=True, plan="20 s flat out to the line")
        .cooldown(("COOL DOWN", "Road race raced", "Cool down. Road race raced."),
                  ("Races are won by changes of pace", "Races are won by changes of pace."),
                  ("RACE COMPLETE", "Road Race · raced and done", "That's the race. Well ridden.")))

    add(Workout("race-90", "Sportive", "mixed", 90, "A long sportive: endurance, three climbs and a fast finish",
                "A big day out compressed: steady miles, climbs and a hard final stretch.")
        .warmup(10, ("A sportive today. Pace it", "Warm up easy. A sportive today. Pace it well."),
                ("THE PLAN", "Steady miles, three climbs, fast finish", "Steady miles, three climbs, then a fast finish."), openers=0)
        .steady(900, 70, "Steady", ("STEADY MILES", "70%: ride your own pace", "Steady miles. Ride your own pace."))
        .efforts(3, 360, 90, 600, 68, label="Climb", noun="CLIMB", kind="climb", cue="climb", rest_label="Steady",
                 plan="6 min at 90%. Steady climbing")
        .rest(300, 68, ("STEADY", "Fast finish next", "Steady. The fast finish is next."))
        .efforts(1, 600, 88, label="Fast finish", noun="FINISH", kind="tempo", plan="10 min at 88%. Bring it home")
        .cooldown(("COOL DOWN", "Sportive done. Strong finish", "Cool down. Sportive done."),
                  ("Pacing well makes long days fast", "Pacing well makes long days fast."),
                  ("RIDE COMPLETE", "Sportive · 90 minutes", "Ride complete. Sportive done.")))

    # Tests ---------------------------------------------------------------------------------------------------------
    add(Workout("test-20", "Twenty-Minute Test", "test", 60, "A 20 min all-out test, ridden free, after a full warm-up",
                "The classic test: your threshold is about 95% of the best 20 minutes you can ride.")
        .warmup(10, ("A 20-minute test today. Warm up well", "Warm up easy. A twenty minute test today."),
                ("THE PLAN", "5 min hard, recover, then the test", "Five minutes hard, recover, then the test."), openers=2)
        .efforts(1, 300, 105, label="Blow-out", noun="EFFORT", kind="threshold", plan="5 min at 105%. Opens the legs")
        .rest(600, 55, ("RECOVER", "Ten minutes easy before the test", "Recover now. Ten minutes easy."),
              [("THE TEST", "Ridden free: you set the pace"), ("PACING", "Start steady. Build in the last 5 min"),
               ("DRINK", "Sip, breathe, get ready"), ("NEARLY TIME", "The test starts soon")])
        .efforts(1, 1200, 100, label="Test", noun="TEST", kind="threshold", free=True, go="FINAL 20 · GO!",
                 plan="20 min as hard as you can hold")
        .cooldown(("TEST DONE", "Your best 20 minutes sets your FTP", "Test done. Your best twenty minutes sets your threshold."),
                  ("Your FTP is about 95% of that 20", "Your threshold is about ninety-five percent of that twenty."),
                  ("TEST COMPLETE", "Twenty-Minute Test · done", "Test complete. Well paced.")))

    # The longest days: three, four and five hours. Last in the script so that every session above keeps its order; the
    # library puts them in their place by length.
    add(Workout("ss-180", "Treacle", "sweet-spot", 180, "A 20 min sweet spot block in each of three hours",
                "Sweet spot in every hour of a long ride: the strength to stay strong deep into a big day.")
        .warmup(12, ("Three hours, sweet spot in each", "Warm up easy. Three hours today, with sweet spot in each."),
                ("SETTLE IN", "Endurance first. Sweet spot at 35 min", "Endurance first. The first sweet spot comes at thirty-five minutes."),
                openers=0)
        .steady(1380, 66, "Endurance", ("ENDURANCE", "66%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Sweet spot late in a ride builds stamina"), ("DRINK", "Every ten minutes or so"),
                 ("EAT", "A bite every half hour")],
                outro=("SWEET SPOT SOON", "20 min at 88%. Settle in early", "Sweet spot soon. Twenty minutes at eighty-eight percent."))
        .efforts(3, 1200, 88, 2400, 66, label="Sweet spot", noun="BLOCK", kind="sweet", rest_label="Endurance",
                 plan="20 min at 88%. Controlled start")
        .cooldown(("COOL DOWN", "An hour of sweet spot in three", "Cool down. An hour of sweet spot in three hours."),
                  ("Sweet spot late on builds stamina", "Sweet spot late in a long ride builds real stamina."),
                  ("WORKOUT COMPLETE", "Treacle · three hours", "Workout complete. Three hours, sweet spot in each.")))

    add(Workout("endurance-240", "Miles and Miles", "endurance", 240, "Four hours of endurance, standing a minute every 20 min",
                "Four steady hours, out of the saddle every 20 minutes: deep endurance, and the comfort to last it.",
                bank=LONG)
        .warmup(12, ("Four hours. Start very easy", "Warm up easy. Four hours today, so start very easy."),
                ("SETTLE IN", "Endurance, standing every 20 min", "Endurance next, with a minute standing every twenty minutes."),
                openers=0)
        .steady(1200, 66, "Endurance", ("ENDURANCE", "66%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Hours in the saddle build endurance"), ("WHY STAND", "It eases the saddle and rests the back"),
                 ("DRINK", "Every ten minutes or so"), ("EAT", "A bite every half hour")])
        .efforts(10, 60, 75, 1140, 66, label="Standing", noun="STAND", kind="stand", cadence=70, go="STAND UP!",
                 rest_label="Endurance", plan="1 min out of the saddle at 70 rpm")
        .steady(1020, 66, "Endurance", ("STEADY HOME", "66% to the cool-down", "Steady home now."))
        .cooldown(("COOL DOWN", "Four hours in the saddle. Huge", "Cool down. Four hours in the saddle. Huge."),
                  ("Four-hour days build lasting endurance", "Four-hour days build endurance that lasts."),
                  ("RIDE COMPLETE", "Miles and Miles · four hours", "Ride complete. Four hours.")))

    add(Workout("tempo-240", "Long Haul", "tempo", 240, "4 × 15 min tempo through the middle of four hours",
                "Four hours with an hour of tempo in the middle: the steady strength a long event asks for, hours in.",
                bank=LONG)
        .warmup(12, ("Four hours, an hour of it tempo", "Warm up easy. Four hours today, an hour of it tempo."),
                ("SETTLE IN", "An hour steady, then four tempo blocks", "An hour steady first, then four tempo blocks."),
                openers=0)
        .steady(2880, 66, "Endurance", ("ENDURANCE", "66%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Tempo deep in a long ride builds stamina"), ("DRINK", "Every ten minutes or so"),
                 ("EAT", "A bite every half hour")],
                outro=("TEMPO SOON", "15 min at 82%, four times", "Tempo soon. Fifteen minutes at eighty-two percent, four times."))
        .efforts(4, 900, 82, 1200, 66, label="Tempo", noun="BLOCK", kind="tempo", rest_label="Endurance",
                 plan="15 min at 82%. Firm, not frantic")
        .steady(3000, 66, "Endurance", ("STEADY HOME", "66% to the cool-down", "Steady home now."),
                [("TEMPO DONE", "An hour of it. Now ride it home"), ("EAT", "A bite every half hour")])
        .cooldown(("COOL DOWN", "An hour of tempo in four", "Cool down. An hour of tempo in four hours."),
                  ("Tempo on long days builds stamina", "Tempo on long days builds deep stamina."),
                  ("WORKOUT COMPLETE", "Long Haul · four hours", "Workout complete. Four hours, an hour of tempo.")))

    add(Workout("endurance-300", "The Long Day", "endurance", 300, "Five hours of endurance with a spin-up every half hour",
                "Five hours in the saddle: the patient miles that carry you through the longest days on the bike.",
                bank=LONG)
        .warmup(12, ("Five hours. Start very easy", "Warm up easy. Five hours today, so start very easy."),
                ("SETTLE IN", "Endurance, a spin-up every 30 min", "Endurance next, with a spin-up every half hour."), openers=0)
        .steady(1680, 65, "Endurance", ("ENDURANCE", "65%: all-day pace", "Endurance now. All-day pace."),
                [("WHY IT WORKS", "Hours in the saddle build endurance"), ("PACE IT", "Easier than you think. It's a long day"),
                 ("DRINK", "Every ten minutes or so"), ("EAT", "A bite every half hour")])
        .efforts(9, 60, 72, 1740, 65, label="Spin-up", noun="SPIN-UP", kind="cadence", cue="spin", cadence=105, rest_label="Endurance",
                 plan="1 min at 105 rpm. Wake the legs")
        .steady(540, 65, "Endurance", ("STEADY HOME", "65% to the cool-down", "Steady home now."))
        .cooldown(("COOL DOWN", "Five hours in the saddle", "Cool down. Five hours in the saddle."),
                  ("Five-hour days build lasting endurance", "Five-hour days build endurance that lasts."),
                  ("RIDE COMPLETE", "The Long Day · five hours", "Ride complete. Five hours.")))

    add(Workout("endurance-300-build", "Insanity", "endurance", 300, "Five hours, firmer every hour, then 20 min of tempo",
                "Five hours indoors is a little mad. Pace it sanely: easy early, firmer each hour, strongest at the very end.",
                bank=LONG)
        .warmup(15, ("Five hours. Yes, really. Start easy", "Warm up easy. Five hours today. Yes, really."),
                ("SETTLE IN", "Each hour a little firmer than the last", "Each hour a little firmer than the last."),
                to=65, openers=0)
        .steady(2700, 62, "Endurance", ("HOUR ONE", "62%: easier than it should feel", "Hour one. Easier than it should feel."),
                [("THE SANE PART", "What you save now you spend later"), ("DRINK", "Every ten minutes or so"),
                 ("EAT", "A bite every half hour")])
        .steady(3600, 64, "Endurance", ("HOUR TWO", "64%: a touch firmer", "Hour two. A touch firmer."),
                [("STILL CHATTY", "Firmer, but you could still talk")])
        .steady(3600, 66, "Endurance", ("HOUR THREE", "66%: all-day pace now", "Hour three. All-day pace now."),
                [("HALFWAY SOON", "Keep the food and the bottles going")])
        .steady(3600, 68, "Endurance", ("HOUR FOUR", "68%: firmer, still steady", "Hour four. Firmer, still steady."),
                [("KEEP EATING", "The last hour runs on this hour's food")])
        .steady(1800, 70, "Endurance", ("HOUR FIVE", "70%: the strongest hour", "Hour five. The strongest hour."),
                [("THE MAD BIT", "Four hours in, and firmer still")],
                outro=("TEMPO SOON", "20 min at 80% to finish", "Tempo soon. Twenty minutes to finish."))
        .efforts(1, 1200, 80, label="Tempo", noun="TEMPO", kind="tempo", plan="20 min at 80%. Strongest at the end")
        .cooldown(("COOL DOWN", "Five hours, strongest at the end", "Cool down. Five hours, and strongest at the end."),
                  ("Pacing a long day well finishes it strong", "Pacing a long day well is how you finish it strong."),
                  ("RIDE COMPLETE", "Insanity · five hours, done", "Ride complete. Five hours. Gloriously mad.")))

    # More half hours: a short warm-up, blocks of 4 to 10 minutes, a short cool-down. Last in the script, like the
    # longest days, so that every session above keeps its order.
    add(Workout("tempo-30-gears", "Gearbox", "tempo", 30, "2 × 10 min tempo, 70 to 110 rpm and back",
                "Tempo through five cadences, up and back down: steady power whether you're spinning or pushing a big gear.")
        .warmup(4, ("Tempo through the gears today", "Warm up easy. Tempo through the gears today."),
                ("THE PLAN", "2 min each at 70, 80, 90, 100, 110 rpm",
                 "Two minutes each at seventy, eighty, ninety, a hundred and a hundred and ten rpm."), openers=0)
        .efforts(1, 0, noun="SET", kind="tempo",
                 pattern=[(120, 83, "70 rpm", None, None, 70), (120, 83, "80 rpm", None, "UP TO 80", 80),
                          (120, 83, "90 rpm", None, "UP TO 90", 90), (120, 83, "100 rpm", None, "UP TO 100", 100),
                          (120, 83, "110 rpm", None, "UP TO 110", 110)],
                 ready=("SET 1 OF 2", "10 min at 83%: 70 up to 110 rpm",
                        "First set in fifteen. Ten minutes, from seventy rpm up to a hundred and ten."))
        .rest(120, 55, ("SET 1 DONE", "Two minutes easy. Then back down", "Set one done. Two minutes easy."))
        .efforts(1, 0, noun="SET", kind="tempo",
                 pattern=[(120, 83, "110 rpm", None, None, 110), (120, 83, "100 rpm", None, "DOWN TO 100", 100),
                          (120, 83, "90 rpm", None, "DOWN TO 90", 90), (120, 83, "80 rpm", None, "DOWN TO 80", 80),
                          (120, 83, "70 rpm", None, "LAST GEAR · 70 RPM", 70)],
                 ready=("LAST SET", "10 min at 83%: 110 down to 70 rpm",
                        "Last set in fifteen. A hundred and ten rpm, down to seventy."))
        .cooldown(("COOL DOWN", "20 minutes of tempo through the gears", "Cool down. Twenty minutes of tempo through the gears."),
                  ("Steady power at any cadence", "Steady power at any cadence makes you efficient."),
                  ("WORKOUT COMPLETE", "Gearbox · up and back down", "Workout complete. Up through the gears and back down.")))

    add(Workout("ss-30-toffee", "Toffee", "sweet-spot", 30, "4, 6 and 8 min at 90%, 2 min easy between",
                "Sweet spot that stretches: each block longer than the last, so the longest comes once you're settled.")
        .warmup(4, ("Three sweet spot blocks, each longer", "Warm up easy. Three sweet spot blocks today, each one longer."),
                ("THE PLAN", "4, 6, then 8 min at 90%", "Four, six, then eight minutes at ninety percent."), openers=0)
        .efforts(1, 240, 90, label="Sweet spot", noun="BLOCK", kind="sweet",
                 ready=("BLOCK 1 OF 3", "4 min at 90%. Find the pace", "First block in fifteen. Four minutes at ninety percent."))
        .rest(120, 55, ("BLOCK 1 DONE", "Two minutes easy", "Block one done."))
        .efforts(1, 360, 90, label="Sweet spot", noun="BLOCK", kind="sweet",
                 ready=("BLOCK 2 OF 3", "6 min at 90%. Same pace, longer", "Block two in fifteen. Six minutes, same pace."))
        .rest(120, 55, ("ONE LEFT", "The longest block is next", "One left. The longest is next."))
        .efforts(1, 480, 90, label="Sweet spot", noun="BLOCK", kind="sweet", plan="8 min at 90%. The long one")
        .cooldown(("COOL DOWN", "18 minutes of sweet spot, stretched", "Cool down. Eighteen minutes of sweet spot."),
                  ("Longer each time builds staying power", "Longer each time builds staying power."),
                  ("WORKOUT COMPLETE", "Toffee · 4, 6 and 8 at 90%", "Workout complete. Sweet spot, stretched.")))

    add(Workout("thr-30-funnel", "The Funnel", "threshold", 30, "8, 6 and 4 min at 95, 100 and 105%",
                "Each block shorter and harder than the last: threshold work that narrows to a sharp finish.")
        .warmup(4, ("Three blocks, shorter and harder", "Warm up easy. Three blocks today, each shorter and harder."),
                ("THE PLAN", "8 min at 95%, 6 at 100%, 4 at 105%",
                 "Eight minutes at ninety-five, six at a hundred, four at a hundred and five."), to=75, openers=0)
        .efforts(1, 480, 95, label="Threshold", noun="BLOCK", kind="threshold",
                 ready=("BLOCK 1 OF 3", "8 min at 95%. Even from the start",
                        "First block in fifteen. Eight minutes at ninety-five percent."))
        .rest(150, 50, ("BLOCK 1 DONE", "Spin easy. 2:30 to recover", "Block one done. Spin easy."))
        .efforts(1, 360, 100, label="Threshold", noun="BLOCK", kind="threshold",
                 ready=("BLOCK 2 OF 3", "6 min at 100%. Right on the line", "Block two in fifteen. Six minutes at threshold."))
        .rest(150, 50, ("ONE LEFT", "The shortest and hardest is next", "One left. The shortest and the hardest."))
        .efforts(1, 240, 105, label="Threshold", noun="BLOCK", kind="threshold", plan="4 min at 105%. Short and sharp")
        .cooldown(("COOL DOWN", "Through the funnel. 18 hard minutes", "Cool down. Through the funnel."),
                  ("Harder as you tire builds grit", "Getting harder as you tire builds grit at threshold."),
                  ("WORKOUT COMPLETE", "The Funnel · 8, 6 and 4", "Workout complete. Through the funnel.")))

    add(Workout("ou-30-zigzag", "Zigzag", "threshold", 30, "3 × 6 min over-unders: 1 min under, 1 min over",
                "A minute under threshold, a minute over, again and again: lift the pace, then clear the burn without easing off.")
        .warmup(3, ("Three blocks of over-unders today", "Warm up easy. Three blocks of over-unders today."),
                ("THE PLAN", "A minute at 92%, a minute at 106%",
                 "A minute just under threshold, then a minute just over. Six minutes a block, three blocks."))
        .efforts(3, 0, off=150, off_power=50, noun="BLOCK", kind="threshold",
                 pattern=[(60, 92, "Under", None, None), (60, 106, "Over", None, "OVER!"),
                          (60, 92, "Under", None, "UNDER"), (60, 106, "Over", None, "OVER!"),
                          (60, 92, "Under", None, "UNDER"), (60, 106, "Over", None, "OVER!")],
                 ready=("BLOCK 1 OF 3", "6 min: under and over, a minute each",
                        "First block in fifteen. Six minutes, a minute under, a minute over."))
        .cooldown(("COOL DOWN", "18 minutes of zigzags. Sharp work", "Cool down. Eighteen minutes of zigzags."),
                  ("Clearing the burn as you work: race fitness", "Clearing the burn while you keep working is race fitness."),
                  ("WORKOUT COMPLETE", "Zigzag · three blocks", "Workout complete. Three blocks of zigzags.")))

    add(Workout("vo2-30-fives", "High Fives", "vo2", 30, "3 × 5 min at 108%, 2:30 easy between",
                "Five-minute efforts hold you near your aerobic ceiling for a long time: a lot of VO₂ work for half an hour.")
        .warmup(4, ("Three 5-minute VO₂ efforts today", "Warm up easy. Three five-minute efforts today."),
                ("THE PLAN", "5 min at 108%, 2:30 easy. Three times",
                 "Five minutes at a hundred and eight percent, three times."), to=75)
        .efforts(3, 300, 108, 150, 50, label="VO₂", noun="EFFORT", kind="vo2", plan="5 min at 108%. Controlled start")
        .cooldown(("COOL DOWN", "15 minutes near your ceiling", "Cool down. Fifteen minutes near your ceiling."),
                  ("Long efforts up high lift your ceiling", "Long efforts near the top lift your aerobic ceiling."),
                  ("WORKOUT COMPLETE", "High Fives · three fives", "Workout complete. Three high fives.")))
    return out


# Notes for the hand-written 35: why you'd ride each, in a line.
NOTES = {
    "spin-20": "Twenty minutes of easy spinning to loosen the legs after a hard day.",
    "vo2-20": "Five hard minutes with equal rests: a short, sharp lift for your aerobic ceiling.",
    "sprint-20": "Six flat-out sprints with long rests: peak power in twenty minutes.",
    "ss-30": "Two sweet spot blocks: the most threshold-building you can fit in half an hour.",
    "hills-30": "Short climbs above threshold build the strength to stay with the group uphill.",
    "recovery-30": "An easy half hour that helps you recover without adding fatigue.",
    "ou-30": "Alternating just under and just over threshold teaches you to recover while working hard.",
    "surges-30": "Tempo with short surges: practice for holding pace when the speed changes.",
    "builds-30": "Builds through threshold with a kick: strength to finish an effort strongly.",
    "vo2-30": "Thirty-fifteens keep your breathing high for long stretches: a dense VO₂ session.",
    "tabata-30": "Very short, very hard efforts with tiny rests: a deep anaerobic workout.",
    "sprint-30": "Four long all-out sprints: the power to hold a sprint to the line.",
    "crit-30": "Corners, attacks and a sprint: a criterium's changes of pace in half an hour.",
    "thr-45": "Three threshold blocks: the core session for raising the power you can hold.",
    "micro-45": "Forty-twenties in sets: lots of time near your ceiling, with breathing kept high.",
    "tempo-45": "Three tempo blocks: steady strength for long rides.",
    "pyramid-45": "Efforts that build and then shorten: hard VO₂ work that never gets stale.",
    "climb-45": "Seated climbs at a low cadence: the strength for long hills.",
    "ss-60": "Three sweet spot blocks: a lot of threshold work for moderate fatigue.",
    "vo2-60": "Five four-minute efforts: the classic session for a bigger aerobic engine.",
    "endurance-60": "An hour of steady riding with a few surges to keep it lively.",
    "ou-60": "Three sets of over-unders: holding threshold while clearing the burn.",
    "race-60": "An hour that rides like a race: attacks, chases, climbs and a sprint.",
    "thr-75": "Two long threshold blocks: the classic test of staying power at your limit.",
    "ladder-75": "Climbs that get longer each time: patience and strength on the hills.",
    "tempo-75": "Long tempo blocks with sprints at the end: stamina with a sting.",
    "ss-90": "Three long sweet spot blocks: a big, controlled day of threshold building.",
    "endurance-90": "Long endurance with a tempo block and punches: a steady day with some bite.",
    "hard-90": "VO₂ efforts and short repeats in one session: a properly hard day.",
    "endurance-120": "Two hours of endurance with tempo: the long ride that builds your base.",
    "ss-120": "Eighty minutes of sweet spot in one ride: a huge block of threshold work.",
    "mountain-120": "Long climbs, steep ramps and a summit finish: a mountain stage indoors.",
}


def add_notes(check_only):
    """Gives each hand-written file its one-line note, and moves Rev Counter to the cadence kind."""
    ok = True
    for wid, note in NOTES.items():
        path = os.path.join(FOLDER, wid + ".json")
        text = open(path, encoding="utf-8").read()
        if '\n  "note": ' in text:
            continue
        new = re.sub(r'(\n  "summary": [^\n]*,\n)', lambda m: m.group(1) + '  "note": ' + jstr(note) + ",\n", text, count=1)
        assert new != text, wid
        if check_only:
            print("%s: no note yet" % wid)
            ok = False
        else:
            open(path, "w", encoding="utf-8").write(new)
    path = os.path.join(FOLDER, "cadence-30.json")
    text = open(path, encoding="utf-8").read()
    if '"focus": "endurance"' in text:
        if check_only:
            print("cadence-30: still endurance")
            ok = False
        else:
            open(path, "w", encoding="utf-8").write(text.replace('"focus": "endurance"', '"focus": "cadence"', 1))
    return ok


def main():
    check_only = "--check" in sys.argv
    ok = add_notes(check_only)
    ids = set()
    for w in library():
        assert w.id not in ids, w.id
        ids.add(w.id)
        if not check(w):
            ok = False
            continue
        path = os.path.join(FOLDER, w.id + ".json")
        text = encode(w)
        json.loads(text)
        if check_only:
            if not os.path.exists(path) or open(path, encoding="utf-8").read() != text:
                print("%s: out of date" % w.id)
                ok = False
        else:
            open(path, "w", encoding="utf-8").write(text)
    print("%d sessions %s" % (len(ids), "checked" if check_only else "written"))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
