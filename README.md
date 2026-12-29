# Relay

A Mac menu bar app that dials, answers and hangs up calls on a Pixel over USB or Wi-Fi, using adb.
Call audio stays on the phone.

## What you need

- macOS 14 or later, and Xcode
- adb: `brew install --cask android-platform-tools`
- USB debugging turned on, on the phone, and this Mac allowed

### Without a cable

1. Put the phone and Mac on the same Wi-Fi, and only use one you trust.
2. On the phone, turn on Developer options > Wireless debugging, open it and tap **Pair device with pairing code**.
3. In Terminal, run `adb pair IP:PORT` with the address shown, then enter the code.

You only pair once, but you may need to turn Wireless debugging on again after restarting the phone.

## Run it

1. Connect the phone by USB or Wi-Fi.
2. Open `Relay.xcodeproj` in Xcode and press **Cmd+R**.
3. Click the phone icon in the menu bar. Relay has no Dock icon or main window.

Or build it in Terminal from this folder:

    xcodebuild -project Relay.xcodeproj -scheme Relay -configuration Release -derivedDataPath build build
    open build/Build/Products/Release/Relay.app

To keep it, quit Relay, then drag `Relay.app` from `build/Build/Products/Release` to Applications.
Then turn on **Open at login** in Relay's menu, so it can ring after a restart.

## Good to know

- Numbers can have 3 to 20 digits and an optional `+` at the start. Spaces and dashes are rejected.
- Type a name or number to search the phone's contacts. Clicking one fills in its number; press Dial to call.
- Contacts are read when the phone connects. Click the reload button after changing one on the phone.
- When the phone rings, a call window appears with Accept and Decline, and the Mac plays Apple's Reflection ringtone.
- The window shows the caller's contact name, or their number if they aren't in contacts. Hidden numbers show as "Unknown caller".
- The X on the call window silences the Mac and hides the window. The phone keeps ringing.
- If a second call comes in while you're on one, the window stays silent and offers Ignore instead of Decline, because adb can't choose which call to end. Use the phone to decline it.
- The call window appears even when a Focus such as Do Not Disturb is on.
- Hang up also declines a call that is ringing.
- The call status is checked about every 1.5 seconds, so it can lag slightly.
- A call you dialed shows "Calling…" until it's picked up. If it never is, Relay shows "Not answered" for 10 seconds.
- If the other person declines, the phone may keep the call open while the network plays a message. Relay shows "Calling…" until the phone ends it, or you can click Hang up.
- New notifications from Instagram, WhatsApp and Google Messages appear on the Mac within about 5 seconds. Choose apps under **Notifications from…** in the menu.
- Silent, ongoing and summary notifications are skipped, and so is anything the phone's Do Not Disturb holds back.
- Notification text, including login codes, stays in the Mac's Notification Center until you clear it.
- Relay doesn't save or log phone numbers, contacts or messages. The phone keeps its own call history as usual.

## Files

- `Relay/ADBClient.swift`: all adb commands, number checks and error messages
- `Relay/ADBNotifications.swift`: reads app notifications from the phone
- `Relay/NotificationMonitor.swift`: finds new notifications and shows them on the Mac
- `Relay/PhoneMonitor.swift`: regular status checks and button actions
- `Relay/MenuView.swift`: the menu
- `Relay/RelayApp.swift`: app startup and menu bar icon
- `Relay/IncomingCallWindow.swift`: the call window and ringtone
- `Relay/OpenAtLoginToggle.swift`: the Open at login switch
