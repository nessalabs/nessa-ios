---- MODULE CloudAccountScreens ----
(* What the account screens show, against what the phone keeps and Nessa Cloud
   lists. Reads and steps overlap in any order. A read takes its answer at one
   moment and lands at a later one. *)
EXTENDS Naturals, FiniteSets

CONSTANTS Nobody, Ada, Grace

People == {Ada, Grace}
Devices == {1, 2}
MaxSteps == 3

VARIABLES kept, listed, shown, devices, gone,
          accountReads, deviceReads, landed, accounts, lists, landing, steps, removal

vars == <<kept, listed, shown, devices, gone, accountReads, deviceReads, landed,
          accounts, lists, landing, steps, removal>>

Init ==
  /\ kept = Ada /\ listed = [p \in People |-> Devices]
  /\ shown = Ada /\ devices = {} /\ gone = {}
  /\ accountReads = 0 /\ deviceReads = 0 /\ landed = 0
  /\ accounts = {} /\ lists = {} /\ landing = FALSE /\ steps = 0
  /\ removal = "none"

Bound == steps < MaxSteps

(* Signing in as somebody, signing out, or being removed elsewhere changes what
   the phone keeps. The view model hears a step's end and only then reads. *)
Change(to) ==
  /\ Bound /\ ~landing /\ to # kept
  /\ kept' = to /\ landing' = TRUE /\ steps' = steps + 1
  /\ UNCHANGED <<listed, shown, devices, gone, accountReads, deviceReads, landed,
                 accounts, lists, removal>>

ReadAccount ==
  /\ landing \/ Bound
  /\ landing' = FALSE
  /\ steps' = IF landing THEN steps ELSE steps + 1
  /\ accountReads' = accountReads + 1
  /\ accounts' = accounts \cup {[n |-> accountReads + 1, who |-> kept]}
  /\ UNCHANGED <<kept, listed, shown, devices, gone, deviceReads, landed,
                 lists, removal>>

AccountLands(read) ==
  /\ read \in accounts
  /\ accounts' = accounts \ {read}
  /\ IF read.n = accountReads /\ read.who # shown
     THEN shown' = read.who /\ devices' = {} /\ landed' = deviceReads
     ELSE UNCHANGED <<shown, devices, landed>>
  /\ UNCHANGED <<kept, listed, gone, accountReads, deviceReads, lists, landing, steps, removal>>

ReadDevices ==
  /\ Bound /\ shown # Nobody /\ kept # Nobody
  /\ steps' = steps + 1
  /\ deviceReads' = deviceReads + 1
  /\ lists' = lists \cup
       {[n |-> deviceReads + 1, who |-> kept, all |-> listed[kept]]}
  /\ UNCHANGED <<kept, listed, shown, devices, gone, accountReads, landed, accounts,
                 landing, removal>>

(* A reading may also end without an answer. *)
DevicesFail(read) ==
  /\ read \in lists /\ lists' = lists \ {read}
  /\ UNCHANGED <<kept, listed, shown, devices, gone, accountReads, deviceReads,
                 landed, accounts, landing, steps, removal>>

DevicesLand(read) ==
  /\ read \in lists
  /\ lists' = lists \ {read}
  /\ IF read.n > landed /\ read.who = shown
     THEN /\ devices' = {<<read.who, d>> : d \in read.all}
          /\ landed' = read.n
     ELSE UNCHANGED <<devices, landed>>
  /\ UNCHANGED <<kept, listed, shown, gone, accountReads, deviceReads, accounts, landing,
                 steps, removal>>

(* Device 2 of Ada's is removed at the service, and the screen hears it later. *)
Remove ==
  /\ Bound /\ removal = "none" /\ kept = Ada /\ <<Ada, 2>> \in devices
  /\ listed' = [listed EXCEPT ![Ada] = @ \ {2}]
  /\ removal' = "sent" /\ steps' = steps + 1
  /\ UNCHANGED <<kept, shown, devices, gone, accountReads, deviceReads, landed,
                 accounts, lists, landing>>

RemovalLands ==
  /\ removal = "sent" /\ removal' = "done"
  /\ gone' = {<<Ada, 2>>}
  /\ devices' = devices \ {<<Ada, 2>>}
  /\ landed' = deviceReads
  /\ UNCHANGED <<kept, listed, shown, accountReads, deviceReads, accounts, lists, landing, steps>>

Next ==
  \/ \E to \in People \cup {Nobody} : Change(to)
  \/ ReadAccount \/ ReadDevices \/ Remove \/ RemovalLands
  \/ \E read \in accounts : AccountLands(read)
  \/ \E read \in lists : DevicesLand(read) \/ DevicesFail(read)

Spec == Init /\ [][Next]_vars

(* Once nothing is on its way, the screen names who the phone keeps. *)
ShownIsKept == (~landing /\ accounts = {}) => shown = kept
(* A list is only ever shown under the account it is of. *)
ListIsOfShown == \A one \in devices : one[1] = shown
(* A device that was removed here never comes back by an earlier read. *)
RemovedStaysGone == devices \cap gone = {}
====
