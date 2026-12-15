#if canImport(UIKit)
import UIKit

/// Global, zero-boilerplate keyboard manager for UIKit and SwiftUI.
///
/// Enable once in `AppDelegate` or SwiftUI `App.init()`:
/// ```swift
/// SmartKeyboard.shared.isEnabled = true
/// ```
@MainActor
public final class SmartKeyboard: NSObject, UIGestureRecognizerDelegate {
    public static let shared = SmartKeyboard()

    /// Enables or disables automatic keyboard handling across all screens.
    public var isEnabled: Bool = false {
        didSet {
            guard isEnabled != oldValue else { return }
            isEnabled ? startObserving() : stopObserving()
        }
    }

    /// Extra vertical spacing (in points) kept between the active field and the keyboard.
    public var keyboardDistanceFromTextField: CGFloat = 12

    /// When `true`, tapping outside the active text input dismisses the keyboard.
    public var resignOnTouchOutside: Bool = true

    /// View controller classes where `SmartKeyboard` should not adjust layout.
    public var disabledViewControllerTypes: [UIViewController.Type] = []

    /// Height (in points) of the currently visible keyboard, or `0` when hidden.
    public private(set) var currentKeyboardHeight: CGFloat = 0

    private weak var activeField: UIView?
    private weak var shiftedViewController: UIViewController?
    private weak var adjustedScrollView: UIScrollView?
    private weak var tapWindow: UIWindow?
    private var tapGesture: UITapGestureRecognizer?

    private var savedContentInsetBottom: CGFloat = 0
    private var savedScrollIndicatorInsetBottom: CGFloat = 0
    private var currentShiftY: CGFloat = 0

    private var lastKeyboardFrameInWindow: CGRect?
    private var lastAnimationDuration: Double = 0.25
    private var lastAnimationCurveRaw: UInt = 7

    private override init() {
        super.init()
    }

    // MARK: - Observation Lifecycle

    private func startObserving() {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(fieldDidBeginEditing(_:)),
                       name: UITextField.textDidBeginEditingNotification, object: nil)
        nc.addObserver(self, selector: #selector(fieldDidEndEditing(_:)),
                       name: UITextField.textDidEndEditingNotification, object: nil)
        nc.addObserver(self, selector: #selector(fieldDidBeginEditing(_:)),
                       name: UITextView.textDidBeginEditingNotification, object: nil)
        nc.addObserver(self, selector: #selector(fieldDidEndEditing(_:)),
                       name: UITextView.textDidEndEditingNotification, object: nil)
        nc.addObserver(self, selector: #selector(keyboardWillChangeFrame(_:)),
                       name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        nc.addObserver(self, selector: #selector(keyboardWillHide(_:)),
                       name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    private func stopObserving() {
        NotificationCenter.default.removeObserver(self)
        resetAdjustment(duration: 0.2, curveRaw: 7)
        removeTapOutsideGesture()
        lastKeyboardFrameInWindow = nil
        currentKeyboardHeight = 0
    }

    // MARK: - Notification Handlers

    @objc private func fieldDidBeginEditing(_ notification: Notification) {
        guard let field = notification.object as? UIView else { return }
        activeField = field

        if let window = field.window {
            installTapOutsideGestureIfNeeded(on: window)
        }

        // Handle switching between fields while the keyboard is already visible.
        if let kbFrame = lastKeyboardFrameInWindow,
           kbFrame.height > 0,
           let window = field.window {
            scheduleAdjustment(
                field: field,
                window: window,
                keyboardFrame: kbFrame,
                duration: lastAnimationDuration,
                curveRaw: lastAnimationCurveRaw
            )
        }
    }

    @objc private func fieldDidEndEditing(_ notification: Notification) {
        guard let endedField = notification.object as? UIView,
              activeField === endedField else { return }
        activeField = nil
    }

    @objc private func keyboardWillChangeFrame(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let kbScreenFrame = (userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        else { return }

        let duration = (userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let curveRaw = (userInfo[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7

        lastAnimationDuration = duration
        lastAnimationCurveRaw = curveRaw

        guard let field = activeField, let window = field.window else { return }

        let kbFrame = window.convert(kbScreenFrame, from: nil)
        lastKeyboardFrameInWindow = kbFrame
        currentKeyboardHeight = kbFrame.height

        installTapOutsideGestureIfNeeded(on: window)
        scheduleAdjustment(
            field: field,
            window: window,
            keyboardFrame: kbFrame,
            duration: duration,
            curveRaw: curveRaw
        )
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        let userInfo = notification.userInfo ?? [:]
        let duration = (userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let curveRaw = (userInfo[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7

        activeField = nil
        lastKeyboardFrameInWindow = nil
        currentKeyboardHeight = 0
        removeTapOutsideGesture()
        resetAdjustment(duration: duration, curveRaw: curveRaw)
    }

    // MARK: - Layout Adjustment

    private func scheduleAdjustment(
        field: UIView,
        window: UIWindow,
        keyboardFrame: CGRect,
        duration: Double,
        curveRaw: UInt
    ) {
        // Yield one runloop turn so SwiftUI/AutoLayout finishes any native safe-area pass
        // before we measure whether the active field is still covered.
        Task { @MainActor [weak self, weak field, weak window] in
            guard let self,
                  let field,
                  let window,
                  self.activeField === field else { return }

            self.applyAdjustment(
                field: field,
                window: window,
                keyboardFrame: keyboardFrame,
                duration: duration,
                curveRaw: curveRaw
            )
        }
    }

    private func applyAdjustment(
        field: UIView,
        window: UIWindow,
        keyboardFrame: CGRect,
        duration: Double,
        curveRaw: UInt
    ) {
        if let vc = owningViewController(for: field),
           disabledViewControllerTypes.contains(where: { vc.isKind(of: $0) }) {
            return
        }

        let fieldFrame = field.convert(field.bounds, to: window)
        let padding = keyboardDistanceFromTextField
        let options = UIView.AnimationOptions(rawValue: curveRaw << 16)

        // 1. Prefer adjusting an enclosing UIScrollView so navigation bars stay fixed.
        if let scrollView = enclosingScrollView(for: field) {
            if adjustedScrollView !== scrollView {
                resetAdjustment(duration: 0, curveRaw: curveRaw)
                savedContentInsetBottom = scrollView.contentInset.bottom
                savedScrollIndicatorInsetBottom = scrollView.verticalScrollIndicatorInsets.bottom
                adjustedScrollView = scrollView
            }

            let deltaY = KeyboardOffsetCalculator.scrollDeltaY(
                fieldFrameInWindow: fieldFrame,
                keyboardFrameInWindow: keyboardFrame,
                padding: padding
            )

            UIView.animate(withDuration: duration, delay: 0, options: options) {
                scrollView.contentInset.bottom = max(self.savedContentInsetBottom, keyboardFrame.height)
                scrollView.verticalScrollIndicatorInsets.bottom = max(
                    self.savedScrollIndicatorInsetBottom,
                    keyboardFrame.height
                )
                if deltaY > 0 {
                    scrollView.contentOffset.y += deltaY
                }
            }
            return
        }

        // 2. Fall back to shifting the owning UIViewController (UIKit or SwiftUI UIHostingController).
        guard let vc = owningViewController(for: field) else { return }
        if shiftedViewController !== vc {
            resetAdjustment(duration: 0, curveRaw: curveRaw)
            shiftedViewController = vc
        }

        let shiftY = KeyboardOffsetCalculator.shiftY(
            fieldFrameInWindow: fieldFrame,
            keyboardFrameInWindow: keyboardFrame,
            currentShiftY: currentShiftY,
            padding: padding
        )
        currentShiftY = shiftY

        UIView.animate(withDuration: duration, delay: 0, options: options) {
            vc.view.transform = shiftY > 0
                ? CGAffineTransform(translationX: 0, y: -shiftY)
                : .identity
        }
    }

    private func resetAdjustment(duration: Double, curveRaw: UInt) {
        let options = UIView.AnimationOptions(rawValue: curveRaw << 16)
        let vcToReset = shiftedViewController
        let scrollViewToReset = adjustedScrollView
        let originalBottom = savedContentInsetBottom
        let originalIndicatorBottom = savedScrollIndicatorInsetBottom

        currentShiftY = 0
        shiftedViewController = nil
        adjustedScrollView = nil
        savedContentInsetBottom = 0
        savedScrollIndicatorInsetBottom = 0

        UIView.animate(withDuration: duration, delay: 0, options: options) {
            vcToReset?.view.transform = .identity
            scrollViewToReset?.contentInset.bottom = originalBottom
            scrollViewToReset?.verticalScrollIndicatorInsets.bottom = originalIndicatorBottom
        }
    }

    // MARK: - Tap Outside To Dismiss

    private func installTapOutsideGestureIfNeeded(on window: UIWindow) {
        guard resignOnTouchOutside else { return }
        if tapWindow === window, tapGesture != nil { return }

        removeTapOutsideGesture()
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleOutsideTap))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
        tapWindow = window
        tapGesture = tap
    }

    private func removeTapOutsideGesture() {
        if let tap = tapGesture, let window = tapWindow {
            window.removeGestureRecognizer(tap)
        }
        tapGesture = nil
        tapWindow = nil
    }

    @objc private func handleOutsideTap() {
        tapWindow?.endEditing(true)
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard resignOnTouchOutside else { return false }
        if let touchedView = touch.view {
            if touchedView is UITextField || touchedView is UITextView || touchedView is UIControl {
                return false
            }
        }
        return true
    }

    // MARK: - Responder Chain Helpers

    private func enclosingScrollView(for view: UIView) -> UIScrollView? {
        var current = view.superview
        while let superview = current {
            if let scrollView = superview as? UIScrollView, scrollView.isScrollEnabled {
                return scrollView
            }
            current = superview.superview
        }
        return nil
    }

    private func owningViewController(for view: UIView) -> UIViewController? {
        var responder: UIResponder? = view
        while let next = responder?.next {
            if let vc = next as? UIViewController {
                return vc
            }
            responder = next
        }
        return nil
    }
}
#endif
