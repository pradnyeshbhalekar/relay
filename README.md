# Relay

A Mac menu bar app that dials, answers and hangs up calls on a Pixel over USB, using adb.
Call audio stays on the phone.

## What you need

- macOS 14 or later, and Xcode
- adb: `brew install --cask android-platform-tools`
- USB debugging turned on, on the phone, and this Mac allowed
- Wireless debugging turned off, so the phone isn't listed twice

## Run it

1. Plug in the phone.
2. Open `Relay.xcodeproj` in Xcode and press **Cmd+R**.
3. Click the phone icon in the menu bar. Relay has no Dock icon or main window.
4. Allow notifications when macOS asks, so Relay can tell you when the phone rings.

Or build it in Terminal from this folder:

    xcodebuild -project Relay.xcodeproj -scheme Relay -configuration Release -derivedDataPath build build
    open build/Build/Products/Release/Relay.app

To keep it, quit Relay, then drag `Relay.app` from `build/Build/Products/Release` to Applications.

## Good to know

- Numbers can have 3 to 20 digits and an optional `+` at the start. Spaces and dashes are rejected.
- Type a name or number to search the phone's contacts. Clicking one fills in its number; press Dial to call.
- Contacts are read when the phone connects. Click the reload button after changing one on the phone.
- When the phone rings, Relay and the Mac notification show the caller's contact name, or their number if they aren't in contacts. Hidden numbers show as "Unknown caller".
- The notification disappears when the ringing stops, so check the phone for missed calls.
- Hang up also declines a call that is ringing.
- The call status is checked about every 1.5 seconds, so it can lag slightly.
- A call you dialed shows "Calling…" until it's picked up. If it never is, Relay shows "Not answered" for 10 seconds.
- If the other person declines, the phone may keep the call open while the network plays a message. Relay shows "Calling…" until the phone ends it, or you can click Hang up.
- Relay doesn't save or log phone numbers or contacts. The phone keeps its own call history as usual.
- No ring notification? Check System Settings > Notifications > Relay.

## Files

- `Relay/ADBClient.swift`: all adb commands, number checks and error messages
- `Relay/PhoneMonitor.swift`: regular status checks and button actions
- `Relay/MenuView.swift`: the menu
- `Relay/RelayApp.swift`: app startup, menu bar icon and ring notification
