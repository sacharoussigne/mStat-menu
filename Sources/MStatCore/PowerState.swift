import Foundation
import IOKit.ps
import IOKit.pwr_mgt

public enum PowerState {
    /// True when the Mac runs on the power adapter (desktops always do).
    public static var isOnACPower: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return true }
        return type == kIOPMACPowerKey
    }
}

/// Keeps the Mac awake while alive (released in `deinit` or `release()`).
public final class SleepAssertion {
    private var id: IOPMAssertionID = 0
    private var held = false

    public init(reason: String) {
        held = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id) == kIOReturnSuccess
    }

    public func release() {
        if held { IOPMAssertionRelease(id) }
        held = false
    }

    deinit { release() }
}
