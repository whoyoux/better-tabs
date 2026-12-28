import CoreGraphics
import Observation

/// Whether macOS lets the app take pictures of windows. Only thumbnails need this.
///
/// Remembered, because asking macOS takes about 11 ms, too long for an opening panel. After a change in System Settings
/// macOS offers to open the app again, so the answer does not get old.
@Observable final class CapturePermission {
    private(set) var isGranted = false

    func refresh() { isGranted = CGPreflightScreenCaptureAccess() }

    /// macOS asks the user the first time. Later it does nothing.
    func request() { isGranted = CGRequestScreenCaptureAccess() }
}
