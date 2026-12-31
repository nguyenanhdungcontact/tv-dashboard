# Planner (iPhone)

Swift app around the Tempo page (`docs/tempo/iphone.html`), shown under its real web address so storage,
sync and YouTube behave as in Safari. It adds haptics and a notification when a focus session ends.

- A copy of the page ships in `Planner/Web/iphone.html` for offline use. A newer published page is downloaded
  on launch and used from the next one, so most page changes need no rebuild.
- Storage keys and the sync path keep the name `tempo`: that is where the data lives.
- Simulator builds read the real store but never write to it (`Web/simulator.js`).
- Signing: create `Config/Local.xcconfig` with `DEVELOPMENT_TEAM = <team id>` (not committed).

Install on a connected iPhone (repeat every 7 days with a free Apple account):

    cd ios/Planner
    xcodebuild -project Planner.xcodeproj -scheme Planner -configuration Release -derivedDataPath build/device \
      -destination 'platform=iOS,id=<UDID>' -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
    xcrun devicectl device install app --device <UDID> build/device/Build/Products/Release-iphoneos/Planner.app
