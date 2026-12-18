# Walkbar

A macOS menu bar app for KingSmith WalkingPad treadmills. Built for the R2 Pro. The app is about 360 KB and links only system libraries.

The pad accepts one Bluetooth connection. Close the KS Fit phone app first, or this app does not find the pad.

## Install

Walkbar needs macOS 15 or later, on an Apple silicon or an Intel Mac.

1. Download [Walkbar.dmg](https://github.com/PatrykPodworski/walkbar/releases/latest/download/Walkbar.dmg) and open it.
2. Drag `Walkbar` onto `Applications` in the window. Eject the disk image, and open Walkbar from `Applications`.
3. macOS blocks the first open, because the app is not notarized by Apple. Notarization needs a paid Apple Developer membership. Close the message, then open System Settings > Privacy & Security, go to Security and click `Open Anyway`. The button is there for about an hour after you try to open the app.
4. Allow Bluetooth when macOS asks. The walking figure in the menu bar opens the controls.

To update, quit Walkbar, run this command in Terminal and do the steps again. The command resets the Bluetooth permission, because macOS does not carry it over to a new version.

```sh
tccutil reset BluetoothAlways ski.podwor.walkbar
```

## Build and run

```sh
bin/build-app
bin/relaunch
```

The build needs the Swift toolchain (Command Line Tools) and macOS 15 or later. Xcode is not needed. macOS asks once for Bluetooth access.

`bin/build-app` can run while the app runs. It builds the new app beside the old one and swaps them in one step, so the running app keeps its own files until it quits.

`bin/package` makes `build/Walkbar.dmg`, the download for other people, with one app for Apple silicon and Intel Macs. Run it on an Apple silicon Mac. It also updates `build/Walkbar.app`.

The app is signed ad hoc, so each build is a new app to macOS, and the Bluetooth permission of the build before does not apply. `bin/relaunch` quits the running app, resets that permission and opens the new build. macOS then asks for Bluetooth access again. The belt keeps running during the restart, and the remote still works.

`bin/install` copies the build to `/Applications/Walkbar.app` and opens it from there. An installed copy goes to the Trash. The script quits the running app and resets the Bluetooth permission in the same way as `bin/relaunch`. `bin/build-app` does not change the installed copy, so run `bin/install` again after a build to update it. `bin/relaunch` opens the copy in `build/`, not the installed one.

The first launch moves an existing `~/Library/Application Support/WalkingPad` folder to `Walkbar`.

## Controls

Click the walking figure in the menu bar.

Settings chooses what the menu bar item shows: the icon, the speed, the duration, the distance, the calories, the steps and the stage left. The numbers show while the belt runs. Stage left shows only during a workout: the time left in the current stage, such as `4:12` (`4:12 left` with Units). The icon shows when no number does. The calories need height and weight. The arrows in Settings change the order of the numbers. Units adds the units to the numbers.

- A preset button (2 to 6 km/h) starts the belt, or changes the speed when the belt runs.
- `− 0.5` and `+ 0.5` change the speed. They work only while the belt runs.
- `Pause` stops the belt. The pad keeps its counters, so the walk can continue.
- `Start` starts a new walk at 2 km/h. It shows when the pad has reported a stopped belt for 2 seconds with its counters at zero or in standby, and not within 2 seconds of a pause.
- `Continue` and `Stop` show in place of `Start` when the counters are above zero and the pad is not in standby. `Continue` starts the belt at 2 km/h, and the counters continue. `Stop` ends the walk: it switches the pad to standby, so the next start resets the counters. The button shows `Stopping` until the pad reports standby. When the pad does not report standby within 5 seconds, `Continue` and `Stop` come back and the panel says "The pad did not go to standby."
- The header says `Running`, `Starting…`, `Paused` (counters above zero), `Stopped` (counters at zero, or standby) or `Not connected`.
- During the pad's start countdown, the button shows `Starting 4` to `Starting 1`. A click on it sends a pause. The pad may ignore a pause during its countdown, so the app sends it again as soon as the belt runs. This also works for a start from the remote.
- Keyboard, while the panel is open: `↑` and `↓` change the speed. No key starts, pauses or stops the belt. The panel's buttons do not take keyboard focus.
- `Settings` in the footer opens the height and weight fields and the Garmin Connect push. The height is entered in centimeters, the weight in kilograms. `Done` returns to the controls.
- `Walks` in the footer opens the window with your past walks. See [Walks](#walks).
- `Workouts` in the footer lists the workouts and starts the one you pick. See [Workouts](#workouts).

The app accepts speeds from 0.5 to 6.0 km/h.

## Workouts

A workout is a plan for a walk: an ordered list of stages. A stage is a speed, held for a time or for a distance. For example: 10 minutes at 3 km/h, then 1 km at 5 km/h, then 5 minutes at 3 km/h.

### Files

Each workout is one JSON file in `~/Library/Application Support/Walkbar/workouts/`. You can write the files by hand or with an agent. Any file name that ends in `.json` works.

```json
{
  "name": "Hill intervals",
  "stages": [
    {"kmh": 3.0, "seconds": 600},
    {"kmh": 5.0, "distance_km": 1.0},
    {"kmh": 3.0, "seconds": 300}
  ]
}
```

- A stage has `kmh` and exactly one of `seconds` (belt time) or `distance_km`.
- `kmh` is 0.5 to 6.0, with one decimal at most, because the pad takes speed in steps of 0.1 km/h. `seconds` is a whole number above 0. `distance_km` is above 0, with two decimals at most, because the pad counts distance in 0.01 km.
- The app ignores other keys. A save from the editor removes them.
- The app checks the folder every 2 seconds. A new, changed or removed file shows in the list within 2 seconds.
- A file that fails a check shows in the list with its error, and you cannot start it. The errors are `Not a JSON object`, `Missing name`, `No stages`, and for a stage, for example `Stage 2: missing kmh`, `Stage 2: speed must be 0.5–6.0 km/h`, `Stage 2: speed must have one decimal at most`, `Stage 2: set seconds or distance_km`, `Stage 2: seconds must be a whole number above 0` and `Stage 2: distance must be above 0 km, two decimals at most`.
- The list is sorted by name.

### Running a workout

Pick a workout in the `Workouts` menu. You can pick one when the belt runs, or when the panel shows `Start`, or `Continue` and `Stop`. When the belt runs, stage 1 starts at once. Otherwise the belt starts at the speed of stage 1: a paused walk continues, and a stopped walk starts a new walk.

- Stage time is belt time, and a distance stage counts the pad's distance. When the belt stops, the stage stops too.
- At the end of a stage, the app sends the speed of the next stage.
- During a workout, the panel shows the workout's name, a chart of speed over the planned time with a marker at now, the current stage with the time or distance left, and the total time left. The presets, `− 0.5`, `+ 0.5` and the arrow keys are not available.
- `Pause` stops the belt. `Continue` starts the belt at the speed of the current stage. `Stop` ends the walk and the workout.
- `End workout` ends the workout and does not change the belt. The normal controls come back.
- The remote can still change the speed. When the speed differs from the stage speed for more than 6 seconds after the app last sent a command, the app sends the stage speed again.
- After the last stage, the app pauses the belt. Put a cool-down in the workout as a stage.
- When the pad goes to standby or resets its counters, the workout ends.
- When the link is lost, the pad keeps its speed. When the link comes back, the workout continues at the stage that the counters show.
- A workout does not continue after the app quits.
- A change to the file of a running workout applies at its next start.

### Editor

`Edit workouts…` in the `Workouts` menu opens the editor window.

- The list on the left shows the workouts. `+` makes a new workout, the second button duplicates the selected one, and the trash button moves its file to the Trash.
- On the right are the name and the stages. Each stage has a speed, `Time` or `Distance`, and the length. Type a time as `10:00`, `1:30` or `1:05:00`. A number alone is minutes: `10` is 10:00. The arrows move a stage, and the minus button removes it. `Add stage` copies the last stage.
- The app saves each change at once when the whole workout passes the checks. While a field holds an invalid value, the error shows under it and the app saves nothing.
- A new workout gets a file name from its name, such as `spacer-pod-gore.json` for "Spacer pod górę". A rename in the editor renames the file too, when you leave the name field or press Return. A name that is taken gets a number, such as `hill-2.json`. The app does not rename a file on load, so a file that an agent wrote keeps its name until you rename the workout in the editor. A rename of a running workout applies at once to the walk's `workout` key. Old walks keep the file name they had.
- A file that the app cannot read shows only its error and `Delete`.

## Walks

`Walks` in the footer opens a window with every walk in the [walk log](#walk-log), newest first.

- The list on the left shows the date, the start time, the belt time and the distance of each walk.
- On the right are the totals of the selected walk, a chart of its speed over the minutes since the start, the average and top speed, the pauses, the workout and the Garmin activity. `Open activity` opens the walk on Garmin Connect. `Not sent` shows for a walk that the app did not push.
- The walk in progress is at the top as `Now`, and its values update every second. It shows from its first second, but a walk shorter than 60 seconds leaves the list when it ends, because the log does not keep it. A walk that did not end with `Stop` in the panel stays `Now` until the belt has not moved for 10 minutes, or until a newer walk starts.
- `Open log folder` is in the `…` menu under the list.

## Notifications

The app notifies when the link to the pad is made or lost, after the change has lasted 5 seconds. With the Garmin push on, the app also notifies when it sends a walk to Garmin Connect, and again when Garmin received it or the push failed. A walk that fails again on a retry does not notify again. During a workout, the app notifies at the start of each stage from stage 2 on, such as `Stage 3/5: 5.0 km/h for 10 min`, and at the end of the last stage: `Workout done: Hill intervals`. A workout that you end has no notification. The notifications are silent. macOS asks for permission at the first launch. Turn them off in System Settings > Notifications > Walkbar.

## Walk log

The KS Fit app does not record walks that this app controls, so the app keeps its own log in `~/Library/Application Support/Walkbar/`.

### `walks.jsonl`: one line per walk

```json
{"started_at": "2026-11-30T10:00:00+01:00", "ended_at": "2026-11-30T10:31:12+01:00",
 "seconds": 1800, "distance_km": 2.01, "steps": 3120,
 "elapsed_seconds": 1872, "avg_kmh": 4.02, "steps_per_minute": 104.0, "stride_m": 0.64, "kcal": 250, "max_kmh": 4.5,
 "segments": [{"from": "…", "to": "…", "kmh": 4.0, "seconds": 900}],
 "pauses": [{"from": "…", "to": "…", "seconds": 72}],
 "commands": [{"at": "…", "command": "speed", "kmh": 4.0}],
 "link_gaps": [{"from": "…", "to": "…", "seconds": 5}],
 "device": {"manufacturer": "…", "model": "…", "hardware": "…", "software": "…"},
 "samples_file": "sessions/20261130-100000.jsonl"}
```

- `seconds`, `distance_km` and `steps` are the pad's own counters. `seconds` is belt time. `elapsed_seconds` is clock time and includes pauses.
- `kcal` is the calories estimate. It is written only when height and weight are set in Settings.
- `segments` are the periods at one speed that lasted 5 seconds or more. Shorter periods are steps of a ramp.
- `pauses` are the periods at speed 0 between two periods of movement.
- `commands` are the commands from the panel: `speed`, `start` (Start and Continue), `nudge`, `stop` (Pause) and `end` (Stop). A workout adds `stage` (the speed of a new stage on a running belt) and `hold` (the stage speed again after a change from the remote). A speed change from the physical remote shows only in `segments`.
- `device` describes the Bluetooth module of the pad.
- A walk gets its line after 60 seconds. The app rewrites the line every 30 seconds and when the belt stops.
- A new line starts when the pad resets its counters: the belt time or the distance goes down. A step count that goes down does not start a new line, because the pad can report a wrong step count for one sample after a pause.
- `workout` is on a walk that ran a workout: `{"name": "Hill intervals", "file": "hill-intervals.json", "stages_done": 3, "stages": 3, "ended": "completed"}`. `ended` is `completed` after the last stage, and `ended_early` otherwise. The key shows from the first write after the belt runs under the workout, with `ended_early`, so a walk during which the app quit reads as ended early. A second workout in the same walk replaces the key.
- `garmin` is on a walk that the app pushed to Garmin Connect: `{"activity_id": 1234567890, "seconds": 1800}`. `seconds` is the belt time at the push. The key is always the last one.

### `sessions/<start>.jsonl`: the raw data of one walk

One line per event, in time order. A status sample is stored only when it differs from the sample before it, so a stopped belt adds no lines.

```json
{"at": "2026-11-30T10:00:01.657+01:00", "type": "sample", "belt_state": 1, "speed_kmh": 4.5, "mode": 1, "seconds": 1, "distance_km": 0.0, "steps": 2, "frame": "f8a2…fd"}
{"at": "2026-11-30T10:05:00.120+01:00", "type": "command", "command": "nudge", "kmh": 5.0}
{"at": "2026-11-30T10:07:11.000+01:00", "type": "link", "state": "lost"}
```

`frame` is the full 20-byte status frame in hex. It keeps the bytes that the app does not parse.

## Calories

The pad does not report calories. When height and weight are set in Settings, the app estimates them with the height-weight-speed (HWS) equation of Ludlow & Weyand 2016, J Appl Physiol 120(5):481 ([PMID 26679617](https://pubmed.ncbi.nlm.nih.gov/26679617/)):

```text
VO2  = 3.5 + 3.85 + 5.97 · V² / Ht     (ml O2 per kg per minute; V in m/s, Ht in m)
kcal = VO2 · kg · minutes / 1000 · 5
```

- Settings takes the height in centimeters. The app converts it to meters for the equation.
- The estimate is gross: it includes the resting burn (3.5).
- The estimate uses belt time, so pauses add nothing. A link gap adds the belt time that the pad counted during the gap, at the last known speed.
- The panel shows the estimate for the current walk. Height and weight stay on this Mac, in the app's preferences.

## Garmin Connect

The app can add each finished walk to Garmin Connect as a manual activity, through [garmin-cli](https://github.com/PatrykPodworski/garmin-cli). The push is off by default. When it is on, the app sends the walk's start, duration, distance and calories to Garmin.

To turn it on:

1. Install garmin-cli: `uv tool install git+https://github.com/PatrykPodworski/garmin-cli`.
2. Run `garmin auth login` in a terminal.
3. Set height and weight in Settings.
4. Turn on "Push finished walks to Garmin Connect" in Settings. The app shows the path of the `garmin` program it found, or how to install it.

The app looks for `garmin` in `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`, then asks the login shell. A menu bar app does not get the shell's variables, such as `GARMINTOKENS`, so garmin-cli uses its default token folder `~/.garminconnect`.

- **Which walks.** Every walk in `walks.jsonl` that finished after the push was turned on. Walks that finished while the push was off are never pushed.
- **When.** A walk is finished at once when it ended with `Stop` in the panel and the belt did not move after it. A walk that ended in another way (the remote, power off) is finished 10 minutes after the belt last moved, or at once when a newer walk starts. The app checks every minute and at launch.
- **What.** The type is `walking` and the name is "Walking pad". The start is rounded down to the minute. The duration is the belt time, rounded up to whole minutes.
- **Calories.** They are required, because Garmin's own estimate for a manual activity is far too low. Without height and weight, a finished walk waits, and the panel says "Set height and weight in Settings to push walks to Garmin." The walk is pushed when the values are set.
- **A resumed walk.** When the belt moves again before the pad resets its counters, the walk continues on the same line. When it is finished again, the app deletes its earlier activity and pushes the whole walk. Garmin keeps one activity per walk.
- **Errors.** A failed push shows `Garmin: <error>` in the panel until a push succeeds. The app tries the walk again after 15 minutes, and at the next launch.
- **The log.** A pushed walk gets the `garmin` key in `walks.jsonl`.

## Code

- `Sources/WalkbarCore`: logic without Bluetooth or UI. Command frames, status parsing, speed control, the walk log, its summary and the list of past walks, the menu bar text, the workout files and their runner, and the Garmin push plan and garmin-cli runner.
- `Sources/Walkbar`: the CoreBluetooth link (`Pad.swift`), the Garmin sync loop (`GarminSync.swift`), the workouts folder (`WorkoutLibrary.swift`), the SwiftUI panel, the workout editor and the Walks window (`WalksWindow.swift`).

## Tests

```sh
bin/test
```

`Tests/WalkbarCoreTests/Golden` holds the log files that the Python prototype of this app wrote for a set of scenarios. The tests run the same scenarios and compare the files byte for byte.

## Protocol

The pad uses the KingSmith protocol on Bluetooth service `FE00`: notifications on `FE01`, writes without response on `FE02`. The command bytes follow [ph4-walkingpad](https://github.com/ph4r05/ph4-walkingpad) by Dušan Klinec (MIT license). This app uses that project's protocol knowledge and copies none of its code.

## License and trademarks

MIT, see [LICENSE](LICENSE). Walkbar is not affiliated with or endorsed by KingSmith or Garmin. WalkingPad and KingSmith are trademarks of Beijing KingSmith Technology Co., Ltd. Garmin and Garmin Connect are trademarks of Garmin Ltd.
