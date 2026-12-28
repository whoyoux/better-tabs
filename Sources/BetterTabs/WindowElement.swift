import ApplicationServices

/// A window or an app as Accessibility sees it.
///
/// Every property asks the other app and waits for its answer, so never use this on the main thread.
nonisolated struct WindowElement: @unchecked Sendable, Equatable {
    // AXUIElement is an immutable reference that can be used from any thread.
    let element: AXUIElement

    init(_ element: AXUIElement) { self.element = element }
    init(app pid: pid_t) { element = AXUIElementCreateApplication(pid) }

    /// How long to wait for an app that does not answer. Applies to every element of this process.
    static func setTimeout(_ seconds: Float) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
    }

    subscript<Value>(_ attribute: String) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? Value
    }

    /// An attribute that is another element.
    func related(_ attribute: String) -> WindowElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return WindowElement(value as! AXUIElement)
    }

    var windowID: CGWindowID? { PrivateAPI.windowID(of: element) }
    var title: String { self[kAXTitleAttribute] ?? "" }
    var isMinimized: Bool { self[kAXMinimizedAttribute] ?? false }

    /// False only when the app says that the element is gone, not when the app does not answer.
    var exists: Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) != .invalidUIElement
    }

    /// What the list needs to know about a window, in one question instead of three.
    var windowAttributes: (subrole: String, title: String, isMinimized: Bool)? {
        let names = [kAXSubroleAttribute, kAXTitleAttribute, kAXMinimizedAttribute] as CFArray
        var values: CFArray?
        // Attributes that the window does not have come back as an error value in their place.
        guard AXUIElementCopyMultipleAttributeValues(element, names, [], &values) == .success,
              let values = values as? [AnyObject], values.count == 3 else { return nil }
        return (values[0] as? String ?? "", values[1] as? String ?? "", values[2] as? Bool ?? false)
    }

    @discardableResult func set(_ attribute: String, to value: Bool) -> Bool {
        AXUIElementSetAttributeValue(element, attribute as CFString, value as CFBoolean) == .success
    }

    @discardableResult func perform(_ action: String) -> Bool {
        AXUIElementPerformAction(element, action as CFString) == .success
    }

    static func == (a: Self, b: Self) -> Bool { CFEqual(a.element, b.element) }
}
