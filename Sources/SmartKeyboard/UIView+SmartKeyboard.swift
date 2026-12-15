#if canImport(UIKit)
import ObjectiveC.runtime
import UIKit

private enum SmartKeyboardAssociatedKeys {
    static var distanceKey: UInt8 = 0
    static var disabledKey: UInt8 = 0
    static var toolbarEnabledKey: UInt8 = 0
    static var shiftContainerKey: UInt8 = 0
}

public extension UIView {
    /// Optional per-view or per-container override for `SmartKeyboard.shared.keyboardDistanceFromTextField`.
    var smartKeyboardDistanceFromTextField: CGFloat? {
        get {
            (objc_getAssociatedObject(self, &SmartKeyboardAssociatedKeys.distanceKey) as? NSNumber)
                .map { CGFloat($0.doubleValue) }
        }
        set {
            let boxed = newValue.map { NSNumber(value: Double($0)) }
            objc_setAssociatedObject(
                self,
                &SmartKeyboardAssociatedKeys.distanceKey,
                boxed,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }

    /// Disables `SmartKeyboard` layout adjustment for this field or any descendant inside this container.
    var smartKeyboardDisabled: Bool {
        get {
            smartKeyboardDisabledOverride ?? false
        }
        set {
            objc_setAssociatedObject(
                self,
                &SmartKeyboardAssociatedKeys.disabledKey,
                NSNumber(value: newValue),
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }

    /// Optional per-field override for `SmartKeyboard.shared.enableAutoToolbar`.
    var smartKeyboardToolbarEnabled: Bool? {
        get {
            (objc_getAssociatedObject(self, &SmartKeyboardAssociatedKeys.toolbarEnabledKey) as? NSNumber)?.boolValue
        }
        set {
            let boxed = newValue.map { NSNumber(value: $0) }
            objc_setAssociatedObject(
                self,
                &SmartKeyboardAssociatedKeys.toolbarEnabledKey,
                boxed,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }

    /// Marks this view as the container `SmartKeyboard` should translate upward when no enclosing `UIScrollView` exists,
    /// keeping sibling bars (such as a custom header or navigation bar) fixed.
    var isSmartKeyboardShiftContainer: Bool {
        get {
            (objc_getAssociatedObject(self, &SmartKeyboardAssociatedKeys.shiftContainerKey) as? NSNumber)?.boolValue ?? false
        }
        set {
            objc_setAssociatedObject(
                self,
                &SmartKeyboardAssociatedKeys.shiftContainerKey,
                NSNumber(value: newValue),
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    }

    internal var smartKeyboardDisabledOverride: Bool? {
        (objc_getAssociatedObject(self, &SmartKeyboardAssociatedKeys.disabledKey) as? NSNumber)?.boolValue
    }
}
#endif
