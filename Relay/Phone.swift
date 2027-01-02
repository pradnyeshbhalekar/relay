import Foundation

// What the Mac knows about the phone. None of this is UI code.

enum CallState: Equatable, Sendable {
    /// `calling` is an outgoing call that hasn't been picked up yet.
    case idle, ringing, calling, onCall, unknown
}

struct PhoneStatus: Equatable, Sendable {
    let callState: CallState
    /// Nil if the caller hides their number.
    let incomingNumber: String?
    /// True when a second call rings while another is active or on hold.
    let isSecondCall: Bool
}

struct Contact: Identifiable, Hashable, Sendable {
    let name: String
    let number: String
    let isFavorite: Bool
    var id: String { name + "\n" + number }
}

/// The phone app reports its errors by these names too.
enum RelayError: String, Error {
    case invalidNumber
    case notRinging
    case notOnCall
    case alreadyOnCall
    case timedOut
    case notPaired
    case cableMissing
    case cableNotAllowed
    case adbMissing
    case phoneNotFound
    case callsNotAllowed
    case contactsNotAllowed
    case textsNotAllowed
    case textsUnavailable
    case textTooLong
    case noService
    case textNotSent
    case textUnconfirmed
    case audioNotChanged
    case holdNotChanged
    case soundHelperMissing
    case soundHelperFailed
    case copyHelperMissing
    case copyHelperFailed
    case dndNotAllowed
    case dndStillOn
    case soundRefused
    case microphoneNotAllowed
    case macSoundFailed
    case notAWebLink
    case alertsNotAllowed
    case nothingToCopy
    case clipboardTooLong
    case fileUnreadable
    case fileNotSent
    case fileNotSaved
    case homeOnly
    case filesNotAllowed
    case folderUnreadable
    case fileNotFetched
    case commandFailed

    var message: String {
        switch self {
        case .invalidNumber:
            "Invalid number. Use 3 to 20 digits, with an optional + at the start and no spaces."
        case .notRinging:
            "The phone isn't ringing."
        case .notOnCall:
            "There's no call to hang up."
        case .alreadyOnCall:
            "The phone is already ringing or on a call."
        case .timedOut:
            "The phone took too long to respond. Check its screen before trying again."
        case .cableMissing:
            "Connect the phone with a USB cable, with USB debugging turned on, then try again."
        case .cableNotAllowed:
            "Unlock the phone and tap Allow on “Allow USB debugging?”, then try again."
        case .adbMissing:
            "This needs adb. In Terminal, run: brew install --cask android-platform-tools"
        case .notPaired:
            "Click Pair phone to connect your phone."
        case .phoneNotFound:
            "Phone not found. Make sure it's on the same Wi-Fi as this Mac."
        case .callsNotAllowed:
            "Open Relay on the phone and tap Allow calls and contacts."
        case .contactsNotAllowed:
            "To see contacts, open Relay on the phone and tap Allow calls and contacts."
        case .textsNotAllowed:
            "To use texts, open Relay on the phone and tap Allow texts."
        case .textsUnavailable:
            "Couldn't read texts from the phone. Click the reload button to try again."
        case .textTooLong:
            "Not sent. A text can have up to 1,000 characters."
        case .noService:
            "Not sent. The phone has no mobile signal."
        case .textNotSent:
            "The text wasn't sent, or only part of it was. Check the chat on the phone."
        case .textUnconfirmed:
            "The phone didn't confirm the text. Check the chat there before trying again."
        case .audioNotChanged:
            "The phone couldn't switch the sound. Use the phone's call screen."
        case .holdNotChanged:
            "This call can't be put on hold right now."
        case .soundHelperMissing, .copyHelperMissing:
            "Connect a USB cable or turn on Wireless debugging, then try again. This is needed once after each phone restart."
        case .copyHelperFailed:
            "Relay's copy helper didn't start on the phone. Try again, or restart the phone."
        case .dndNotAllowed:
            "On your phone, open Relay, then Settings > Permissions, and turn on Do Not Disturb."
        case .dndStillOn:
            "Do Not Disturb was turned on by your phone or one of its schedules, so it has to be turned off there."
        case .soundHelperFailed:
            "Relay's sound helper didn't start on the phone. Try again, or restart the phone."
        case .soundRefused:
            "The phone didn't hand over the call's sound. Keep talking on the phone."
        case .microphoneNotAllowed:
            "Allow Relay to use the microphone in System Settings > Privacy & Security > Microphone."
        case .macSoundFailed:
            "This Mac couldn't start its microphone or speakers. Keep talking on the phone."
        case .notAWebLink:
            "Copy a web link first. It should start with https:// or http://."
        case .alertsNotAllowed:
            "Open Relay on the phone and tap Allow links and Ring my phone."
        case .nothingToCopy:
            "Copy some text or a photo on this Mac first."
        case .clipboardTooLong:
            "That's too much text to copy. Send it as a file instead."
        case .fileUnreadable:
            "This Mac couldn't read the file. Folders and some app documents have to be zipped first."
        case .fileNotSent:
            "The connection to the phone dropped, or it stopped answering."
        case .fileNotSaved:
            "The phone couldn't save it. Check that it has free space."
        case .homeOnly:
            "This only works while the phone is on the same Wi-Fi as this Mac."
        case .filesNotAllowed:
            "On your phone, open Relay, then Settings > Permissions, and turn on Phone files."
        case .folderUnreadable:
            "The phone couldn't open it. It may have been moved or deleted."
        case .fileNotFetched:
            "The file didn't arrive. Try again."
        case .commandFailed:
            "The phone didn't accept that command. Check its screen and try again."
        }
    }
}

enum PhoneNumber {
    static func isValidNumber(_ number: String) -> Bool {
        let digits = number.hasPrefix("+") ? number.dropFirst() : Substring(number)
        return (3...20).contains(digits.utf8.count)
            && digits.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
    }

    /// True even if only one of the numbers has a country code.
    static func isSameNumber(_ first: String, _ second: String) -> Bool {
        func digits(_ text: String) -> Substring { Substring(tidyNumber(text)).drop { $0 == "+" || $0 == "0" } }
        let a = digits(first), b = digits(second)
        return min(a.count, b.count) >= 8 && (a.hasSuffix(b) || b.hasSuffix(a))
    }

    /// Removes spaces, dashes and brackets, but keeps anything that makes a number unusable.
    static func tidyNumber(_ number: String) -> String {
        number.filter { $0 == "+" || $0.isNumber || $0.isLetter || "*#,;".contains($0) }
    }

    /// Finds the contact's name even if only one of the numbers has a country code.
    static func contactName(for number: String, in contacts: [Contact]) -> String? {
        if let exact = contacts.first(where: { $0.number == number }) { return exact.name }
        let names = Set(contacts.filter { isSameNumber($0.number, number) }.map(\.name))
        // If different people match, the number is safer than a wrong name.
        return names.count == 1 ? names.first : nil
    }

    /// Removes spaces and dashes from numbers, drops unusable ones and duplicates, and sorts.
    static func tidyContacts(_ contacts: [Contact]) -> [Contact] {
        var seen = Set<String>()
        return contacts.compactMap { contact -> Contact? in
            let number = tidyNumber(contact.number)
            // Contacts synced from several accounts appear more than once.
            guard isValidNumber(number), seen.insert(contact.name + "\n" + number).inserted else { return nil }
            return Contact(name: contact.name, number: number, isFavorite: contact.isFavorite)
        }
        .sorted {
            if $0.isFavorite != $1.isFavorite { return $0.isFavorite }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
