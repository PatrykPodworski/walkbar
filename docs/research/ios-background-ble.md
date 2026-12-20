# Can the iPhone app keep the pad link in the background?

Research for [issue 57](https://github.com/PatrykPodworski/walkbar/issues/57), part of the
[iPhone app map (issue 55)](https://github.com/PatrykPodworski/walkbar/issues/55).
Researched 2026-12-20 from Apple's documentation. Each claim cites its source. Claims
marked **Inference** or **Not confirmed** are not stated by Apple.

## Answer

Yes, with limits.

- With the `bluetooth-central` background mode, the app keeps its connection to the pad
  while the phone is locked or the app is in the background. iOS wakes the app for each
  notification from the pad, and the app can write commands to the pad. [1]
- Each wake gives the app about 10 seconds. The app must not use the wake for other work. [1]
- iOS can still end the app to free memory. With state restoration, iOS keeps the
  connection and relaunches the app in the background on the next Bluetooth event. [1]
  iOS does not relaunch the app after the person force-quits it or turns Bluetooth off. [2]
- The app can finish a walk and write it to Health while the phone is locked. Health
  caches the write and merges it when the person unlocks the phone. The app cannot read
  Health data while the phone is locked. [3][4]
- A Live Activity can show the walk on the Lock Screen and in the Dynamic Island. The app
  can update it from the background. Apple documents no rate limit for updates that the
  app makes itself; the documented budget is for push updates. [5][6][7]
- The person must allow Bluetooth and Health access, keep Live Activities on for the app,
  and not force-quit the app during a walk. [2][3][5][8]

The biggest risk for the design: the Mac app asks the pad for its status every second
from a timer (`Sources/Walkbar/Pad.swift`, `pollSeconds` and `poll()`). A background iOS
app gets time when a Bluetooth event wakes it, not from its own timers. The iPhone app
should send the next status request from the handler of the pad's reply. See
[Polling the pad in the background](#polling-the-pad-in-the-background).

## The `bluetooth-central` background mode

### What it allows

- The mode is declared with the `UIBackgroundModes` key and the value
  `bluetooth-central` in `Info.plist`. Xcode adds it when you tick "Uses Bluetooth LE
  accessories" in the Background Modes capability. [1][9]
- "While your app is in the background you can still discover and connect to
  peripherals, and explore and interact with peripheral data. In addition, the system
  wakes up your app when any of the `CBCentralManagerDelegate` or `CBPeripheralDelegate`
  delegate methods are invoked", for example when "a peripheral sends updated
  characteristic values". [1]
- So notifications from the pad (`FE01`) wake the app, and the app may write to the pad
  (`FE02`) while it runs in the background. Apple names "Bluetooth low energy devices that
  deliver data at regular intervals, such as a heart rate monitor" as the use case. [1]
- A connection request does not time out. If the pad goes out of range or turns off, the
  app can call `connect` again and iOS reconnects when the pad comes back. [1]

### What it limits

- "Upon being woken up, an app has around 10 seconds to complete a task." Apps that run
  too long in the background "can be throttled back by the system or killed." [1]
- Apps "should be session based and provide an interface that allows the user to decide
  when to start and stop the delivery of Bluetooth-related events." [1] A walk is such a
  session.
- Apps "should not use being woken up as an opportunity to perform extraneous tasks". [1]
- Background scanning is slower, and `CBCentralManagerScanOptionAllowDuplicatesKey` is
  ignored. [1] This matters only if the app must find the pad while in the background.
  Reconnecting to a known pad uses `connect`, not a scan.
- "Even if your app supports one or both of the Core Bluetooth background execution
  modes, it can't run forever." iOS can end the app to free memory, and active or pending
  connections are then lost unless the app uses state restoration. [1]
- Without the mode, a suspended app gets no Bluetooth events until it returns to the
  foreground. [1]

The main source is Apple's archived *Core Bluetooth Programming Guide* (last updated
2013-09-18). It is old, but current reference pages still point to the same behavior.
In a 2025 forum thread about iOS 26, an Apple engineer wrote that iOS 26 has no major
changes that limit background Bluetooth compared with iOS 18. [10] I found no newer Apple
guide that replaces the archived one.

### Polling the pad in the background

- The Mac app sends `Frame.askStatus` every second from a `Task.sleep` loop and spaces
  commands at least 0.69 s apart (`Sources/Walkbar/Pad.swift`, `commandGapSeconds`).
- Apple says a background app is suspended "shortly after entering the background state"
  unless it has a background mode, and that `bluetooth-central` apps are woken for
  delegate events. [1] Apple does not say that the app's own timers run between wakes.
- **Inference:** a timer loop alone is not reliable in the background. The iPhone app
  should send the next `askStatus` from `peripheral(_:didUpdateValueFor:error:)`, after
  the gap. Each reply then wakes the app, and the app asks again within its ~10 s.
  If a reply is lost, the chain stops; the app needs a way to restart it, for example a
  write with response or the next link event. **Test this on a device** with the screen
  locked for a whole walk.
- **Not confirmed:** whether the pad sends status notifications without being asked. The
  code always asks. If the pad pushes status on its own, polling is not needed in the
  background.

### When iOS ends the app: state preservation and restoration

- Opt in by passing `CBCentralManagerOptionRestoreIdentifierKey` when the app creates its
  `CBCentralManager`. The identifier must be the same on every launch. [1][11]
- For a central manager, iOS keeps track of: the services it scanned for, the peripherals
  it was connected or connecting to, and the characteristics it was subscribed to. [1]
- When one of these tasks completes (for example the pad reconnects or sends a
  notification), iOS relaunches the app in the background. The app must create the
  central manager again with the same identifier. `centralManager(_:willRestoreState:)`
  is then the first delegate method called, with the restored peripherals. [1][12]
- In a scene-based app, `launchOptions` is always `nil`, so the app must store the
  identifier itself (for example in `UserDefaults`) and pass it on every launch. [11]
- If the dictionary in `willRestoreState` has no peripherals, the app must reconnect to
  known devices itself. [12]
- When iOS relaunches the app [2]:

  | Situation | Relaunched? |
  |---|---|
  | App suspended in memory | Not needed: the app is resumed |
  | App removed from memory by iOS | Yes |
  | App crashed | Yes |
  | Person force-quit the app | **No** |
  | Person turned Bluetooth off (Settings or Airplane Mode) | **No** |
  | Airplane Mode toggled, Bluetooth stays on | Yes |
  | Phone restarted | Yes, after the first unlock if the phone has a passcode |

- "The app will be relaunched and restored if and only if it is pending on a specific
  Bluetooth event or action (like scanning, connecting, or a subscribed notification
  characteristic), and this event has occurred." [2]
- **Inference:** iOS restores the Bluetooth connection, not the app's memory. The walk in
  progress (start time, last step count, distance, workout stage) must be saved to a file
  as it changes, so that a relaunched app can continue the same walk. The default file
  protection for app data lets the app read and write its files while the phone is
  locked, after the first unlock since boot. [13][14]

## Finishing a walk and writing it to Health in the background

- "The device encrypts the HealthKit store when the user locks the device. As a result,
  your app may not be able to read data from the store when it runs in the background.
  However, your app can still write to the store, even when the phone is locked. HealthKit
  temporarily caches the data and saves it to the encrypted store as soon as the user
  unlocks the phone." [3]
- A query while the phone is locked fails with `HKError.Code.errorDatabaseInaccessible`.
  "You can, however, still save data." [4]
- So the app can end a walk in the background (the pad stops, or the link is lost) and
  save the step sample, and the optional Health workout, at once. The app must not read
  from Health to decide what to write while the phone is locked (for example, to check for
  a sample it saved earlier). It should keep its own record of what it sent.
- To finish the file and Health writes after the Bluetooth wake ends, the app can ask for
  extra time with `UIApplication.beginBackgroundTask(withName:expirationHandler:)`. Apple
  names "writing data to a file" as a use. Every call needs a matching
  `endBackgroundTask(_:)`, or the system kills the app. [15]
- **Not confirmed:** that `HKWorkoutBuilder` (as opposed to a plain `HKHealthStore.save`)
  works with the phone locked. Apple's statement on writes covers the store in general. [3]

### HealthKit workout sessions on iPhone (option, not needed)

- Since iOS 26, iPhone apps can run an `HKWorkoutSession`. The first time a session
  starts, iOS asks the person to let the app access workout data while the phone is
  locked. The session also gives crash recovery and Siri control from the Lock Screen. [16]
  `HKWorkoutSession` lists iOS 17.0 as its first iOS version [17]; WWDC25 presents the
  iPhone workout features as new. [16]
- On Apple Watch, an active workout session keeps the app running in the background. [18]
  **Not confirmed:** that a session does the same on iPhone. The Background Modes table
  lists "Workout processing" for watchOS only. [9]
- **Inference:** `bluetooth-central` already gives the app background time, and the map
  makes the Health workout a setting. So a workout session is not needed to keep the link.

## Live Activity on the Lock Screen

### What it can show

- A Live Activity appears on the Lock Screen, in the Dynamic Island, in StandBy, on a
  paired Apple Watch and more. It is built with SwiftUI in a widget extension. [5]
- Static and dynamic data together "can't exceed a combined size of 4 KB." [5][6] Steps,
  distance, speed, time and a workout stage fit easily.
- A Live Activity "can't access the network or receive location updates". It shows only
  the data the app or a push gives it. [5]
- Elapsed time can count up on screen without updates, with
  `Text(timerInterval:pauseTime:countsDown:showsHours:)` or a `Text` date style. [19][20]
- It can have buttons and toggles that run an App Intent, for example "stop the belt". [5]
  A `LiveActivityIntent` runs in the app's process "without opening the app". [21]
- It can be active for up to 8 hours. After that iOS ends it; it can stay on the Lock
  Screen up to 4 more hours (12 hours in all). [5] Longer walks are rare, but the app
  should handle the end.
- `staleDate` marks content as old if the app stops updating, for example when the link
  drops. [5]

### Starting and updating it

- "In general, your app needs to be in the foreground to start a Live Activity. You can
  update or end a Live Activity from your app while it runs in the background". [5][6]
  An app intent that conforms to `LiveActivityIntent` can start one from the background. [5][21]
- **Inference:** start the Live Activity when the person starts a walk from the app.
  A walk that starts while the app is in the background (for example from the pad's own
  remote) cannot start a Live Activity, unless a `LiveActivityIntent` starts it.
- Update rate: Apple documents a per-hour budget only for ActivityKit **push**
  notifications. `NSSupportsLiveActivitiesFrequentUpdates` raises that push budget. [7][22]
  Push needs the Push Notifications capability, which a free Apple account does not have. [23]
  Updates the app makes with `Activity.update(_:)` are local and need no server. [6]
- **Not confirmed:** a documented limit for local updates. Apple's design guidance says to
  "Update a Live Activity only when new content is available." [24] **Inference:** update
  when the step count or distance changes (the pad reports these about once a second),
  and let the timer text show time. Test whether iOS throttles updates every second.
- The Live Activity rendering may skip animations on Always-On displays with reduced
  luminance; animations last up to two seconds. [24]

## What the person must do

- **Bluetooth:** allow Bluetooth when iOS asks. The app must have
  `NSBluetoothAlwaysUsageDescription`. [8] The app can check the state with
  `CBManagerAuthorization` (`allowedAlways`, `denied`, `restricted`, `notDetermined`). [25]
  Bluetooth must stay on during the walk. [2]
- **Health:** allow the app to write steps (and workouts, if the setting is on) in the
  Health permission sheet. Permission is per data type. The app needs
  `NSHealthUpdateUsageDescription` (and `NSHealthShareUsageDescription` to read). [3][26]
  The sheet is UI, so the app asks while in the foreground. **Inference:** ask before the
  first walk, not when the first walk ends in the background.
- **Live Activities:** keep Live Activities on for the app in Settings. The app checks with
  `ActivityAuthorizationInfo().areActivitiesEnabled` and `activityEnablementUpdates`. [5][27]
  The app needs `NSSupportsLiveActivities` set to `true`. [28]
- **Do not force-quit the app during a walk.** A force-quit stops background Bluetooth and
  state restoration. [2]
- **After a restart, unlock the phone once.** Until then, iOS does not relaunch the app,
  and Class C files are not readable. [2][13]
- **Not confirmed:** whether Low Power Mode or the Background App Refresh setting affect
  `bluetooth-central`. I found no Apple page that says so either way.

## Free Apple account

- A free Apple account ("Apple Developer" column) can use Background modes, Data protection
  and HealthKit. It cannot use Push notifications. [23]
- So background Bluetooth, Health writes and app-updated Live Activities fit the "free
  account" given in the map. Live Activity push updates do not.
- **Not confirmed:** that a widget extension with a Live Activity installs and runs with
  free signing. It needs no listed capability; not tried in Xcode.

## Things to test on a device

1. Lock the phone during a 30-minute walk. Check that status replies keep coming and the
   walk log has no gap.
2. Send `askStatus` from the reply handler instead of a timer; measure the gap.
3. Kill the app from Xcode during a walk (this simulates an iOS kill, not a force-quit).
   Check that iOS relaunches it on the next pad event and the walk continues.
4. End a walk with the phone locked. Unlock it and check the steps in Health.
5. Update the Live Activity every second for 30 minutes. Check whether updates stop.

## Where I looked

Apple developer documentation (fetched as Markdown from developer.apple.com), Apple's
documentation archive, Apple Platform Security guide, the WWDC25 session transcript, one
Apple Developer Forums thread, and this repo's `Sources/Walkbar/Pad.swift`.

## Sources

1. Apple, *Core Bluetooth Programming Guide: Core Bluetooth Background Processing for iOS
   Apps* (archive, updated 2013-09-18).
   https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html
2. Apple, *Technical Q&A QA1962: Conditions Under Which Bluetooth State Restoration Will
   Relaunch An App* (2017-09-08). https://developer.apple.com/library/archive/qa/qa1962/_index.html
3. Apple, *Protecting user privacy* (HealthKit).
   https://developer.apple.com/documentation/healthkit/protecting-user-privacy
4. Apple, *HKError.Code.errorDatabaseInaccessible*.
   https://developer.apple.com/documentation/healthkit/hkerror/code/errordatabaseinaccessible
5. Apple, *Displaying live data with Live Activities*.
   https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities
6. Apple, *Activity.update(_:)*.
   https://developer.apple.com/documentation/activitykit/activity/update(_:)
7. Apple, *Starting and updating Live Activities with ActivityKit push notifications*,
   section "Determine the update frequency".
   https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications
8. Apple, *NSBluetoothAlwaysUsageDescription*.
   https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothalwaysusagedescription
9. Apple, *Configuring background execution modes*.
   https://developer.apple.com/documentation/xcode/configuring-background-execution-modes
10. Apple Developer Forums, *iOS26 Bluetooth background* (Apple engineer reply).
    https://developer.apple.com/forums/thread/809741
11. Apple, *CBCentralManagerOptionRestoreIdentifierKey*.
    https://developer.apple.com/documentation/corebluetooth/cbcentralmanageroptionrestoreidentifierkey
12. Apple, *centralManager(_:willRestoreState:)*.
    https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:willrestorestate:)
13. Apple Platform Security, *Data Protection classes* ("Class C ... is the default class
    for all third-party app data"). https://support.apple.com/guide/security/data-protection-classes-secb010e978a/web
14. Apple, *FileProtectionType.completeUntilFirstUserAuthentication*.
    https://developer.apple.com/documentation/foundation/fileprotectiontype/completeuntilfirstuserauthentication
15. Apple, *beginBackgroundTask(withName:expirationHandler:)*.
    https://developer.apple.com/documentation/uikit/uiapplication/beginbackgroundtask(withname:expirationhandler:)
16. Apple, WWDC25 session 322, *Track workouts with HealthKit on iOS and iPadOS*.
    https://developer.apple.com/videos/play/wwdc2025/322/
17. Apple, *HKWorkoutSession*. https://developer.apple.com/documentation/healthkit/hkworkoutsession
18. Apple, *Running workout sessions* (watchOS), section "Run in the background".
    https://developer.apple.com/documentation/healthkit/running-workout-sessions
19. Apple, *Text.init(timerInterval:pauseTime:countsDown:showsHours:)*.
    https://developer.apple.com/documentation/swiftui/text/init(timerinterval:pausetime:countsdown:showshours:)
20. Apple, *Displaying dynamic dates in widgets*.
    https://developer.apple.com/documentation/widgetkit/displaying-dynamic-dates
21. Apple, *LiveActivityIntent*. https://developer.apple.com/documentation/appintents/liveactivityintent
22. Apple, *NSSupportsLiveActivitiesFrequentUpdates*.
    https://developer.apple.com/documentation/bundleresources/information-property-list/nssupportsliveactivitiesfrequentupdates
23. Apple, *Supported capabilities (iOS)*.
    https://developer.apple.com/help/account/reference/supported-capabilities-ios
24. Apple, *Human Interface Guidelines: Live Activities*.
    https://developer.apple.com/design/human-interface-guidelines/live-activities
25. Apple, *CBManagerAuthorization*. https://developer.apple.com/documentation/corebluetooth/cbmanagerauthorization
26. Apple, *Authorizing access to health data*.
    https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data
27. Apple, *areActivitiesEnabled*.
    https://developer.apple.com/documentation/activitykit/activityauthorizationinfo/areactivitiesenabled
28. Apple, *NSSupportsLiveActivities*.
    https://developer.apple.com/documentation/bundleresources/information-property-list/nssupportsliveactivities
