# Walkbar

A macOS menu bar app that controls a KingSmith WalkingPad and keeps a log of the walks on it.

## Walks

**Walk**:
One period of use of the pad, from its counters at zero to the next reset of the counters.
_Avoid_: Session, activity

**Belt time**:
The seconds the pad counts while the belt moves. It stops when the belt stops.
_Avoid_: Duration, elapsed time

**Segment**:
A period of a walk in which the belt actually ran at one speed for 5 seconds or more. It is observed, never planned.
_Avoid_: Stage, interval

**Pause**:
A period at speed 0 between two periods of movement in one walk.

## Workouts

**Workout**:
A named plan for a walk: an ordered list of stages.
_Avoid_: Program, routine, plan

**Stage**:
One part of a workout: a speed, held for a duration or for a distance.
_Avoid_: Segment, step, interval, phase

## Apple Health

**Health workout**:
Apple Health's record of one exercise session, with its time, distance and calories. It is not a Workout.
_Avoid_: Workout, activity
