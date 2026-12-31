import Foundation
import IOKit.ps
import SystemConfiguration

/// What the paired phone shows about this Mac.
struct MacDetails: Equatable, Sendable {
    let name: String
    /// In percent, or nil on a Mac without a battery.
    let battery: Int?
    let isCharging: Bool

    static func current() -> MacDetails {
        let name = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac"
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            // Also lists things like a UPS.
            guard let about = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                about[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let level = about[kIOPSCurrentCapacityKey] as? Int, let full = about[kIOPSMaxCapacityKey] as? Int, full > 0
            else { continue }
            // Plugged in counts as charging, like on the phone.
            return MacDetails(
                name: name, battery: min(max(level * 100 / full, 0), 100),
                isCharging: about[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return MacDetails(name: name, battery: nil, isCharging: false)
    }
}
