# Relay

A Mac menu bar app that dials, answers and hangs up calls on a Pixel over Wi-Fi.
It uses a small companion app on the phone, with adb for setup and as a backup.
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

## Set up the companion app

With the app in the `companion` folder, calls, contacts, texts, notifications and replies work without adb or Wireless debugging. Build it with JDK 17 and install it while the phone is connected through adb:

    cd companion
    ./gradlew :app:assembleRelease
    adb install -r app/build/outputs/apk/release/app-release.apk

1. On the phone, open **Relay**, tap buttons 1 to 5: notification access, running in background, calls and contacts, texts, and links and Ring my phone.
2. On the Mac, click **Pair phone** in Relay's menu while adb is still connected. Allow local network access if macOS asks.
3. When **Phone app** says **Ready**, you can turn off Wireless debugging.

To reply, hover over a notification, click **Reply**, type and press **Send**.

- The phone and Mac must be on the same Wi-Fi. The link is encrypted, and only the paired Mac can use it.
- You can only reply while the notification is still on the phone, and only if its app offers Reply.
- Relay knows when the phone has handed a reply to the app, not whether it was delivered.
- Pairing also allows "manage ongoing calls" for the companion app, because Android has no switch for it. To undo it, run `adb shell appops set local.relay.companion MANAGE_ONGOING_CALLS default` or uninstall the app.
- If the companion app isn't connected, Relay uses adb when it's available.

## Texts

- The **Messages** tab shows your latest 50 texts by conversation, including RCS chats. It needs the companion app.
- Click **Text** next to Dial to text a number or contact.
- Texts you send always go as SMS from the phone's number, even in RCS chats, and your carrier may charge for them.
- Relay says a text was sent once the mobile network accepts it, not when it's delivered.
- Reading a text on the Mac doesn't mark it as read on the phone. Group chats can only be read.
- **Copy code** appears under texts with a login code. Android may hold back some specially formatted codes for three hours.

## Battery, Ring phone and links

These need the companion app.

- The menu shows the phone's battery. The Mac warns you once at 20%, unless it's charging.
- **Ring phone** plays the alarm sound for up to a minute, even on silent. It uses the phone's alarm volume, so keep that turned up. Tap the notification on the phone, or **Stop ringing** on the Mac, to stop it.
- To open a link on the Mac, share it on the phone and choose **Open on Mac**.
- To send a link to the phone, copy it on the Mac and click **Send link**. Tap the notification on the phone to open it.
- Only `http` and `https` links work in either direction.

## Good to know

- Numbers can have 3 to 20 digits and an optional `+` at the start. Spaces and dashes are rejected.
- Type a name or number to search the phone's contacts. Clicking one fills in its number; press Dial to call.
- Contacts are read when the phone connects, and the companion app sends changes by itself. With adb, click the reload button after changing one.
- When the phone rings, a call window appears with Accept and Decline, and the Mac plays Apple's Reflection ringtone.
- The window shows the caller's contact name, or their number if they aren't in contacts. Hidden numbers show as "Unknown caller".
- The X on the call window silences the Mac and hides the window. The phone keeps ringing.
- If a second call comes in while you're on one, the window stays silent. Decline ends only the second call. With adb it offers Ignore instead, because adb can't choose which call to end.
- The call window appears even when a Focus such as Do Not Disturb is on.
- Hang up also declines a call that is ringing.
- During a call, the menu shows a timer, **Speaker** and **Mute**. They change the sound on the phone, and need the companion app.
- Missed calls appear as a notification with the caller's name or number, if the companion app is connected at the time.
- The companion app reports calls right away. With adb, the status is checked about every 1.5 seconds.
- A call you dialed shows "Calling…" until it's picked up. If it never is, Relay shows "Not answered" for 10 seconds.
- If the other person declines, the phone may keep the call open while the network plays a message. Relay shows "Calling…" until the phone ends it, or you can click Hang up.
- New notifications from Instagram, WhatsApp and Google Messages appear on the Mac right away, or within about 5 seconds with adb. Choose apps under **Notifications from…** in the menu.
- Clearing or reading a notification on the phone also removes it from the Mac. Clearing it on the Mac leaves it on the phone.
- Notifications with a login code have a **Copy code** button.
- Silent, ongoing and summary notifications are skipped, and so is anything the phone's Do Not Disturb holds back.
- Notification text, including login codes, stays in the Mac's Notification Center until you clear it on either device.
- Relay doesn't save or log phone numbers, contacts or messages. The phone keeps its own call history as usual.

## Files

- `Relay/ADBClient.swift`: all adb commands, number checks and error messages
- `Relay/ADBNotifications.swift`: reads app notifications from the phone
- `Relay/NotificationMonitor.swift`: finds new notifications and shows them on the Mac
- `Relay/Companion.swift`: pairing and the encrypted link to the companion app
- `Relay/TextMonitor.swift` and `Relay/MessagesView.swift`: the Messages tab
- `TESTING.md`: what still needs testing on a real phone
- `design/logos/`: logo drafts
- `companion/`: the Android companion app
- `Relay/PhoneMonitor.swift`: regular status checks and button actions
- `Relay/MenuView.swift`: the menu
- `Relay/RelayApp.swift`: app startup and menu bar icon
- `Relay/IncomingCallWindow.swift`: the call window and ringtone
- `Relay/OpenAtLoginToggle.swift`: the Open at login switch
