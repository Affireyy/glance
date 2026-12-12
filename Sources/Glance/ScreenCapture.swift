import AppKit
import ScreenCaptureKit

enum ScreenCaptureError: LocalizedError {
    case noDisplay
    var errorDescription: String? { "No display was found." }
}

@MainActor
extension NSScreen {
    static var underCursor: NSScreen {
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? main ?? screens[0]
    }

    /// The display Glance captures (and shows its prompt on), per Settings.
    static var forCapture: NSScreen {
        Prefs.shared.captureTarget == .primary ? screens[0] : underCursor
    }
}

@MainActor
enum ScreenCapture {
    /// Captures the display chosen in Settings, leaving Glance's own windows out.
    static func captureSelectedDisplay() async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)

        let displayID = NSScreen.forCapture
            .deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        guard let display = content.displays.first(where: { $0.displayID == displayID })
                ?? content.displays.first
        else { throw ScreenCaptureError.noDisplay }

        let ownApps = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])

        let info = SCShareableContent.info(for: filter)
        let scale = CGFloat(info.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = Int(info.contentRect.width * scale)
        config.height = Int(info.contentRect.height * scale)
        config.showsCursor = false

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
