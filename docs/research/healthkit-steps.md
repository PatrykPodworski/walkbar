# How the iPhone app writes a walk's steps to Apple Health

Research for [#56](https://github.com/PatrykPodworski/walkbar/issues/56), part of the map [#55](https://github.com/PatrykPodworski/walkbar/issues/55).
Read on 2026-12-20. Sources are Apple's developer documentation (read as the DocC JSON behind each page), two WWDC session transcripts, and one Apple Support article. Each claim carries its source. "Not confirmed" marks what no source said.

## Short answer

- Write the walk's steps as `stepCount` quantity samples from the iPhone app. Only these samples add to the daily step total. A Health workout adds no steps by itself.
- Give each sample the metadata keys `HKMetadataKeySyncIdentifier` and `HKMetadataKeySyncVersion`. When a walk changes, save it again with the same identifiers and a higher version. HealthKit then replaces the old samples. No delete is needed.
- Split the walk into a few samples, one per clock hour that the walk touches. This follows Apple's advice (samples of an hour or less for step counts) and keeps the walk's steps in the right hours of Health's charts. A walk only grows when it is resumed, so the set of hours never shrinks and no sample is ever left over.
- The app needs the HealthKit capability (entitlement), the `NSHealthUpdateUsageDescription` key, and a call to `requestAuthorization(toShare:read:)` for `stepCount` (and the workout type when the Health workout setting is on).
- macOS has no Health store. The Mac app cannot write to Health.

## 1. One sample per walk, or many

What Apple says:

- A single long sample is better for performance. Many smaller samples show the user how the data changes over time. Apple says to avoid samples of 24 hours or longer. "For less intensive activity, like daily step counts, samples of an hour or less often work best. This lets you produce meaningful daily and hourly graphs." For workouts, "high frequency data (a minute or less per sample)" gives intensity charts. ([Saving data to HealthKit](https://developer.apple.com/documentation/healthkit/saving-data-to-healthkit), section "Balance performance and details")
- "Most sample types have restrictions on duration. If you attempt to save a sample that doesn't meet those restrictions, it fails to save." The limit of a type is in `isMaximumDurationRestricted` and `maximumAllowedDuration`. ([Saving data to HealthKit](https://developer.apple.com/documentation/healthkit/saving-data-to-healthkit); [maximumAllowedDuration](https://developer.apple.com/documentation/healthkit/hksampletype/maximumallowedduration)) Not confirmed: whether `stepCount` has a duration limit. The docs do not list one. Check `HKQuantityType(.stepCount).isMaximumDurationRestricted` on a device.
- `stepCount` is a cumulative type in count units. "Sample data may be condensed and/or coalesced by HealthKit." ([stepCount](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/stepcount))
- A sample's start must not be after its end, else the init throws. ([init(type:quantity:start:end:metadata:)](https://developer.apple.com/documentation/healthkit/hkquantitysample/init(type:quantity:start:end:metadata:)))
- Saving an array is all or nothing: "When saving multiple objects, if any object cannot be saved, none of them are saved." ([save(_:withCompletion:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/save(_:withcompletion:)-47iwb))

What each choice shows in Health's charts:

- One sample per walk: the hourly chart spreads the walk's steps over the whole span from start to end, pauses included. This is an inference, not a documented rule. The basis: Apple describes cumulative samples as having a "rate over time", and says that joining consecutive samples with the same rate "doesn't alter the results of statistics" ([Accessing condensed workout samples](https://developer.apple.com/documentation/healthkit/accessing-condensed-workout-samples)). That only holds if statistics split a sample over time intervals in proportion to time. Not confirmed in any Apple text: how the Health app itself draws a sample that crosses an hour boundary.
- One sample per minute (from the samples file): the chart shows when the user walked and when they paused. Each minute lands in its own hour. This is the most detail, at the cost of about 60 samples per hour of walking.
- One sample per clock hour that the walk touches (recommended): each hour of the day chart gets the steps walked in that hour. Pauses inside an hour are not visible. At most a few samples per walk.

Whatever the split, the samples must add up to the walk's corrected step count. The pad can report one wrong, higher step count after a pause, and the steps then go down without a reset (`Sources/WalkbarCore/WalkLog.swift`, lines 8–9). Per-hour or per-minute steps must come from the corrected series, not from raw differences between samples.

## 2. Replacing the samples of a resumed walk

Option A: sync identifier and version (recommended).

- `HKMetadataKeySyncIdentifier` takes a string. "If you add this key to an object's metadata, you must also add the `HKMetadataKeySyncVersion` key." On save, "the system looks for any existing objects with the same sync identifier. If it finds a match, the system compares the objects' `HKMetadataKeySyncVersion` values. If the new object has a greater sync version, the system replaces the old object with the new one. If the old object is associated with a workout or part of a correlation, the system also replaces the old object in the workout or correlation." Available from iOS 11. ([HKMetadataKeySyncIdentifier](https://developer.apple.com/documentation/healthkit/hkmetadatakeysyncidentifier))
- `HKMetadataKeySyncVersion` takes an `NSNumber`. The new object replaces matching objects "with a lower sync version". ([HKMetadataKeySyncVersion](https://developer.apple.com/documentation/healthkit/hkmetadatakeysyncversion))
- WWDC20: with a sync identifier, "HealthKit ensures that duplicate copies of the sample are not saved". If the same version is saved again, "HealthKit would see that the sample already exists and ignore it". To update, keep the identifier and increase the version; HealthKit "overwrites the previous sample with the new sample". In the demo, saving the same samples many times made no duplicates. ([Synchronize health data with HealthKit, WWDC20 session 10184](https://developer.apple.com/videos/play/wwdc2020/10184/), transcript)
- Not confirmed: whether a save with an equal or lower version returns success or an error. Not confirmed: whether the replacement accepts a new start and end date (the WWDC example changes only the value). Test both on a device before the spec relies on them.

How to apply it to a walk:

- Walk identity: the walk's start does not change when the walk resumes. `WalkRecorder.record` keeps `current.startedAt` for the same walk (`Sources/WalkbarCore/WalkLog.swift`, line 232) and sets it only when a new walk starts (line 236). So the start can be the base of the sync identifier, for example `walkbar.walk.<started_at>.<hour start>`.
- Version: any number that grows with each write of the walk. A write time in milliseconds works if only the iPhone writes to Health, which is the map's given. A revision counter in the walk log also works.
- When a walk resumes, its end only moves later, so it touches the same hours or more. Each existing hour gets a new version and new steps. New hours get new identifiers. No hour disappears, so no sample is left behind.
- If the split is per minute instead, a corrected count can move steps between minutes. Minutes would then need a value of 0 or a delete. The per-hour split avoids this.

Option B: delete and write again.

- The app can delete only objects it saved. `deleteObjects(of:predicate:withCompletion:)` deletes the app's objects of one type that match a predicate. If any object cannot be deleted, none are. ([deleteObjects(of:predicate:withCompletion:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/deleteobjects(of:predicate:withcompletion:)); [delete(_:withCompletion:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/delete(_:withcompletion:)-17hzm))
- A predicate can match a custom metadata key, such as a walk id. ([predicateForObjects(withMetadataKey:allowedValues:)](https://developer.apple.com/documentation/healthkit/hkquery/predicateforobjects(withmetadatakey:allowedvalues:)))
- If the user revokes write permission, the app can no longer delete those objects. Users can always delete any data in the Health app. ([delete(_:withCompletion:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/delete(_:withcompletion:)-78l1m))
- Drawback: the delete and the new save are two calls. If the app stops between them, the walk is missing from Health until the next try. Option A is one save.

## 3. Overlap with other sources, and the daily total

- Statistics queries "automatically merge the data from all of your data sources before performing the calculations", unless the `separateBySource` option is set. ([HKStatistics](https://developer.apple.com/documentation/healthkit/hkstatistics))
- Health ranks sources. The default order is: data the user enters by hand, then data from iPhone, iPad and Apple Watch, then data from apps and Bluetooth devices. "If multiple sources contribute the same data type, the data source at the top will take priority over others." The user can reorder sources or turn off a third-party source in Data Sources & Access. ([Apple Support: Manage Health data on your iPhone, iPad, or Apple Watch](https://support.apple.com/en-us/108779))
- The same page says two different things about new sources: "When you add a new data source, it appears above all apps and devices that contribute data in Health", and "New apps or devices that you add are listed at the top automatically, above your iPhone or iPad." So the app's place in the list is not certain. Check it on a device after the first write.
- The app's step samples count toward the daily total. The total is a merged sum of `stepCount` samples from all enabled sources, and the app is one source. Not confirmed: the exact rule Health uses where two sources overlap in time (the Apple developer pages read here say only "merge"; the Support page says the top source "will take priority"). A developer forum reply says `HKStatisticsQuery` gives the same de-duplicated total as the Health app ([forum thread 759709](https://developer.apple.com/forums/thread/759709)); that is a forum post, not Apple documentation.
- For this app, the map says no other device counts steps on the pad, so overlap does not need handling ([#55](https://github.com/PatrykPodworski/walkbar/issues/55), Givens). If an iPhone in a pocket did count steps, the user's source order would decide which count wins for that time.
- Do not set `HKMetadataKeyWasUserEntered` to true. It marks data the user entered by hand ([HKMetadataKeyWasUserEntered](https://developer.apple.com/documentation/healthkit/hkmetadatakeywasuserentered)), and hand-entered data has the top priority ([Apple Support](https://support.apple.com/en-us/108779)).

## 4. Do a Health workout's steps count toward the daily total

- No, not by themselves. An `HKWorkout` stores a summary (duration, total distance, total energy) and acts as a container for other samples. It has no step total property. ([HKWorkout](https://developer.apple.com/documentation/healthkit/hkworkout))
- Statistics queries work with quantity samples only. "If you want to calculate statistics over workouts or correlation samples, you must perform the appropriate query and process the data yourself." ([HKStatisticsQuery](https://developer.apple.com/documentation/healthkit/hkstatisticsquery); [HKStatisticsCollectionQuery](https://developer.apple.com/documentation/healthkit/hkstatisticscollectionquery))
- Steps reach the daily total only as `stepCount` samples. Samples associated with a workout are ordinary saved samples: associating them "automatically saves" them. ([add(_:to:completion:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/add(_:to:completion:)); [Adding samples to a workout](https://developer.apple.com/documentation/healthkit/adding-samples-to-a-workout))
- `HKWorkout.statistics(for:)` and `allStatistics` (iOS 16+) compute a workout's figures from its associated quantity samples. ([statistics(for:)](https://developer.apple.com/documentation/healthkit/hkworkout/statistics(for:)); [allStatistics](https://developer.apple.com/documentation/healthkit/hkworkout/allstatistics))
- To avoid a double count, associate the same step samples with the workout. Do not write a second set.
- "If a workout has summary information, it also needs a set of associated samples that add up to the summary's total." ([HKWorkout](https://developer.apple.com/documentation/healthkit/hkworkout))
- On iOS, a workout counts toward the Exercise ring by its duration, toward the Move ring by its associated active energy samples, and toward Stand by one hour per clock hour it overlaps. ([HKWorkout](https://developer.apple.com/documentation/healthkit/hkworkout), "Fill the Activity rings")

Building the workout:

- Use `HKWorkoutBuilder` (iOS 12+): `init(healthStore:configuration:device:)`, `beginCollection(withStart:)`, `add(_:)` for samples, `endCollection(withEnd:)`, then `finishWorkout`, which "creates the workout, using the samples and events added to the builder, and saves it". ([HKWorkoutBuilder](https://developer.apple.com/documentation/healthkit/hkworkoutbuilder); [finishWorkout(completion:)](https://developer.apple.com/documentation/healthkit/hkworkoutbuilder/finishworkout(completion:)))
- The `HKWorkout` initializers and `HKHealthStore.add(_:to:completion:)` are deprecated since iOS 17 with the message "Use HKWorkoutBuilder". ([init(activityType:start:end:duration:totalEnergyBurned:totalDistance:metadata:)](https://developer.apple.com/documentation/healthkit/hkworkout/init(activitytype:start:end:duration:totalenergyburned:totaldistance:metadata:)); [add(_:to:completion:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/add(_:to:completion:)))
- `HKWorkoutBuilder` has no macOS availability. ([HKWorkoutBuilder](https://developer.apple.com/documentation/healthkit/hkworkoutbuilder))
- Workouts are "mostly immutable": the properties cannot change after creation, but samples can still be added. ([HKWorkout](https://developer.apple.com/documentation/healthkit/hkworkout))
- When a resumed walk replaces its step samples by sync identifier, HealthKit also replaces them inside the workout ([HKMetadataKeySyncIdentifier](https://developer.apple.com/documentation/healthkit/hkmetadatakeysyncidentifier)). But the workout's own end date does not change.
- Not confirmed: whether a workout can itself carry a sync identifier and be replaced by a higher version. The key is documented on `HKObject` metadata in general, and `HKWorkout` is an `HKObject`, but no page shows it for a workout. Not confirmed: whether deleting a workout also deletes its associated samples. Not confirmed: whether `HKWorkoutBuilder.add(_:)` accepts samples that are already saved. Test these before the spec picks a way to update the Health workout of a resumed walk.

## 5. Permission flow and declarations

- Add the HealthKit capability in Xcode. This adds the `com.apple.developer.healthkit` entitlement. Do not select Clinical Health Records. ([Setting up HealthKit](https://developer.apple.com/documentation/healthkit/setting-up-healthkit); [HealthKit Entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.healthkit))
- Xcode adds `healthkit` to the required device capabilities. Remove it if the app should also install on devices without HealthKit. ([Setting up HealthKit](https://developer.apple.com/documentation/healthkit/setting-up-healthkit))
- Set `NSHealthUpdateUsageDescription` (message for writing). It "is required if your app uses APIs that update the user's health data." Set `NSHealthShareUsageDescription` only for reading. "You must set the usage keys, or your app will crash when you request authorization." ([NSHealthUpdateUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nshealthupdateusagedescription); [requestAuthorization(toShare:read:completion:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/requestauthorization(toshare:read:completion:)))
- Call `HKHealthStore.isHealthDataAvailable()` before any other HealthKit call. Keep one long-lived `HKHealthStore`. ([Setting up HealthKit](https://developer.apple.com/documentation/healthkit/setting-up-healthkit))
- Request write access with `requestAuthorization(toShare:read:)` (async, iOS 15+), or the SwiftUI modifier `healthDataAccessRequest` from HealthKitUI. Share types: `HKQuantityType(.stepCount)`, plus `HKObjectType.workoutType()` when the Health workout setting is on (plus `distanceWalkingRunning` and `activeEnergyBurned` if the workout carries a distance or energy total). The sheet appears only for types the user has not yet decided on. ([requestAuthorization(toShare:read:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/requestauthorization(toshare:read:)); [Authorizing access to health data](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data))
- Each data type has separate read and share permissions. Permission can be asked later, when the data is first needed. ([Authorizing access to health data](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data))
- Before each save, check `authorizationStatus(for:)`. Without a request, saves fail with `errorAuthorizationNotDetermined`; after a denial, with `errorAuthorizationDenied`. This status covers sharing only; the app cannot learn whether read access was granted. With share permission but no read permission, the app sees only its own samples. ([Authorizing access to health data](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data); [authorizationStatus(for:)](https://developer.apple.com/documentation/healthkit/hkhealthstore/authorizationstatus(for:)))
- The user can change the app's permissions at any time in Settings or Health. ([Authorizing access to health data](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data))
- The app can write while the phone is locked; HealthKit caches the data and saves it after unlock. Reads may fail in the background while the phone is locked. ([Protecting user privacy](https://developer.apple.com/documentation/healthkit/protecting-user-privacy))
- For sharing with others later: an app that uses HealthKit must have a privacy policy, and HealthKit data must not go to advertising or third parties without consent. ([Protecting user privacy](https://developer.apple.com/documentation/healthkit/protecting-user-privacy)) This belongs to the map's "Not yet specified" item on sharing.

## 6. macOS

- No. "While the HealthKit framework is available on iPadOS 16 and earlier and on MacOS 13 and later, these devices don't have a copy of the HealthKit store." They "can't read or write HealthKit data, and calls to `isHealthDataAvailable()` return false." ([About the HealthKit framework](https://developer.apple.com/documentation/healthkit/about-the-healthkit-framework); [isHealthDataAvailable()](https://developer.apple.com/documentation/healthkit/hkhealthstore/ishealthdataavailable()))
- Other calls on such a device fail with `errorHealthDataUnavailable`. ([Setting up HealthKit](https://developer.apple.com/documentation/healthkit/setting-up-healthkit))
- The HealthKit entitlement page lists iOS, iPadOS and visionOS only. ([HealthKit Entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.healthkit))
- So the shared code can import HealthKit on the Mac, but only the iPhone app writes. Not confirmed: the behavior of an iPhone app that runs on an Apple silicon Mac; no page read covers it.

## Where I looked

- Apple developer documentation, HealthKit and Bundle Resources: the pages linked above, read through `developer.apple.com/tutorials/data/documentation/<path>.json` on 2026-12-20.
- WWDC20 session 10184 transcript (sync identifiers). The WWDC17 session 221 page had no transcript text about sync identifiers.
- Apple Support article 108779 (source priority).
- This repo at `e7ba837`: `Sources/WalkbarCore/WalkLog.swift`.
- Not found in any Apple text: the Health app's exact rule for overlapping sources, how it draws a sample across an hour boundary, and whether `stepCount` has a maximum sample duration.
