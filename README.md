# Relay

A Mac menu bar app that dials, answers and hangs up calls on a Pixel over Wi-Fi.
It uses a small companion app on the phone, paired with a QR code. A USB cable is needed once to set it up, and Wireless debugging is only for moving call audio to the Mac.
Call audio stays on the phone unless you move it to the Mac, which is experimental.

## What you need

- macOS 14 or later, and Xcode
- For setup only: a USB cable, adb (`brew install --cask android-platform-tools`), and USB debugging turned on, on the phone

## Run it

1. Open `Relay.xcodeproj` in Xcode and press **Cmd+R**.
2. Relay opens a window. Closing it leaves Relay running in the menu bar, so calls still ring on the Mac. **Cmd+Q** does the same, unless you turn off **Keep in the menu bar when I quit** in the settings. To quit completely, click **Quit** in the menu bar menu.

Or build it in Terminal from this folder:

    xcodebuild -project Relay.xcodeproj -scheme Relay -configuration Release -derivedDataPath build build
    open build/Build/Products/Release/Relay.app

To keep it, quit Relay, then drag `Relay.app` from `build/Build/Products/Release` to Applications.

If you build Relay often, `scripts/install-mac.sh` does that, and keeps a backup in `build/backup`. macOS asks for permissions such as the microphone again after each build, unless Relay is always signed with the same certificate. The script uses one called **Relay Local Signing** if your keychain has it. To make one, open Keychain Access, choose **Certificate Assistant > Create a Certificate**, and pick **Code Signing** as the type.
Then turn on **Open at login** in Relay's settings (**Cmd+,**), so it can ring after a restart. **Blurred background** there gives the window a frosted glass look.

## Set up the companion app

Everything goes through the app in the `companion` folder. Build it with JDK 17, connect the phone with a USB cable and install it:

    cd companion
    ./gradlew :app:assembleRelease
    adb install -r app/build/outputs/apk/release/app-release.apk

1. On the phone, open **Relay** and follow the steps. Texts, and links and Ring my phone, can be skipped and turned on later in Relay's settings.
2. On the Mac, click **Pair phone** in Relay. Allow local network access if macOS asks.
3. On the phone, tap **Scan the code** and point it at the code on the Mac.
4. Leave the cable connected until the Mac says **Your phone is ready**. Android has no switch for call control, so Relay turns it on over the cable. It lasts until you uninstall the phone app.
5. Unplug the cable. Leave USB debugging on, so Relay can set itself up again when you plug the phone in.

After that, Relay asks for the cable when it needs it, such as after the phone restarts. Plug the phone in and wait for **Your phone is ready**. There's nothing to click, except **Allow** on the phone the first time. Relay first checks that it's your paired phone. Both have to be on the same Wi-Fi.

To reply, hover over a notification, click **Reply**, type and press **Send**.

- The phone and Mac must be on the same Wi-Fi, unless you set up **Use away from home**. The link is encrypted, and only the paired Mac can use it.
- While an app is also open on the Mac, such as WhatsApp, Relay leaves its notifications to that app. To get both, turn off **Skip apps that are open on this Mac** in the settings.
- You can only reply while the notification is still on the phone, and only if its app offers Reply.
- Relay knows when the phone has handed a reply to the app, not whether it was delivered.
- Each code works once, and only while its window is open. The secret in it never crosses the network.
- The phone shows a silent **Ready for your Mac** notification while it's paired. Without it, Android freezes Relay when it seems idle, and the connection drops. You can hide it in the phone's notification settings for Relay.
- The code scanner is part of Google Play services. Android may take a minute to download it the first time.
- The Mac finds the phone with Bonjour, or at its last address if the network blocks that. Networks that keep devices apart, such as many guest and office ones, won't work. Use the phone's hotspot there.
- If the Mac's firewall is on, allow incoming connections for Relay to pair.
- Plugging in the phone turns on "manage ongoing calls" for the companion app, because Android has no switch for it. To undo it, run `adb shell appops set local.relay.companion MANAGE_ONGOING_CALLS default` or uninstall the app.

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
- Android 15 and later hide codes in notifications from apps like Relay, and Android 17 holds back some specially formatted texts for three hours. While **Show login codes from texts** is on, plugging in the phone also lets Relay read those. Restart the phone once after that. These are undocumented Android settings, so an update may remove them.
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
- **Send photos**, **Send files** and **Copy to Mac** send to the Mac. Photos opens Android's own picker, so Relay only sees what you choose. The picker gives files a number instead of their real name. Choose them with **Send files** to keep it.
- **Ring Mac** plays an alarm on the Mac for up to a minute, at the Mac's own volume, so you won't hear it if the Mac is muted. Stop it on either device. A call or a lost connection also stops it, and it can't start during a call.
- **Recent** lists the last five files and copied texts that arrived, in either direction. It keeps file names and times on the phone, but never what a text said. **Clear** empties it, and so does unpairing.
- **Ring Mac** and the Mac's name and battery need the newest Relay on the Mac too.

## Clipboard and files

These need the companion app too. Nothing is shared until you ask for it, unless you turn on **Copy to phone automatically**.

- **Copy to phone** puts the text or photo you copied on the Mac on the phone's clipboard, ready to paste. A photo is also saved in the phone's Downloads. Copied files only go to Downloads. Passwords marked as private by a password manager are hidden in Android's preview.
- **Copy to phone automatically** sends any text you copy while the phone is connected. It's off until you turn it on. If macOS asks, always allow Relay to paste from other apps. It skips copied files and images, and anything a password manager marks as private. Passwords copied from other places, such as a web page or a note, are sent.
- To copy text to the Mac, select it on the phone and choose **Copy to Mac**, which may be under the three dots. Sharing text and choosing **Send to Mac** does the same.
- To copy text to the Mac from any app, copy it, open Quick Settings and tap **Send to Mac**. Add that button once in the phone app's settings. It only reads the clipboard when you tap it.
- **Send files** saves files in Downloads on the phone. You can also drop them on Relay's window or menu, and add more while some are on their way. Tap the notification to open one.
- To send files or photos to the Mac, use the phone app, or share them on the phone and choose **Send to Mac**. They're saved in Downloads, and clicking the notification shows them in Finder.
- The first time, macOS asks whether Relay may use your Downloads folder.
- Files never replace one with the same name. If the connection drops, the unfinished file is deleted and has to be sent again.
- Folders have to be zipped first.

## The phone's files on the Mac

**Files** in Relay's window shows what's on the phone, with shortcuts for the camera, screenshots and downloads. Double-click a file to open it, or click the arrow to save it. Both put a copy in Downloads. Press space to only look at it, and the arrow keys to go to the next one.

- It's off until you turn on **Phone files** under **Settings > Permissions** in the phone app. Android calls this **All files access**. Relay only reads with it, and never changes or deletes anything.
- It needs the same Wi-Fi. Hidden files and other apps' private folders aren't shown.
- Only pictures, videos, music, PDFs and plain text open by themselves. Other files are shown in Finder, because they could run something.

## New screenshots and photos

Take a screenshot on the phone and it appears in the corner of the Mac's screen for a moment. Drag it into an app, copy it, or save it in Downloads. Otherwise it goes away by itself, and the Mac's copy is deleted.

- It needs **Phone files** turned on in the phone app, and the same Wi-Fi.
- Photos from the camera are off at first. Turn them on in Relay's settings on the Mac.

## Copy on the phone, paste on the Mac

Turn on **Copy from phone automatically** under **Clipboard** in Relay's settings on the Mac. It's off at first.

- Android only lets adb's own account notice copies, so Relay starts a small helper on the phone, like the one for call sound. After each phone restart, Relay asks you to plug in the phone once. Wireless debugging works too.
- What the phone marks as sensitive, such as passwords from a password manager, is never sent. Apps have to mark it, so one that doesn't will have its text copied too.
- The helper only watches while the Mac is connected.

## Do Not Disturb

**Do Not Disturb** in the menu and on **Home** silences the phone. Allow it once in the phone app, under **Settings > Permissions**. Alarms and the people you allow still come through. While it's on, Relay also doesn't show the notifications it holds back. If a schedule on the phone turned it on, it has to be turned off there.

## Use the phone as a touchpad and keyboard

Turn on **Use phone as touchpad** in Relay's settings on the Mac, and allow Relay under **Accessibility** when macOS asks. Then open **Mac controls > Touchpad** on the phone. It needs the same Wi-Fi.

- It's off at first. While it's on, anyone using your unlocked phone can control the Mac. It doesn't work while the Mac is locked.
- What you type goes straight to the Mac and isn't saved.

## Recent calls and the phone's music

- **Calls > Recent** shows the phone's latest 100 calls. Click one to fill in its number. Turn on **Recent calls** under **Settings > Permissions** in the phone app first. The Mac keeps the list in memory only.
- When something plays on the phone, the Mac shows it in the menu and on **Home**, with pause and skip.

## Control the Mac from the phone

**Mac controls** in the phone app plays, pauses and skips what's playing on the Mac, changes its volume, and locks it. This also works away from home.

- It controls whatever the media keys would, such as Spotify, Music or a video in a browser.
- The Mac only looks up what's playing while the phone shows the controls.
- Playing, the title and locking use parts of macOS that Apple hasn't documented, so an update may break them.

## Talk on the Mac (experimental)

Turn on **Talk on this Mac** in the settings, under the dialer, or in the call window while it rings, to use the Mac's microphone and speakers. The call moves as soon as it's picked up, because Android doesn't hand over the sound before that. It applies to every call you dial or accept on the Mac until you turn it off, but not to calls you answer on the phone.

While a call you dialed on the Mac goes out, the Mac plays a ringing tone. It's Relay's own, so a busy line or a recorded message is only heard on the phone.

When a call you dialed or talked on here is over, a notification says **Call ended**, or **Call not answered** if nobody picked up. It can't tell whether they declined, were busy or didn't answer.

During a call, **Move call to this Mac** and **Move back to phone** switch between them.

- Android only allows this through adb. After each phone restart, Relay asks you to plug in the phone once. Or turn on Wireless debugging instead. For Wireless debugging, this Mac must have been paired with it once: turn it on, tap **Pair device with pairing code**, and run `adb pair IP:PORT`.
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

## The website

It's in `website/`, made with React, Tailwind and Vite. Run `npm install`, then `npm run dev` to work on it, or `npm run build` to make `website/dist`, which any web host can serve. The download links go in `website/src/downloads.ts`.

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
- `Relay/CableSetup.swift`: does what needs a cable when the phone is plugged in, and asks for it
- `Relay/PhoneSetup.swift`: the steps that need adb
- `Relay/MacSound.swift`: call audio on the Mac
- `Relay/MacControls.swift`: what plays on this Mac, its volume, and locking it
- `Relay/PhoneFiles.swift` and `Relay/FilesPage.swift`: the phone's files
- `Relay/NewPictures.swift`: new screenshots and photos in the corner of the screen
- `Relay/PastCalls.swift`: recent calls
- `Relay/Touchpad.swift`: the pointer and keyboard, from the phone
- `Relay/PhoneCopies.swift`: text copied on the phone
- `Relay/PhoneMusic.swift`: what plays on the phone
- `Relay/MacRinger.swift`: rings this Mac when the phone asks
- `Relay/PlayingWatch.swift` and `companion/.../MacCard.kt`: what this Mac plays, in the phone's notifications
- `Relay/Ringback.swift`: the tone while a call goes out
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
- `Relay/Copied.swift`: what's on the Mac's clipboard: text, a photo or files
- `Relay/Sending.swift`: sending files, the clipboard and links
- `Relay/RelayApp.swift`: app startup and menu bar icon
- `Relay/CallWindow.swift`: the call window and ringtone
- `Relay/OpenAtLoginToggle.swift`: the Open at login switch
