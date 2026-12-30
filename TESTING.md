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
- [ ] A new login code shows in full in the Mac notification, not hidden by Android
- [ ] Phone: tap button 5, **Allow links and Ring my phone**
- [ ] The battery level matches the phone, and shows a bolt while charging
- [ ] **Ring phone** works, then again with the phone on silent, on Do Not Disturb, and locked
- [ ] Ringing stops from the phone's notification, and from **Stop ringing** on the Mac
- [ ] Phone browser: Share > **Open on Mac** opens the page on the Mac
- [ ] Copy a link on the Mac, click **Send link**, and tap the notification on the phone
- [ ] **Copy to phone**: copy text on the Mac, click it, and paste on the phone. Try it with the phone locked too
- [ ] Turn on **Copy to phone automatically**, copy text on the Mac, and paste it on the phone within a second or two
- [ ] With it on, copy a password from your password manager: it doesn't reach the phone
- [ ] Select text on the phone, choose **Copy to Mac**, and paste on the Mac
- [ ] **Send file…**: a photo and a PDF arrive in the phone's Downloads, and tapping the notification opens them
- [ ] Phone: share one photo, then several, with **Send to Mac**. They open on the Mac, and the notification shows them in Finder
- [ ] Send a large video each way. Relay stays connected, and Ring phone still works meanwhile
- [ ] Turn off Wi-Fi during a file: both sides say it wasn't sent, and no partial file is left
- [ ] Relay works with the Mac on the phone's hotspot
- [ ] Turn the phone's Wi-Fi off and on. Relay reconnects by itself
- [ ] Restart the phone and unlock it. Relay reconnects by itself
- [ ] Put the Mac to sleep and wake it. Relay reconnects by itself
- [ ] Leave the phone locked for an hour, then check that a notification still arrives quickly
- [ ] Open Relay while another copy is running: the older one closes
- [ ] Move Relay to Applications, turn on **Open at login**, then restart the Mac

## Needs another person
- [ ] WhatsApp: reply from a notification, and it arrives in the right chat
- [ ] Google Messages: reply from a notification
- [ ] Text someone from the Messages tab. It arrives once, and the chat updates
- [ ] Text someone using **Text** next to **Dial**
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
- [ ] Hide the call window: the call continues, and **Show** in the menu brings it back
- [ ] Speaker with Bluetooth headphones connected: turning it off goes back to the headphones
- [ ] Let a call ring out: **Missed call** appears with the right name. Declining doesn't show it
- [ ] Repeat Accept and Decline with the phone locked
- [ ] The caller gives up: the window closes and the ringtone stops
- [ ] Dial: shows Calling…, then On a call, then Hang up
- [ ] Dial and let it ring out: shows Not answered

## Needs two other people
- [ ] Second call while on a call: the Mac stays silent, and Decline ends only the second call
- [ ] Second call: Accept puts the first one on hold, and **Swap** switches between them

## Without debugging
- [ ] Turn off Wireless debugging and USB debugging, then restart the phone. Calls, texts and notifications still work
