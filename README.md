# Relay

A Mac menu bar app that dials, answers and hangs up calls on a Pixel over Wi-Fi.
It uses a small companion app on the phone, paired with a QR code. A USB cable is needed once to set it up, and Wireless debugging is never needed.
Call audio stays on the phone.

## What you need

- macOS 14 or later, and Xcode
- For setup only: a USB cable, adb (`brew install --cask android-platform-tools`), and USB debugging turned on, on the phone

## Run it

1. Open `Relay.xcodeproj` in Xcode and press **Cmd+R**.
2. Click the phone icon in the menu bar. Relay has no Dock icon or main window.

Or build it in Terminal from this folder:

    xcodebuild -project Relay.xcodeproj -scheme Relay -configuration Release -derivedDataPath build build
    open build/Build/Products/Release/Relay.app

To keep it, quit Relay, then drag `Relay.app` from `build/Build/Products/Release` to Applications.
Then turn on **Open at login** in Relay's menu, so it can ring after a restart.

## Set up the companion app

Everything goes through the app in the `companion` folder. Build it with JDK 17, connect the phone with a USB cable and install it:

    cd companion
    ./gradlew :app:assembleRelease
    adb install -r app/build/outputs/apk/release/app-release.apk

1. On the phone, open **Relay**, tap buttons 1 to 5: notification access, running in background, calls and contacts, texts, and links and Ring my phone.
2. On the Mac, click **Pair phone** in Relay's menu. Allow local network access if macOS asks.
3. On the phone, tap **Scan the code on your Mac** and point it at the code. **Phone app** then says **Ready**.
4. If the Mac shows **Allow calls**, click it while the cable is still connected. Android has no switch for call control, so this needs a cable once. It lasts until you uninstall the phone app.
5. Unplug the cable. You can also turn off USB debugging until you next update the phone app.

To reply, hover over a notification, click **Reply**, type and press **Send**.

- The phone and Mac must be on the same Wi-Fi. The link is encrypted, and only the paired Mac can use it.
- You can only reply while the notification is still on the phone, and only if its app offers Reply.
- Relay knows when the phone has handed a reply to the app, not whether it was delivered.
- Each code works once, and only while its window is open. The secret in it never crosses the network.
- The code scanner is part of Google Play services. Android may take a minute to download it the first time.
- The Mac finds the phone with Bonjour, or at its last address if the network blocks that. Networks that keep devices apart, such as many guest and office ones, won't work. Use the phone's hotspot there.
- If the Mac's firewall is on, allow incoming connections for Relay to pair.
- **Allow calls** turns on "manage ongoing calls" for the companion app, because Android has no switch for it. To undo it, run `adb shell appops set local.relay.companion MANAGE_ONGOING_CALLS default` or uninstall the app.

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

## Clipboard and files

These need the companion app too. Nothing is shared until you ask for it, unless you turn on **Copy to phone automatically**.

- **Copy to phone** puts the text you copied on the Mac on the phone's clipboard. Passwords marked as private by a password manager are hidden in Android's preview.
- **Copy to phone automatically** sends any text you copy while the phone is connected. It's off until you turn it on. If macOS asks, always allow Relay to paste from other apps. It skips copied files and images, and anything a password manager marks as private. Passwords copied from other places, such as a web page or a note, are sent.
- To copy text to the Mac, select it on the phone and choose **Copy to Mac**, which may be under the three dots. Sharing text and choosing **Send to Mac** does the same.
- **Send file…** saves files in Downloads on the phone. Tap the notification to open one.
- To send files or photos to the Mac, share them on the phone and choose **Send to Mac**. They're saved in Downloads, and clicking the notification shows them in Finder.
- The first time, macOS asks whether Relay may use your Downloads folder.
- Files never replace one with the same name. If the connection drops, the unfinished file is deleted and has to be sent again.
- Folders have to be zipped first.

## Good to know

- Numbers can have 3 to 20 digits and an optional `+` at the start. Spaces and dashes are rejected.
- Type a name or number to search the phone's contacts. Clicking one fills in its number; press Dial to call.
- Contacts are read when the phone connects, and the companion app sends changes by itself.
- When the phone rings, a call window appears with Accept and Decline, and the Mac plays Apple's Reflection ringtone.
- The window shows the caller's contact name, or their number if they aren't in contacts. Hidden numbers show as "Unknown caller".
- The X on the call window silences the Mac and hides the window. The phone keeps ringing.
- If a second call comes in while you're on one, the window stays silent. Decline ends only the second call.
- The call window appears even when a Focus such as Do Not Disturb is on.
- Hang up also declines a call that is ringing.
- The call window stays open during calls you accept or dial on the Mac, with a timer, **Mute**, **Speaker**, **Keypad** and **Hold**. If headphones or a car are connected, **Speaker** becomes **Sound**, so you can choose where the phone plays the call. These need the companion app.
- With a second call on hold, click **Swap** to switch between them.
- Closing the window doesn't end the call. Click **Show** in the menu to bring it back, or to open it for a call you started on the phone.
- Missed calls appear as a notification with the caller's name or number, if the companion app is connected at the time.
- The companion app reports calls right away.
- A call you dialed shows "Calling…" until it's picked up. If it never is, Relay shows "Not answered" for 10 seconds.
- If the other person declines, the phone may keep the call open while the network plays a message. Relay shows "Calling…" until the phone ends it, or you can click Hang up.
- New notifications from Instagram, WhatsApp and Google Messages appear on the Mac right away. Choose apps under **Notifications from…** in the menu.
- Clearing or reading a notification on the phone also removes it from the Mac. Clearing it on the Mac leaves it on the phone.
- Notifications with a login code have a **Copy code** button.
- Silent, ongoing and summary notifications are skipped, and so is anything the phone's Do Not Disturb holds back.
- Notification text, including login codes, stays in the Mac's Notification Center until you clear it on either device.
- Relay doesn't save or log phone numbers, contacts or messages. The phone keeps its own call history as usual.

## Files

- `Relay/Phone.swift`: call states, number checks and error messages
- `Relay/USBSetup.swift`: the one step that needs a cable
- `Relay/PhoneNotification.swift`: a notification from the phone
- `Relay/NotificationMonitor.swift`: finds new notifications and shows them on the Mac
- `Relay/QRPairing.swift`: the pairing code and its window
- `Relay/Companion.swift`: the encrypted link to the companion app
- `Relay/ClipboardSync.swift`: copies to the phone automatically
- `Relay/FileTransfer.swift`: saves files from the phone
- `Relay/TextMonitor.swift` and `Relay/MessagesView.swift`: the Messages tab
- `TESTING.md`: what still needs testing on a real phone
- `design/logos/`: logo drafts
- `companion/`: the Android companion app
- `Relay/PhoneMonitor.swift`: the phone's calls and the button actions
- `Relay/MenuView.swift`: the menu
- `Relay/RelayApp.swift`: app startup and menu bar icon
- `Relay/CallWindow.swift`: the call window and ringtone
- `Relay/OpenAtLoginToggle.swift`: the Open at login switch
