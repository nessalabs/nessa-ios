---- MODULE FollowNames ----
EXTENDS Naturals, Sequences
CONSTANT Turns
VARIABLES held, turn, wire, gateway, told, shown
vars == <<held, turn, wire, gateway, told, shown>>

Init == /\ held = TRUE /\ turn = 1 /\ wire = <<[ask |-> TRUE, name |-> 1]>>
        /\ gateway = {} /\ told = <<>> /\ shown = <<TRUE, 1, 1>>
Take == /\ wire # <<>>
        /\ gateway' = IF Head(wire).ask THEN gateway \cup {Head(wire).name}
                      ELSE gateway \ {Head(wire).name}
        /\ wire' = Tail(wire) /\ UNCHANGED <<held, turn, told, shown>>
Change(n) == /\ n \in gateway /\ Len(told) < 2
             /\ told' = Append(told, [name |-> n, ended |-> FALSE])
             /\ UNCHANGED <<held, turn, wire, gateway, shown>>
End(n) == /\ n \in gateway /\ Len(told) < 2
          /\ told' = Append(told, [name |-> n, ended |-> TRUE]) /\ gateway' = gateway \ {n}
          /\ UNCHANGED <<held, turn, wire, shown>>
Current(frame) == held /\ frame.name = turn
Hear == /\ told # <<>>
        /\ shown' = IF Current(Head(told)) THEN <<held, turn, Head(told).name>> ELSE shown
        /\ LET again == Current(Head(told)) /\ Head(told).ended /\ turn < Turns
           IN /\ turn' = IF again THEN turn + 1 ELSE turn
              /\ wire' = IF again THEN Append(wire, [ask |-> TRUE, name |-> turn + 1]) ELSE wire
        /\ told' = Tail(told) /\ UNCHANGED <<held, gateway>>
Leave == /\ held /\ held' = FALSE
         /\ wire' = Append(wire, [ask |-> FALSE, name |-> turn])
         /\ UNCHANGED <<turn, gateway, told, shown>>

OnlyTheCurrentAskIsShown == shown[1] /\ shown[2] = shown[3]
WhatIsLeftIsStopped == ~held /\ wire = <<>> => gateway = {}

Next == Take \/ Hear \/ Leave \/ \E n \in 1..Turns : Change(n) \/ End(n)
Spec == Init /\ [][Next]_vars
====
