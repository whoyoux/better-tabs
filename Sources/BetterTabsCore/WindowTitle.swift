/// The text under a tile.
public enum WindowTitle {
    private static let separators = [" - ", " – ", " — "]

    /// Cuts the app's name off the end of a title, because the icon already says it.
    ///
    /// "GitHub - Google Chrome – Work" becomes "GitHub": browsers can add a profile after their name.
    ///
    /// - Parameter appNames: every name the app may use for itself. The first one replaces an empty title.
    public static func short(_ title: String, appNames: [String]) -> String {
        // Trimmed last: the space in front of a separator is part of it, even when nothing comes before.
        var result = title
        for name in appNames where !name.isEmpty {
            for separator in separators {
                guard let range = result.ranges(of: separator + name).last else { continue }
                let rest = result[range.upperBound...]
                if rest.allSatisfy(\.isWhitespace) || separators.contains(where: rest.hasPrefix) {
                    result = String(result[..<range.lowerBound])
                }
            }
        }
        result = result.trimmed
        return result.isEmpty ? appNames.first ?? "" : result
    }
}

private extension String {
    var trimmed: String {
        guard let first = firstIndex(where: { !$0.isWhitespace }), let last = lastIndex(where: { !$0.isWhitespace }) else { return "" }
        return String(self[first...last])
    }
}
