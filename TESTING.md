# To test on the real phone

Everything here passes with a simulated phone but hasn't been tried for real. Tick items off as they pass.

## Set up first
- [x] Phone: open Relay and turn on buttons 1 to 4
- [x] Mac: quit Relay and open the newest build
- [x] Mac: click **Pair phone**, scan the code with the phone, and wait for **Ready**

## Pairing with a code
- [ ] Phone: tap **Unpair this Mac**. Mac: click **Pair again**, then scan the code with the phone. The Mac says **Ready** within a few seconds
- [ ] Calls still work after pairing this way, without **Allow calls** showing
- [ ] Scan some other QR code: the phone says it isn't a Relay code
- [ ] Close the window on the Mac, then scan a photo of the code: it doesn't pair

## Can be tested alone
- [ ] Instagram: a new message shows on the Mac with the real Instagram icon
- [x] Instagram: Reply from the notification, and it arrives in the right chat
- [ ] Instagram: your own reply doesn't come back as a new notification
- [ ] Instagram: clear the notification on the phone, then reply on the Mac. It says why it wasn't sent
- [ ] Messages tab: recent texts show with the right names and times, including RCS chats
- [ ] Messages tab: **Copy code** copies the right login code
- [ ] A notification cleared on the phone also disappears from the Mac
- [ ] A login code notification has **Copy code**, and it copies the right code
- [ ] With WhatsApp open on the Mac, a message shows only WhatsApp's own notification. Quit WhatsApp: the next one comes from Relay
- [ ] With the Messages page closed, a login code text shows **Login code** on the Mac. Clicking it copies the code
- [ ] WhatsApp, Instagram and Gmail: the notification on the Mac shows the sender's picture, also on the Notifications page
- [ ] Turn Do Not Disturb on and off on the phone: notifications already shown don't alert again
- [ ] Clear the phone's last notification: it also goes from the Mac
- [ ] The code also shows in the menu and on Home, and is gone after 10 minutes
- [ ] Settings: **Allow hidden codes** with the cable connected, then restart the phone. Codes in notifications now show in full
- [ ] Calls page: enter a number with the keypad, delete with a long press, and call it
- [ ] Phone: in Relay's settings, turn on **Links and Ring my phone**
- [ ] The battery level matches the phone, and shows a bolt while charging
- [ ] **Ring phone** works, then again with the phone on silent, on Do Not Disturb, and locked
- [ ] Ringing stops from the phone's notification, and from **Stop ringing** on the Mac
- [ ] Phone browser: Share > **Open on Mac** opens the page on the Mac
- [ ] Copy a link on the Mac, click **Send link**, and tap the notification on the phone
- [ ] **Copy to phone**: copy text on the Mac, click it, and paste on the phone. Try it with the phone locked too
- [ ] Turn on **Copy to phone automatically**, copy text on the Mac, and paste it on the phone within a second or two
- [ ] With it on, copy a password from your password manager: it doesn't reach the phone
- [ ] Select text on the phone, choose **Copy to Mac**, and paste on the Mac
- [ ] **Send files**: a photo and a PDF arrive in the phone's Downloads, and tapping the notification opens them
- [ ] Phone: share one photo, then several, with **Send to Mac**. They open on the Mac, and the notification shows them in Finder
- [ ] Send a large video each way. Relay stays connected, and Ring phone still works meanwhile
- [ ] Turn off Wi-Fi during a file: both sides say it wasn't sent, and no partial file is left
- [ ] Phone app: the Mac's name and battery are right, and change when you plug the Mac in
- [ ] Drop files on the window and on the menu. Add one while sending, cancel one, and use **Try again** after turning Wi-Fi off and on
- [ ] Phone app: send two photos and a video with **Send photos**, a PDF with **Send files**, and copied text with **Copy to Mac**
- [ ] **Files** on the Mac: turn on **Phone files** on the phone, browse, open a photo, press space and the arrow keys, save a video and cancel one. Turn it off again: the Mac says how to turn it on
- [ ] **Mac controls** on the phone: play, pause, skip, volume, mute and **Lock Mac**, at home and away
- [ ] Take a screenshot on the phone: it appears on the Mac. Drag it into an app, copy one, save one, and leave one alone
- [ ] **Calls > Recent**: turn on the permission, then miss a call and see it appear
- [ ] Play music on the phone: pause and skip from the menu and from **Home**
- [ ] **Copy from phone automatically**: copy text on the phone and paste on the Mac, both ways, with a password from a password manager, and after a phone restart. Android shouldn't show a message about it
- [ ] **Do Not Disturb**: on and off from the Mac and the phone, with a schedule on, and **Ring phone** while it's on
- [ ] **Touchpad**: turn it on, allow Accessibility, then move, click, double-click, right-click, scroll, drag and type on the Mac from the phone. Leave mid-drag: the Mac lets go. Lock the Mac: nothing happens
- [ ] Share photos from Google Photos to **Send to Mac**: the sheet shows progress, and closing it doesn't stop them
- [ ] Quick Settings: add **Send to Mac** in the phone app's settings, copy text in another app and tap it. Also try it locked
- [ ] Phone app: **Recent** lists them, and things sent from the Mac. **Clear** empties it
- [ ] Phone app: **Ring Mac** is loud enough. Stop it on the Mac, then again on the phone, then let it run for a minute
- [ ] Phone app: the dot moves while connected, and stays still with **Remove animations** on in the phone's accessibility settings
- [ ] Phone app: go through Home with TalkBack
- [ ] Relay works with the Mac on the phone's hotspot
- [ ] Turn the phone's Wi-Fi off and on. Relay reconnects by itself
- [ ] Restart the phone and unlock it. Relay reconnects by itself
- [ ] Put the Mac to sleep and wake it. Relay reconnects by itself
- [ ] Leave the phone locked for an hour, then check that a notification still arrives quickly
- [ ] Open Relay while another copy is running: the older one closes
- [ ] Cmd+Q, and Quit in the Dock: the window and Dock icon go, and the menu bar icon stays. **Open Relay** brings both back
- [ ] **Quit** in the menu bar menu, and logging out, really quit it
- [ ] Move Relay to Applications, turn on **Open at login**, then restart the Mac

## Needs another person

- [ ] While the Mac rings from **Ring Mac**, an incoming call replaces the alarm with the ringtone
- [ ] WhatsApp: reply from a notification, and it arrives in the right chat
- [ ] Google Messages: reply from a notification
- [ ] Text someone from the Messages tab. It arrives once, and the chat updates
- [ ] Text someone using **Text** next to **Call**
- [ ] Incoming call: the Mac rings right away with the right name
- [x] Accept, then Hang up
- [ ] Decline
- [ ] On a call: the timer matches the phone
- [ ] On a call: **Speaker** switches the phone to speaker, and back
- [ ] On a call: **Mute** stops the other person hearing you, and back
- [ ] The call window stays open after **Accept**, and opens when you dial from the Mac
- [ ] **Hold**, then **Resume**: the other person hears it, and the window says On hold
- [ ] **Keypad**: call a number with a menu, such as your bank, and press a few keys quickly
- [ ] With Bluetooth headphones connected, **Sound** lists them and switches the call
- [ ] Hide the call window: the call continues, and **Show** brings it back
- [ ] Speaker with Bluetooth headphones connected: turning it off goes back to the headphones
- [ ] Let a call ring out: **Missed call** appears with the right name. Declining doesn't show it
- [ ] Repeat Accept and Decline with the phone locked
- [ ] The caller gives up: the window closes and the ringtone stops
- [ ] Dial: shows Calling…, then On a call, then Hang up
- [ ] Dial and let it ring out: shows Not answered

## Needs two other people
- [ ] Second call while on a call: the Mac stays silent, and Decline ends only the second call
- [ ] Second call: Accept puts the first one on hold, and **Swap** switches between them

## Talk on the Mac
- [ ] Install a new build with `scripts/install-mac.sh`: macOS doesn't ask for the microphone again
- [ ] Turn on **Talk on this Mac**, then dial: the call moves when it's picked up. The same for a call you accept on the Mac, but not one you answer on the phone
- [ ] **Move call to this Mac**: you hear them on the Mac, and they hear you
- [ ] They don't hear an echo of themselves, and the delay is bearable
- [ ] The phone's own microphone doesn't also pick you up
- [ ] **Mute**, **Move back to phone** and **Hang up** work, and the Mac's microphone light goes off
- [ ] Connect headphones to the Mac during the call
- [ ] Restart the phone: Relay asks for a cable or Wireless debugging, then works again
- [ ] After moving a call once, turn off Wireless debugging. Does it still work on the next call?

## Reconnecting
- [ ] Turn the phone's Wi-Fi off for a minute, then on. Relay is connected again within about 10 seconds
- [ ] Restart the router, or move both to another Wi-Fi. Relay connects by itself
- [ ] Close the Mac's lid for a few minutes, then open it. Relay connects within a few seconds

## Away from home
- [ ] Turn on **Use away from home** at home, then turn off the phone's Wi-Fi: within two minutes Relay says **Connected, away**
- [ ] Notifications, a reply, a login code, a text, the clipboard and Ring phone work. Files and call sound say they need the same Wi-Fi
- [ ] Turn the Wi-Fi back on: Relay says **Connected** again
- [ ] Lose the signal for a few minutes: it comes back by itself
- [ ] Battery Saver disconnects it, and turning that off brings it back
- [ ] With the screen off for an hour, a notification still arrives. Note how late
- [ ] Battery use over a full day away, compared with a day with it off

## Without debugging
- [ ] Turn off Wireless debugging and USB debugging, then restart the phone. Calls, texts and notifications still work
