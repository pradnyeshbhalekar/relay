# Relay

A Mac menu bar app that dials, answers and hangs up calls on a Pixel over Wi-Fi.
It uses a small companion app on the phone, paired with a QR code. A USB cable is needed once to set it up, and Wireless debugging is only for moving call audio to the Mac.
Call audio stays on the phone unless you move it to the Mac, which is experimental.

## What you need

- macOS 14 or later, and Xcode
- For setup only: a USB cable, adb (`brew install --cask android-platform-tools`), and USB debugging turned on, on the phone

## Run it

1. Open `Relay.xcodeproj` in Xcode and press **Cmd+R**.
2. Relay opens a window. Closing it leaves Relay running in the menu bar, so calls still ring on the Mac. Quit it from the menu, or with **Cmd+Q**.

Or build it in Terminal from this folder:

    xcodebuild -project Relay.xcodeproj -scheme Relay -configuration Release -derivedDataPath build build
    open build/Build/Products/Release/Relay.app

To keep it, quit Relay, then drag `Relay.app` from `build/Build/Products/Release` to Applications.
Then turn on **Open at login** in Relay's settings (**Cmd+,**), so it can ring after a restart.

## Set up the companion app

Everything goes through the app in the `companion` folder. Build it with JDK 17, connect the phone with a USB cable and install it:

    cd companion
    ./gradlew :app:assembleRelease
    adb install -r app/build/outputs/apk/release/app-release.apk

1. On the phone, open **Relay** and follow the steps. Texts, and links and Ring my phone, can be skipped and turned on later in Relay's settings.
2. On the Mac, click **Pair phone** in Relay. Allow local network access if macOS asks.
3. On the phone, tap **Scan the code** and point it at the code on the Mac.
4. If the Mac shows **Allow calls**, click it while the cable is still connected. Android has no switch for call control, so this needs a cable once. It lasts until you uninstall the phone app.
5. Unplug the cable. You can also turn off USB debugging until you next update the phone app.

To reply, hover over a notification, click **Reply**, type and press **Send**.

- The phone and Mac must be on the same Wi-Fi, unless you set up **Use away from home**. The link is encrypted, and only the paired Mac can use it.
- You can only reply while the notification is still on the phone, and only if its app offers Reply.
- Relay knows when the phone has handed a reply to the app, not whether it was delivered.
- Each code works once, and only while its window is open. The secret in it never crosses the network.
- The phone shows a silent **Ready for your Mac** notification while it's paired. Without it, Android freezes Relay when it seems idle, and the connection drops. You can hide it in the phone's notification settings for Relay.
- The code scanner is part of Google Play services. Android may take a minute to download it the first time.
- The Mac finds the phone with Bonjour, or at its last address if the network blocks that. Networks that keep devices apart, such as many guest and office ones, won't work. Use the phone's hotspot there.
- If the Mac's firewall is on, allow incoming connections for Relay to pair.
- **Allow calls** turns on "manage ongoing calls" for the companion app, because Android has no switch for it. To undo it, run `adb shell appops set local.relay.companion MANAGE_ONGOING_CALLS default` or uninstall the app.

## Texts

- The **Messages** page shows your latest 50 texts by conversation, including RCS chats. It needs the companion app.
- Click **Text** next to **Call** to text a number or contact.
- Texts you send always go as SMS from the phone's number, even in RCS chats, and your carrier may charge for them.
- Relay says a text was sent once the mobile network accepts it, not when it's delivered.
- Reading a text on the Mac doesn't mark it as read on the phone. Group chats can only be read.
- **Copy code** appears under texts with a login code.

## Login codes

- When a text with a login code arrives, the Mac shows the code in a notification. Click it to copy. The code also stays in the menu and on **Home** for 10 minutes.
- For this, the phone sends its latest 50 texts to the Mac whenever they change, not only while **Messages** is open. To stop that, turn off **Show login codes from texts** in Relay's settings.
- Android 15 and later hide codes in notifications from apps like Relay, and Android 17 holds back some specially formatted texts for three hours. To see codes in notifications anyway, connect a USB cable, click **Allow hidden codes** in Relay's settings, then restart the phone. These are undocumented Android settings, so an update may remove them.
- That lets Relay on the phone read every notification Android marks as sensitive, and texts with codes right away. It still only sends notifications from the apps you chose. To undo it, run `adb shell appops set local.relay.companion RECEIVE_SENSITIVE_NOTIFICATIONS default`, and the same with `READ_OTP_SMS`.

## Battery, Ring phone and links

These need the companion app.

- The menu shows the phone's battery. The Mac warns you once at 20%, unless it's charging.
- **Ring phone** plays the alarm sound for up to a minute, even on silent. It uses the phone's alarm volume, so keep that turned up. Tap the notification on the phone, or **Stop ringing** on the Mac, to stop it.
- To open a link on the Mac, share it on the phone and choose **Open on Mac**.
- To send a link to the phone, copy it on the Mac and click **Send link**. Tap the notification on the phone to open it.
- Only `http` and `https` links work in either direction.

## The phone app

- **Home** shows whether the Mac is connected, with its name and battery.
- **Photos**, **Files** and **Clipboard** send to the Mac. Photos opens Android's own picker, so Relay only sees what you choose. The picker gives files a number instead of their real name. Choose them with **Files** to keep it.
- **Ring Mac** plays an alarm on the Mac for up to a minute, at the Mac's own volume, so you won't hear it if the Mac is muted. Stop it on either device. A call or a lost connection also stops it, and it can't start during a call.
- **Recent** lists the last five files and copied texts that arrived, in either direction. It keeps file names and times on the phone, but never what a text said. **Clear** empties it, and so does unpairing.
- **Ring Mac** and the Mac's name and battery need the newest Relay on the Mac too.

## Clipboard and files

These need the companion app too. Nothing is shared until you ask for it, unless you turn on **Copy to phone automatically**.

- **Copy to phone** puts the text you copied on the Mac on the phone's clipboard. Passwords marked as private by a password manager are hidden in Android's preview.
- **Copy to phone automatically** sends any text you copy while the phone is connected. It's off until you turn it on. If macOS asks, always allow Relay to paste from other apps. It skips copied files and images, and anything a password manager marks as private. Passwords copied from other places, such as a web page or a note, are sent.
- To copy text to the Mac, select it on the phone and choose **Copy to Mac**, which may be under the three dots. Sharing text and choosing **Send to Mac** does the same.
- **Send file…** saves files in Downloads on the phone. Tap the notification to open one.
- To send files or photos to the Mac, use the phone app, or share them on the phone and choose **Send to Mac**. They're saved in Downloads, and clicking the notification shows them in Finder.
- The first time, macOS asks whether Relay may use your Downloads folder.
- Files never replace one with the same name. If the connection drops, the unfinished file is deleted and has to be sent again.
- Folders have to be zipped first.

## Talk on the Mac (experimental)

During a call, click **Move call to this Mac** in the call window to use the Mac's microphone and speakers. Click **Move back to phone** to return.

- Android only allows this through adb. After each phone restart, connect a USB cable or turn on Wireless debugging the first time you use it. Relay does the rest. For Wireless debugging, this Mac must have been paired with it once: turn it on, tap **Pair device with pairing code**, and run `adb pair IP:PORT`.
- It depends on the phone. It was made for a Pixel 10a with Android 17, and may stop working after an Android update.
- Relay starts a small helper on the phone under adb's account. It only listens inside the phone, and only to Relay. It runs until the phone restarts. To stop it sooner, run `adb shell 'kill $(pidof relay-audio)'`.
- The sound goes over the same encrypted link as everything else, and isn't recorded or saved.
- The microphone is only used while a call is on the Mac.

## Use away from home

Relay can reach the phone over the internet when it isn't on the same network. Nothing else has to be installed.

1. While the phone is connected at home, turn on **Use away from home** in Relay's settings.
2. When the phone leaves, Relay says **Connected, away** after about a minute or two, and goes back to the home network by itself.

- Works for notifications and replies, login codes, texts, calls, the clipboard and Ring phone. Files and call sound need the same Wi-Fi.
- Both connect to a small server (`server/`) that joins them. What passes through is the same encrypted connection as at home, so the server can't read it. It stores nothing, but it does see internet addresses, times and sizes.
- To save battery, the phone only stays connected while the Mac isn't on its network. It pauses in Battery Saver, and below 20% unless it's charging.
- The server runs on Cloudflare's free plan, which has a daily limit. When it's used up, this stops until the next day. The home network isn't affected.

To run your own: in `server`, run `npm install`, `npx wrangler login` and `npm run deploy`. Then run `defaults write local.relay.Relay onlineServer wss://YOUR-ADDRESS/v1/link` and reopen Relay. `npm run dev` with `npm test` tries it on this Mac.

## Good to know

- Numbers can have 3 to 20 digits and an optional `+` at the start. Spaces and dashes are rejected.
- Type a name or number to search the phone's contacts. Clicking one fills in its number; press **Call**. You can also use the keypad.
- Contacts are read when the phone connects, and the companion app sends changes by itself.
- When the phone rings, a call window appears with Accept and Decline, and the Mac plays Apple's Reflection ringtone.
- The window shows the caller's contact name, or their number if they aren't in contacts. Hidden numbers show as "Unknown caller".
- The X on the call window silences the Mac and hides the window. The phone keeps ringing.
- If a second call comes in while you're on one, the window stays silent. Decline ends only the second call.
- The call window appears even when a Focus such as Do Not Disturb is on.
- Hang up also declines a call that is ringing.
- The call window stays open during calls you accept or dial on the Mac, with a timer, **Mute**, **Speaker**, **Keypad** and **Hold**. If headphones or a car are connected, **Speaker** becomes **Sound**, so you can choose where the phone plays the call. These need the companion app.
- With a second call on hold, click **Swap** to switch between them.
- Closing the window doesn't end the call. Click **Show** in the window or the menu to bring it back, or to open it for a call you started on the phone.
- Missed calls appear as a notification with the caller's name or number, if the companion app is connected at the time.
- The companion app reports calls right away.
- A call you dialed shows "Calling…" until it's picked up. If it never is, Relay shows "Not answered" for 10 seconds.
- If the other person declines, the phone may keep the call open while the network plays a message. Relay shows "Calling…" until the phone ends it, or you can click Hang up.
- New notifications from Instagram, WhatsApp and Google Messages appear on the Mac right away. Choose apps under **Show notifications from** in Relay's settings.
- Clearing or reading a notification on the phone also removes it from the Mac. Clearing it on the Mac leaves it on the phone.
- Chat notifications show the sender's picture if the app includes one, and otherwise the app's icon. Pictures are only kept in memory, apart from the copy macOS keeps with each notification.
- Notifications with a login code have a **Copy code** button.
- Silent, ongoing and summary notifications are skipped, and so is anything the phone's Do Not Disturb holds back.
- Notification text, including login codes, stays in the Mac's Notification Center until you clear it on either device.
- Relay doesn't save or log phone numbers, contacts or messages. The phone keeps its own call history as usual.

## Files

- `Relay/Phone.swift`: call states, number checks and error messages
- `Relay/PhoneSetup.swift`: the steps that need adb
- `Relay/MacSound.swift`: call audio on the Mac
- `Relay/MacRinger.swift`: rings this Mac when the phone asks
- `Relay/MacDetails.swift`: the Mac's name and battery, for the phone
- `Relay/PhoneNotification.swift`: a notification from the phone
- `Relay/NotificationMonitor.swift`: finds new notifications and shows them on the Mac
- `companion/.../Pictures.kt`: finds the sender's picture in a notification
- `Relay/LoginCodes.swift`: finds login codes in new texts and notifications
- `Relay/QRPairing.swift`: the pairing code and its window
- `Relay/Companion.swift`: the encrypted link to the companion app
- `Relay/ClipboardSync.swift`: copies to the phone automatically
- `Relay/FileTransfer.swift`: saves files from the phone
- `Relay/TextMonitor.swift` and `Relay/MessagesView.swift`: the Messages page
- `TESTING.md`: what still needs testing on a real phone
- `design/logos/`: logo drafts
- `companion/`: the Android companion app
- `Relay/PhoneMonitor.swift`: the phone's calls and the button actions
- `Relay/MainWindow.swift` and the `…Page.swift` files: Relay's window
- `Relay/PhonePicture.swift`: the phone on the Home page
- `Relay/MenuView.swift`: the menu bar menu
- `Relay/PhoneControls.swift` and `Relay/Style.swift`: parts used in both
- `Relay/Replies.swift`: replies typed in the window
- `Relay/Sending.swift`: sending files, the clipboard and links
- `Relay/RelayApp.swift`: app startup and menu bar icon
- `Relay/CallWindow.swift`: the call window and ringtone
- `Relay/OpenAtLoginToggle.swift`: the Open at login switch
