import Foundation
import os

/// Speech with the screen locked or another app in front (DESIGN T13).
public enum STtsBackground {
    /// Whether the app is set up to speak in the background. iOS: its `UIBackgroundModes` (Info.plist) has `audio`;
    /// without it iOS silences the app as soon as it is no longer in front. The other Apple platforms need nothing.
    ///
    /// The app must also be running then: guidance is kept running by its location updates (sNav's device positions).
    public static var isReady: Bool {
        #if os(iOS)
        return declared(Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes"))
        #else
        return true
        #endif
    }

    static func declared(_ modes: Any?) -> Bool { (modes as? [String])?.contains("audio") ?? false }

    @MainActor private static var told = false

    /// One line in the console, once, when guidance is spoken by an app that iOS will silence in the background.
    @MainActor static func check(_ purpose: STtsPurpose) {
        guard !told, purpose == .navigation, !isReady else { return }
        told = true
        os_log("sTTS: no `audio` in UIBackgroundModes (Info.plist): nothing is spoken with the screen locked or another app in front", type: .info)
    }
}
