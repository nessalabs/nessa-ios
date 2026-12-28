---- MODULE EarlierPaging ----
\* One chat's scroll-back (Sources/NessaFeatures/Domain/EarlierPaging.swift).
\* History is the positions 0..len-1. The view lists [vs, len). held is the
\* stretch [lo, hi) read before it. One read at a time, stamped with the
\* version held had when it was asked; an answer under another version is
\* dropped. A view that moves on joins what the previous view drew between
\* hi and its new start when it can (drawn), else that gap is read.
EXTENDS Naturals

\* Leaves bounds only how long the reader may go on leaving, so the check ends.
CONSTANTS Max, Page, Leaves

VARIABLES len, vs, held, version, reading, lost, gapFailed, unpageable
vars == <<len, vs, held, version, reading, lost, gapFailed, unpageable>>

None == [lo |-> 0, hi |-> 0, none |-> TRUE]
Held(l, h) == [lo |-> l, hi |-> h, none |-> FALSE]
NoRead == [kind |-> "none", to |-> 0, ver |-> 0]

Init == /\ len \in 1..Max /\ vs \in 0..(len - 1)
        /\ held = None /\ version = 0 /\ reading = NoRead
        /\ lost = FALSE /\ gapFailed = FALSE /\ unpageable = FALSE

SetHeld(h) == held' = h /\ version' = version + 1

Gap == ~held.none /\ held.hi < vs

\* The read asked for at once when nothing is being read: a gap first.
GapRead(h, v, ver) ==
  IF ~h.none /\ h.hi < v THEN [kind |-> "gap", to |-> v, ver |-> ver] ELSE NoRead

\* A new view: the chat grew and its start may move on. When the view before
\* started where held ends, it drew [vs, next), which is joined at once
\* (drawn); otherwise a gap opens and is read. A gap that failed is read again
\* by a new view.
View == /\ len < Max
        /\ len' = len + 1
        /\ \E next \in vs..len, drawn \in BOOLEAN :
             /\ vs' = next
             /\ gapFailed' = FALSE
             /\ IF drawn /\ ~held.none /\ held.hi = vs /\ next > vs
                  THEN /\ SetHeld(Held(held.lo, next))
                       /\ reading' = reading /\ lost' = lost
                  ELSE /\ UNCHANGED <<held, version, lost>>
                       /\ reading' = IF reading.kind = "none"
                                       THEN GapRead(held, next, version) ELSE reading
        /\ UNCHANGED unpageable

\* The reader scrolls up: a page before what is held, once no gap is open.
AskPage == /\ reading.kind = "none" /\ ~unpageable /\ ~Gap
           /\ IF held.none THEN vs > 0 ELSE held.lo > 0
           /\ reading' = [kind |-> "page", to |-> IF held.none THEN vs ELSE held.hi,
                          ver |-> version]
           /\ UNCHANGED <<len, vs, held, version, lost, gapFailed, unpageable>>

Answer == /\ reading.kind /= "none"
          /\ LET fresh == reading.ver = version
                  b == IF held.none THEN reading.to ELSE held.lo
                  h == IF ~fresh THEN held
                       ELSE IF reading.kind = "page"
                         THEN Held(IF b > Page THEN b - Page ELSE 0, reading.to)
                         ELSE Held(held.lo, reading.to)
              IN /\ IF fresh THEN SetHeld(h) ELSE UNCHANGED <<held, version>>
                 /\ lost' = IF fresh /\ reading.kind = "gap" THEN FALSE ELSE lost
                 /\ reading' = GapRead(h, vs, IF fresh THEN version + 1 ELSE version)
          /\ UNCHANGED <<len, vs, gapFailed, unpageable>>

Fail == /\ reading.kind /= "none"
        /\ IF reading.kind = "gap" /\ reading.ver = version
             THEN /\ lost' = TRUE /\ gapFailed' = TRUE /\ reading' = NoRead
             ELSE /\ UNCHANGED <<lost, gapFailed>> /\ reading' = GapRead(held, vs, version)
        /\ UNCHANGED <<len, vs, held, version, unpageable>>

Refuse == /\ reading.kind /= "none" /\ reading.ver = version
          /\ reading' = NoRead /\ unpageable' = TRUE /\ SetHeld(None)
          /\ UNCHANGED <<len, vs, lost, gapFailed>>

\* The reader leaves the chat: what was read is let go, the view stays, and a
\* read under way is answered under a version that moved on.
Leave == /\ version < Leaves
         /\ (~held.none \/ reading.kind /= "none")
         /\ SetHeld(None) /\ lost' = FALSE
         /\ UNCHANGED <<len, vs, reading, gapFailed, unpageable>>

Next == View \/ AskPage \/ Answer \/ Fail \/ Refuse \/ Leave
Spec == Init /\ [][Next]_vars

\* What was read never runs into or past the view.
HeldBeforeView == ~held.none => held.lo <= held.hi /\ held.hi <= vs
\* A hole between what was read and the view is being read, or is said.
HoleReadOrSaid == Gap => (reading.kind /= "none" \/ lost)
\* Once read, a stretch stays read: what is held only grows, until let go.
HeldOnlyGrows == [][~held.none /\ ~held'.none =>
                    held'.lo <= held.lo /\ held'.hi >= held.hi]_vars
====
