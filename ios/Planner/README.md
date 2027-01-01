# Planner (iPhone)

Swift app around the Tempo page (`docs/tempo/iphone.html`), shown under its real web address so storage,
sync and YouTube behave as in Safari. It adds haptics and a notification when a focus session ends, plus Home and Lock Screen widgets.

- A copy of the page ships in `Planner/Web/iphone.html` for offline use. A newer published page is downloaded
  on launch and used from the next one, so most page changes need no rebuild.
- Storage keys and the sync path keep the name `tempo`: that is where the data lives.
- Simulator builds read the real store but never write to it (`Web/simulator.js`).
- `Widgets/` holds four widgets (today, countdown, lunar and family days, weekly rhythm). They only read: the newer of
  the app's copy (App Group) and the synced copy. `Shared/` ports the page's calendar and milestone rules; if those
  change in the page, change them there too.
- `Planner/AddTaskIntent.swift` is the "Thêm việc" action for Shortcuts, Siri and the Action button. It adds a task without
  opening the app. `Shared/TaskInbox.swift` writes only if the store has not changed since it was read, and keeps the task
  on the phone until that succeeds.
- `Watch/` is the Apple Watch app (dictate a task into today, list the day, tick and untick) and `WatchWidgets/` its
  watch face buttons. The watch talks to the synced store itself through `TaskInbox`, reading the address once from the published
  page, so it does not follow a custom sync code set on the iPhone. It ships inside the iPhone app; to install it alone, use
  `devicectl` with `Planner.app/Watch/PlannerWatch.app`.
- Focus on the watch (`Watch/FocusView.swift`, `Shared/FocusTimer.swift`) is its own countdown. Only finished sessions are
  written to `flog` in the synced data, by the app or by the watch face widget when the app is closed, so they count in
  the garden and the heroes. A running timer is not shared, because every open page would log it again.
- The focus dial has two looks, one page each: the ticks, and `Watch/Orbit.swift`, a smaller version of the page's `drawFace`
  whose rings show the time left instead of the time of day. The look used last opens next time.
- `Watch/StayOpen.swift` keeps the countdown on screen with the wrist down, using a "mindfulness" extended runtime session
  (`Config/Watch-Info.plist`). watchOS allows an hour at a time; a longer session renews it when the watch is next used.
- To test sync without touching real data, launch a simulator build with
  `PLANNER_TEST_STORE=planner-test-<random>`, then delete that store. Later launches keep using it until the app is
  removed, and simulator builds never write to any other store. Reinstall the watch app to give it a new test store.
- The countdown widget (`Shared/Countdown.swift`) has a "Milestone" setting on the iPhone. The watch face has no settings
  screen, so there each milestone is its own entry in the list; `Watch/Store.swift` refreshes that list when they change.
- Signing: create `Config/Local.xcconfig` with `DEVELOPMENT_TEAM = <team id>` (not committed).

Install on a connected iPhone (repeat every 7 days with a free Apple account):

    cd ios/Planner
    xcodebuild -project Planner.xcodeproj -scheme Planner -configuration Release -derivedDataPath build/device \
      -destination 'platform=iOS,id=<UDID>' -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
    xcrun devicectl device install app --device <UDID> build/device/Build/Products/Release-iphoneos/Planner.app
