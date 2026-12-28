import CoreGraphics
import OSLog
import ScreenCaptureKit

/// Takes small pictures of windows for the tiles. Only while the switcher is open, and only when thumbnails are turned on.
///
/// One picture at a time, about 45 ms each. On macOS 27 others saw the system hang while many pictures were taken, so this
/// never asks for a new one before the last one has come back. See docs/MACOS-NOTES.md.
final class WindowCamera {
    private var task: Task<Void, Never>?
    private static let log = Logger(subsystem: "dev.whxx.bettertabs", category: "camera")

    /// Takes pictures in this order. Windows that cannot be captured are left out.
    /// - Parameter size: the largest size in pixels.
    func takePictures(of windows: [CGWindowID], size: CGSize, receive: @escaping (CGWindowID, CGImage) -> Void) {
        let previous = task
        previous?.cancel()
        task = Task {
            await previous?.value
            let start = ContinuousClock.now
            var taken = 0
            guard !Task.isCancelled, let content = await Self.content() else { return }
            for id in windows where !Task.isCancelled {
                guard let picture = await Self.picture(of: id, in: content, size: size), !Task.isCancelled else { continue }
                receive(id, picture)
                taken += 1
            }
            Self.log.debug("\(taken, privacy: .public) of \(windows.count, privacy: .public) pictures in \(start.duration(to: .now) / .milliseconds(1), privacy: .public) ms")
        }
    }

    func stop() { task?.cancel() }

    // MARK: - ScreenCaptureKit

    private nonisolated static func content() async -> SCShareableContent? {
        // Without the permission, the next line would make macOS ask the user again.
        guard CGPreflightScreenCaptureAccess() else { return nil }
        return try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
    }

    private nonisolated static func picture(of id: CGWindowID, in content: SCShareableContent, size: CGSize) async -> CGImage? {
        guard let window = content.windows.first(where: { $0.windowID == id }),
              let display = content.displays.max(by: { overlap($0, window) < overlap($1, window) }) else { return nil }
        // Only the part on the display can be captured.
        let visible = window.frame.intersection(display.frame)
        guard visible.width >= 1, visible.height >= 1 else { return nil }
        let scale = min(size.width / visible.width, size.height / visible.height)
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = visible.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        configuration.width = max(1, Int(visible.width * scale))
        configuration.height = max(1, Int(visible.height * scale))
        configuration.showsCursor = false
        // The usual filter for a single window makes WindowServer log an error for every picture. This one does not, and it
        // also works for windows that are covered, minimized, hidden or on another Space.
        let filter = SCContentFilter(display: display, including: [window])
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) else { return nil }
        return copy(image)
    }

    private nonisolated static func overlap(_ display: SCDisplay, _ window: SCWindow) -> CGFloat {
        let common = display.frame.intersection(window.frame)
        return common.isNull ? 0 : common.width * common.height
    }

    /// The original shares its memory with WindowServer. Kept pictures should not.
    private nonisolated static func copy(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}
