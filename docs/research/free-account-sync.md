# Walk log sync on a free Apple account

Research for [#58](https://github.com/PatrykPodworski/walkbar/issues/58), part of the map [#55](https://github.com/PatrykPodworski/walkbar/issues/55). Researched 2026-12-20.

Question: which transport can sync the walk log between the Mac app and the iPhone app, both ways, on a free Apple account?

## Answer

Use a folder in iCloud Drive. The person picks it once in the iPhone app with the Files picker. The app keeps a bookmark to it. The Mac app reads and writes the same folder on disk. Apple's documentation lists no iCloud entitlement for this path, and the free account cannot get one anyway. Sync then runs through iCloud Drive itself, not through the app.

To avoid iCloud conflicts, each device writes only its own files. For example, `walks-<device>.jsonl`. Each app reads all files and merges them. Then two devices never change one file, so iCloud never has to choose a winner.

A direct transfer on the local network (Multipeer Connectivity, or Bonjour with Network framework) also works on a free account. But it syncs only when both apps run and are on the same network, and iOS stops it in the background. It can be a later addition, not the base.

Not tried on a device yet. The main unknowns are listed in [What is not confirmed](#what-is-not-confirmed).

## Givens from the code

- The Mac app keeps the walk log in `~/Library/Application Support/Walkbar/walks.jsonl`, one JSON line per walk, and one samples file per walk next to it (`Sources/Walkbar/Pad.swift`, `Sources/WalkbarCore/WalkLog.swift`).
- The Mac app rewrites `walks.jsonl` in place: `flush()` replaces the last line while a walk runs, and `markPushed` edits a line after a Garmin push. Both write the whole file atomically (`Sources/WalkbarCore/WalkLog.swift`). If two devices did this to one shared file, they would conflict.
- The Mac app is signed ad hoc and is not sandboxed: `bin/build-app` runs `codesign --force --sign -` with no entitlements, and `Info.plist` has no sandbox key. So it can read any path the user can, including the iCloud Drive folder.

## What a free account can use

From [Apple's capability table for iOS](https://developer.apple.com/help/account/reference/supported-capabilities-ios), column "Apple Developer" (the free agreement, "No cost is associated with this agreement and developers can't distribute apps"). I read the check marks from the page's HTML.

| Capability | Free account |
| --- | --- |
| iCloud: CloudKit | no |
| iCloud: iCloud documents | no |
| iCloud: iCloud key-value storage | no |
| Push notifications | no |
| Background modes | yes |
| App groups | yes |
| HealthKit | yes |
| Keychain sharing | yes |
| Multipath, Network extensions | no |

The table has no row for the multicast networking entitlement. That entitlement "requires permission from Apple before you can use it in your app" ([com.apple.developer.networking.multicast](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.multicast)). I assume a free account cannot get it. Not confirmed.

## Option 1: a folder in iCloud Drive, picked in the Files picker

### Does it work without the iCloud entitlement?

Apple's article [Providing access to directories](https://developer.apple.com/documentation/uikit/providing-access-to-directories) says:

- "In iOS 13, users can select a directory from any of the available file providers using a `UIDocumentPickerViewController`. The document picker returns a security-scoped URL for the directory that permits your app to access content outside its container."
- The URL "lets your app recursively access the directory and all of its contents, which includes accessing any new items you add to the directory in the future."
- "Your app can even save a bookmark for this URL, letting it access the directory the next time it launches."

The article, the [`UIDocumentPickerViewController`](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller) page and its requirements list name no iCloud entitlement. The entitlement appears only for an app's own iCloud container: the [iCloud Design Guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/iCloudDesignGuide/Chapters/DesigningForDocumentsIniCloud.html) says "Apps must request entitlements to access iCloud container directories". A folder the user picks in iCloud Drive is not the app's container.

So the docs support it. I did not find a sentence that says "no entitlement needed" in so many words, and I did not build it. Confirm with a free-account build (see the test at the end).

### What the iPhone app must do

From [Providing access to directories](https://developer.apple.com/documentation/uikit/providing-access-to-directories) and [`UIDocumentPickerViewController`](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller):

- Show `UIDocumentPickerViewController(forOpeningContentTypes: [.folder])`.
- Call `startAccessingSecurityScopedResource()` before access and `stopAccessingSecurityScopedResource()` after.
- "Use a file coordinator to perform read or write operations on the URL's contents."
- Save a bookmark. The article uses `.minimalBookmark`. The picker page says to pass `withSecurityScope`. The two pages disagree. `withSecurityScope` is a macOS option in my understanding, so try the article's form first. Not confirmed.
- On resolve, check `bookmarkDataIsStale` and make a new bookmark if it is stale.
- Be ready to lose access: the app appears in "Settings > Privacy > Files and Folders", and "users can revoke or restore permission for each app at any time". `startAccessingSecurityScopedResource()` and reads and writes can fail.

### How iOS downloads files that iCloud removed from the device

- On iOS, iCloud sends a new file's metadata first, and the app must ask for the data: "You implicitly download a file by trying to access that file by using methods in the NSFileCoordinator class, or you explicitly download the file by invoking the startDownloadingUbiquitousItemAtURL:error: method" ([iCloud Design Guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/iCloudDesignGuide/Chapters/DesigningForDocumentsIniCloud.html)).
- A coordinated read of a file that is not local blocks: "If the device has not yet downloaded the file at the given URL, this method blocks (potentially for a long time) while the file is downloaded. If the file cannot be downloaded, this method fails" ([`coordinate(readingItemAt:options:error:byAccessor:)`](https://developer.apple.com/documentation/foundation/nsfilecoordinator/coordinate(readingitemat:options:error:byaccessor:))). So do not do it on the main thread.
- [`startDownloadingUbiquitousItem(at:)`](https://developer.apple.com/documentation/foundation/filemanager/startdownloadingubiquitousitem(at:)) starts the download without blocking. "If the item exists locally, calling this method synchronizes the local copy with the version in the cloud."
- [`ubiquitousItemDownloadingStatusKey`](https://developer.apple.com/documentation/foundation/urlresourcekey/ubiquitousitemdownloadingstatuskey) tells "whether a local copy exists and whether that copy is the most current version".
- After the first download, "the system automatically downloads changes when it can", and on iOS changes are pulled "when the app that owns the files comes to the foreground" ([iCloud Design Guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/iCloudDesignGuide/Chapters/DesigningForDocumentsIniCloud.html)). The guide is from 2015 and talks about the app's own container. For a picked folder, the app does not own the files. So the app should call `startDownloadingUbiquitousItem(at:)` for each walk file each time it comes to the foreground, and read the downloading status.
- To find new files without a scan, [`NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope`](https://developer.apple.com/documentation/foundation/nsmetadataqueryaccessibleubiquitousexternaldocumentsscope) searches "documents outside the app's container" that "the user previously opened using a document picker view controller". Whether it covers files inside a picked folder that the app never opened one by one is not stated. A plain directory listing inside a coordinated read of the folder also works, as the article's sample does.

### How the Mac app gets the files

- The Mac app reads the folder under `~/Library/Mobile Documents/com~apple~CloudDocs/`. The path is the standard iCloud Drive location; I did not find an Apple page that documents it.
- The 2015 guide calls the Mac a "greedy peer" that downloads every file at once. That is no longer always true: with Optimize Mac Storage, "Your Mac can automatically store documents in iCloud when more space is needed" ([Apple Support](https://support.apple.com/guide/mac-help/store-files-in-icloud-drive-mchle5a61431/mac)). Then a file can be on disk without its data.
- `man setiopolicy_np` (macOS 26 on this machine) says the system default policy for dataless files is `IOPOL_MATERIALIZE_DATALESS_FILES_OFF`. So a plain read of an evicted file may fail instead of downloading it. I could not confirm how this plays out for a normal app. The safe path is the same as on iOS: read through `NSFileCoordinator`, whose read waits for the download, or call `startDownloadingUbiquitousItem(at:)` first. Whether that call works on a path outside an app's own container is not confirmed.
- macOS may ask the person to allow the Mac app to read iCloud Drive. I found no Apple page that says when. Apple's [files and folders page](https://support.apple.com/guide/mac-help/control-access-to-files-and-folders-on-mac-mchld5a35146/mac) names only Desktop, Downloads and Documents. Not confirmed. The Mac app is signed ad hoc, and each build has a new signature, so such a prompt may come back after each build. Not confirmed.

### How file coordination works

- [`NSFileCoordinator`](https://developer.apple.com/documentation/foundation/nsfilecoordinator) "coordinates the reading and writing of files and directories among multiple processes". Use a new coordinator for each operation; "There is no benefit to keeping a file coordinator object past the length of the planned operation."
- A coordinated read of a file waits for writers of the same file, and does not wait for other readers ([`coordinate(readingItemAt:…)`](https://developer.apple.com/documentation/foundation/nsfilecoordinator/coordinate(readingitemat:options:error:byaccessor:))).
- On iOS, a granted coordinated read or write "will automatically begin a background task". If the app is suspended while it waits, the request is cancelled with `NSUserCancelledError`. If the background task expires, the process is terminated ([`NSFileCoordinator`](https://developer.apple.com/documentation/foundation/nsfilecoordinator)).
- An [`NSFilePresenter`](https://developer.apple.com/documentation/foundation/nsfilepresenter) gets notified of changes: [`presentedSubitemDidChange(at:)`](https://developer.apple.com/documentation/foundation/nsfilepresenter/presentedsubitemdidchange(at:)) for a file inside a presented folder. Presenters "are not notified about changes made directly using low-level read and write calls to the file. Only changes that go through a file coordinator result in notifications." So the Mac app must write through a coordinator too, or the iPhone app (and iCloud) will not learn of the change at once.
- On iOS, remove the presenter when the app goes to the background and add it again in the foreground. Otherwise "any other processes that perform a coordinated read or write on the presented file can deadlock" ([`NSFilePresenter`](https://developer.apple.com/documentation/foundation/nsfilepresenter)).
- Coordination is local to one device. It orders the iPhone app against the iCloud process on the iPhone, and the Mac app against the iCloud process on the Mac. It does not lock a file across devices. Conflicts between devices go through versions (next section).

### What iCloud does when two devices change one file

- "For files in the cloud, there is usually only one version of the file at any given time. However, additional file versions may be created in cases where two different computers attempt to save the file to the cloud at the same time. In that case, one file is chosen as the current version and any other versions are tagged as being in conflict with the original" ([`NSFileVersion`](https://developer.apple.com/documentation/foundation/nsfileversion)).
- The app finds them with [`ubiquitousItemHasUnresolvedConflictsKey`](https://developer.apple.com/documentation/foundation/urlresourcekey/ubiquitousitemhasunresolvedconflictskey) and [`NSFileVersion.unresolvedConflictVersionsOfItem(at:)`](https://developer.apple.com/documentation/foundation/nsfileversion/unresolvedconflictversionsofitem(at:)), merges, marks them resolved and removes them. "When done resolving a conflict, be sure to delete any out-of-date document versions" ([iCloud Design Guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/iCloudDesignGuide/Chapters/DesigningForDocumentsIniCloud.html)).
- If no app resolves it, the current version silently wins. For `walks.jsonl`, that means a walk recorded on the losing device disappears from the current file.
- Whether iCloud Drive also makes a visible "name 2" copy in some cases, I could not find in Apple's docs.

Design that avoids this: each device appends only to files it alone writes, such as `walks-<device id>.jsonl` and its own samples files. A change to a walk recorded on the other device (such as "pushed to Garmin") goes into the writer's own file as a new line, not as an edit of the other device's line. Each app merges all files when it reads. Then iCloud never sees two writers on one file. This changes the current in-place rewrite of `walks.jsonl` (see [Givens from the code](#givens-from-the-code)).

### Needs, limits, when it syncs

- Needs: iCloud Drive turned on, on both devices, with the same Apple account. iOS 13 or later. One pick in the Files picker on the iPhone. The Mac app knows the folder path (a setting, or the same folder name by convention).
- Limits: the person can revoke access in Settings. The bookmark may go stale. Files count against the person's iCloud storage (the log is small). If iCloud Drive is off or full, nothing syncs and nothing says why, unless the app checks the downloading and uploading status. Sync delay depends on iCloud, not on the app; Apple gives no figure.
- When it syncs: the Mac pulls changes soon after they reach iCloud, while the file is not evicted ("In OS X, changes are pulled immediately", 2015 guide). The iPhone pulls when the app asks, in practice when it comes to the foreground. Uploads happen in the iCloud process, so they go on after the app is suspended. I found no Apple page that states this for iOS; not confirmed.
- Works with the 7-day free signing: when Xcode reinstalls the app over itself, the app's container stays, so the saved bookmark stays. Whether the permission in Settings > Privacy > Files and Folders survives a reinstall is not confirmed.

The same picker also offers other file providers, such as Dropbox or Google Drive ("any of the available file providers", [Providing access to directories](https://developer.apple.com/documentation/uikit/providing-access-to-directories)). The Mac app could read that provider's folder on disk in the same way. Not tested.

## Option 2: direct transfer on the local network

### Multipeer Connectivity

- Uses "infrastructure Wi-Fi networks, peer-to-peer Wi-Fi, and Bluetooth personal area networks" on iOS, and "infrastructure Wi-Fi, peer-to-peer Wi-Fi, and Ethernet" on macOS ([Multipeer Connectivity](https://developer.apple.com/documentation/multipeerconnectivity)). So it can work without a shared Wi-Fi network, over peer-to-peer Wi-Fi.
- "If the app moves into the background, the framework stops advertising and browsing and disconnects any open sessions" ([Multipeer Connectivity](https://developer.apple.com/documentation/multipeerconnectivity)). So the iPhone app must be in the foreground.
- Sends messages, files ("resources") and streams; up to 8 peers in a session ([`MCSession`](https://developer.apple.com/documentation/multipeerconnectivity/mcsession)).
- Needs `NSLocalNetworkUsageDescription` and the service type in `NSBonjourServices` as `_<type>._tcp` ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)). No capability from the table and no multicast entitlement, because it uses a declared service type. The person must allow Local Network access on the iPhone, and on the Mac from macOS 15 ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)).

### Bonjour with Network framework (`NWListener`, `NWBrowser`)

- The Mac app listens and advertises a Bonjour service; the iPhone app browses and connects. Plain TCP, so the app defines its own protocol.
- Needs the same two `Info.plist` keys. "Browsing for Bonjour services" and "Registering a service with Bonjour" require local network access. Multicast entitlement only for "arbitrary Bonjour service types" or browsing all types ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)).
- Needs both devices on the same local network (Wi-Fi or Ethernet, not cellular or VPN, per TN3179's definition of a local network).
- In the background, iOS gives an app short runtime: up to 30 seconds for a `BGAppRefreshTask`, at a time the system picks, or a limited time after `beginBackgroundTask` ([Choosing background strategies](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app)). If Local Network permission is still undetermined, a background attempt is denied without a prompt ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)).

### Needs, limits, when it syncs (both)

- Needs: both apps running, near each other or on one network, Local Network permission on both devices (Mac from macOS 15).
- Limits: no sync when the Mac is asleep, off or away. The iPhone app must be open (Multipeer) or get a rare background slot (Bonjour). The apps must merge two logs themselves and handle a lost connection halfway. The Mac app's ad hoc signature may make macOS ask for Local Network permission again after each build; not confirmed.
- When it syncs: when the iPhone app opens while the Mac app runs nearby. Fast when it works.

## Option 3: other ways without a paid account

- A server the person runs (on the Mac or elsewhere), reached over HTTPS. No Apple capability needed. Works anywhere with internet. Costs a server and its upkeep; out of proportion for one person's walk log.
- Bluetooth LE between the Mac and the iPhone, with the Mac as a peripheral. CoreBluetooth is already in the Mac app. Not researched in depth; same limits as Option 2 (both apps running, close by), and slow for files.
- Finder file sharing over USB (`UIFileSharingEnabled`): manual, not sync. Not researched further.
- App groups and keychain sharing are free, but they share data only between apps on one device. They do not help across devices.

## What a paid account would change

- iCloud documents: the app gets its own container in iCloud Drive (an app folder via `NSUbiquitousContainers`), with no picker and no bookmark ([iCloud Design Guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/iCloudDesignGuide/Chapters/DesigningForDocumentsIniCloud.html)). The same per-device file design carries over. So a free-account folder design does not block a later move.
- CloudKit: records instead of files, with push notifications on change through database subscriptions ([`CKDatabaseSubscription`](https://developer.apple.com/documentation/cloudkit/ckdatabasesubscription)). This is the only option that wakes the iPhone app when the Mac adds a walk. Background pushes are rate-limited: more than three an hour gets limited ([Choosing background strategies](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app)).
- Key-value storage: too small and not meant for a log; not a candidate.
- Push notifications for a person's own server.
- The multicast entitlement can be requested. Not needed for the options above.
- Longer signing than 7 days, and TestFlight or App Store for sharing (given in [#55](https://github.com/PatrykPodworski/walkbar/issues/55)).

## Recommendation

Option 1 with one writer per file. It is the only free option that syncs when the two devices are never on at the same time, and it moves to an app container or CloudKit later without a new file format. Option 2 can be added later if the iCloud delay turns out too long.

## What is not confirmed

- That a free-account build can pick an iCloud Drive folder and read and write in it. The docs name no entitlement, but I did not test it.
- Which bookmark option works on iOS (`.minimalBookmark` in the article, `withSecurityScope` on the picker page).
- How the Mac app reads a file that Optimize Mac Storage evicted: a plain read, a coordinated read, or `startDownloadingUbiquitousItem(at:)` outside the app's container.
- Whether macOS asks the Mac app for permission to read iCloud Drive or the local network, and whether an ad hoc build asks again after each rebuild.
- Whether iOS uploads changes after the app is suspended, and how long iCloud takes to deliver a change to the other device.
- Whether `NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope` finds new files inside a picked folder.
- Whether the Files and Folders permission survives a reinstall from Xcode.
- Where I looked: Apple developer documentation (pages linked above, read through their JSON data), the archived iCloud Design Guide, TN3179, Apple Support pages, the `setiopolicy_np` man page on macOS 26, and this repo's code.

## Test that settles most of it

One afternoon, before the spec is final: a throwaway iOS app signed with the free account. It picks a folder in iCloud Drive, saves a bookmark, and appends a line to `test-iphone.jsonl` with a coordinated write. On the Mac, a script appends to `test-mac.jsonl` in the same folder through `NSFileCoordinator`. Check: the pick works without an entitlement; each side sees the other's line, and how long it takes; the bookmark works after the app restarts and after a reinstall from Xcode; a file evicted on the Mac with `brctl evict` can still be read.
