#if canImport(UIKit)
import Combine
import UIKit

/// Global, zero-boilerplate keyboard manager for UIKit and SwiftUI.
///
/// Enable once in `AppDelegate` or SwiftUI `App.init()`:
/// ```swift
/// SmartKeyboard.shared.isEnabled = true
/// ```
@MainActor
public final class SmartKeyboard: NSObject, ObservableObject, UIGestureRecognizerDelegate {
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

    /// Extra height (in points) added when the active field shows the keyboard prediction bar.
    /// Set to `0` if your target iOS version already includes the prediction bar in `keyboardFrameEndUserInfoKey`.
    public var predictionBarHeight: CGFloat = 44

    /// When `true`, tapping outside the active text input dismisses the keyboard.
    public var resignOnTouchOutside: Bool = true

    /// Optional custom predicate to override whether tapping `touchedView` should dismiss the keyboard.
    public var shouldResignOnTouch: ((UIView) -> Bool)?

    /// View controller classes where `SmartKeyboard` should not adjust layout.
    public var disabledViewControllerTypes: [UIViewController.Type] = []

    /// Attaches an automatic Previous / Next / Done `UIToolbar` when `inputAccessoryView` is `nil`.
    public var enableAutoToolbar: Bool = false

    /// Optional tint color applied to the automatic toolbar's buttons.
    public var toolbarTintColor: UIColor?

    /// Title used for the automatic toolbar's dismiss button.
    public var toolbarDoneButtonTitle: String = "Done"

    /// View controller classes where the automatic toolbar should not be attached.
    public var disabledToolbarViewControllerTypes: [UIViewController.Type] = []

    /// When `true`, sets `returnKeyType` to `.next` for intermediate fields and `.done` for the last field.
    public var autoManageReturnKeyType: Bool = false

    /// Called when the keyboard is shown (or changes height while visible) with the effective keyboard height.
    public var onKeyboardWillShow: ((CGFloat) -> Void)?

    /// Called when the keyboard is about to hide.
    public var onKeyboardWillHide: (() -> Void)?

    /// Called whenever `currentKeyboardHeight` changes.
    public var onKeyboardHeightDidChange: ((CGFloat) -> Void)?

    /// Height (in points) of the currently visible keyboard, or `0` when hidden.
    @Published public private(set) var currentKeyboardHeight: CGFloat = 0

    /// Returns `true` when there is a previous focusable field in the current container.
    public var canGoPrevious: Bool {
        guard let field = activeField else { return false }
        let fields = orderedResponderFields(for: field)
        guard let index = fields.firstIndex(where: { $0 === field }) else { return false }
        return index > 0
    }

    /// Returns `true` when there is a next focusable field in the current container.
    public var canGoNext: Bool {
        guard let field = activeField else { return false }
        let fields = orderedResponderFields(for: field)
        guard let index = fields.firstIndex(where: { $0 === field }) else { return false }
        return index < fields.count - 1
    }

    private weak var activeField: UIView?
    private weak var shiftedView: UIView?
    private weak var adjustedScrollView: UIScrollView?
    private weak var tapWindow: UIWindow?
    private var tapGesture: UITapGestureRecognizer?

    private var savedContentInsetBottom: CGFloat = 0
    private var savedScrollIndicatorInsetBottom: CGFloat = 0
    private var currentShiftY: CGFloat = 0

    private var lastKeyboardFrameInWindow: CGRect?
    private var lastAnimationDuration: Double = 0.25
    private var lastAnimationCurveRaw: UInt = 7

    private var pendingAdjustmentTask: Task<Void, Never>?
    private weak var lastAdjustedField: UIView?
    private var lastAdjustedKeyboardFrame: CGRect?
    private var lastAdjustedTargetRect: CGRect?
    private var isScrollAnimationInFlight: Bool = false
    private var lastNotifiedShownHeight: CGFloat = 0

    private override init() {
        super.init()
    }

    // MARK: - Field Navigation

    /// Moves focus to the previous text input in the current container.
    @discardableResult
    public func goPrevious() -> Bool {
        navigateField(step: -1)
    }

    /// Moves focus to the next text input in the current container.
    @discardableResult
    public func goNext() -> Bool {
        navigateField(step: 1)
    }

    private func navigateField(step: Int) -> Bool {
        guard let field = activeField else { return false }
        let fields = orderedResponderFields(for: field)
        guard let index = fields.firstIndex(where: { $0 === field }) else { return false }
        let targetIndex = index + step
        guard fields.indices.contains(targetIndex) else { return false }
        return fields[targetIndex].becomeFirstResponder()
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
        nc.addObserver(self, selector: #selector(textViewDidChange(_:)),
                       name: UITextView.textDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(keyboardFrameChanged(_:)),
                       name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        nc.addObserver(self, selector: #selector(keyboardFrameChanged(_:)),
                       name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
        nc.addObserver(self, selector: #selector(keyboardWillHide(_:)),
                       name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    private func stopObserving() {
        NotificationCenter.default.removeObserver(self)
        pendingAdjustmentTask?.cancel()
        pendingAdjustmentTask = nil
        resetAdjustment(duration: 0.2, curveRaw: 7)
        removeTapOutsideGesture()
        lastKeyboardFrameInWindow = nil
        lastNotifiedShownHeight = 0
        updateKeyboardHeight(0)
    }

    // MARK: - Notification Handlers

    @objc private func fieldDidBeginEditing(_ notification: Notification) {
        guard let field = notification.object as? UIView else { return }
        activeField = field

        configureAutoToolbarIfNeeded(for: field)
        configureReturnKeyIfNeeded(for: field)

        if let window = field.window {
            installTapOutsideGestureIfNeeded(on: window)
        }

        // Handle switching between fields or when keyboardFrame arrived before beginEditing.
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
        guard let endedField = notification.object as? UIView else { return }
        cleanupAutoToolbarIfOwned(on: endedField)
        guard activeField === endedField else { return }
        pendingAdjustmentTask?.cancel()
        pendingAdjustmentTask = nil
        activeField = nil
    }

    @objc private func textViewDidChange(_ notification: Notification) {
        guard let textView = notification.object as? UITextView,
              activeField === textView,
              let kbFrame = lastKeyboardFrameInWindow,
              kbFrame.height > 0,
              let window = textView.window else { return }

        scheduleAdjustment(
            field: textView,
            window: window,
            keyboardFrame: kbFrame,
            duration: 0.15,
            curveRaw: lastAnimationCurveRaw
        )
    }

    @objc private func keyboardFrameChanged(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let kbScreenFrame = (userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        else { return }

        let duration = (userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let curveRaw = (userInfo[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7

        lastAnimationDuration = duration
        lastAnimationCurveRaw = curveRaw

        guard let window = activeField?.window ?? activeKeyWindow() else { return }

        let kbFrame = window.convert(kbScreenFrame, from: nil)
        lastKeyboardFrameInWindow = kbFrame

        guard let field = activeField else {
            updateKeyboardHeight(kbFrame.height)
            return
        }

        let effectiveFrame = effectiveKeyboardFrame(kbFrame, for: field)
        updateKeyboardHeight(effectiveFrame.height)
        if effectiveFrame.height > 0, effectiveFrame.height != lastNotifiedShownHeight {
            lastNotifiedShownHeight = effectiveFrame.height
            onKeyboardWillShow?(effectiveFrame.height)
        }

        if notification.name == UIResponder.keyboardDidChangeFrameNotification,
           lastAdjustedField === field,
           (lastAdjustedKeyboardFrame == effectiveFrame || isScrollAnimationInFlight) {
            return
        }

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

        pendingAdjustmentTask?.cancel()
        pendingAdjustmentTask = nil
        activeField = nil
        lastKeyboardFrameInWindow = nil
        lastNotifiedShownHeight = 0
        updateKeyboardHeight(0)
        onKeyboardWillHide?()
        removeTapOutsideGesture()
        resetAdjustment(duration: duration, curveRaw: curveRaw)
    }

    private func updateKeyboardHeight(_ newHeight: CGFloat) {
        guard currentKeyboardHeight != newHeight else { return }
        currentKeyboardHeight = newHeight
        onKeyboardHeightDidChange?(newHeight)
    }

    // MARK: - Prediction Bar Calculation

    private func showsPredictionBar(for field: UIView) -> Bool {
        guard predictionBarHeight > 0,
              let traits = field as? UITextInputTraits else {
            return false
        }
        if traits.isSecureTextEntry == true {
            return false
        }
        if traits.autocorrectionType == .no {
            return false
        }
        if let keyboardType = traits.keyboardType {
            switch keyboardType {
            case .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad:
                return false
            default:
                break
            }
        }
        return true
    }

    private func effectiveKeyboardFrame(_ kbFrame: CGRect, for field: UIView) -> CGRect {
        guard kbFrame.height > 0, showsPredictionBar(for: field) else {
            return kbFrame
        }
        return CGRect(
            x: kbFrame.origin.x,
            y: max(0, kbFrame.origin.y - predictionBarHeight),
            width: kbFrame.size.width,
            height: kbFrame.size.height + predictionBarHeight
        )
    }

    // MARK: - Auto Toolbar & Return Key Management

    private func configureAutoToolbarIfNeeded(for field: UIView) {
        guard isToolbarEnabled(for: field),
              let accessoryField = field as? SmartKeyboardEditableField else { return }

        if let existing = accessoryField.inputAccessoryView as? SmartKeyboardToolbar {
            existing.update(
                tintColor: toolbarTintColor,
                doneTitle: toolbarDoneButtonTitle,
                canGoPrevious: canGoPrevious,
                canGoNext: canGoNext
            )
        } else if accessoryField.inputAccessoryView == nil {
            accessoryField.inputAccessoryView = makeToolbar()
            if accessoryField.isFirstResponder {
                accessoryField.reloadInputViews()
            }
        }
    }

    private func cleanupAutoToolbarIfOwned(on field: UIView) {
        guard let accessoryField = field as? SmartKeyboardEditableField,
              accessoryField.inputAccessoryView is SmartKeyboardToolbar else { return }
        accessoryField.inputAccessoryView = nil
    }

    private func makeToolbar() -> SmartKeyboardToolbar {
        let toolbar = SmartKeyboardToolbar(
            tintColor: toolbarTintColor,
            doneTitle: toolbarDoneButtonTitle,
            target: self,
            previousAction: #selector(handleToolbarPrevious),
            nextAction: #selector(handleToolbarNext),
            doneAction: #selector(handleToolbarDone)
        )
        toolbar.update(
            tintColor: toolbarTintColor,
            doneTitle: toolbarDoneButtonTitle,
            canGoPrevious: canGoPrevious,
            canGoNext: canGoNext
        )
        return toolbar
    }

    private func configureReturnKeyIfNeeded(for field: UIView) {
        guard autoManageReturnKeyType,
              let editableField = field as? SmartKeyboardEditableField else { return }
        let fields = orderedResponderFields(for: field)
        guard let index = fields.firstIndex(where: { $0 === field }) else { return }
        editableField.returnKeyType = (index < fields.count - 1) ? .next : .done
    }

    @objc private func handleToolbarPrevious() {
        goPrevious()
    }

    @objc private func handleToolbarNext() {
        goNext()
    }

    @objc private func handleToolbarDone() {
        activeField?.resignFirstResponder()
    }

    private func isToolbarEnabled(for field: UIView) -> Bool {
        if let vc = owningViewController(for: field),
           disabledToolbarViewControllerTypes.contains(where: { vc.isKind(of: $0) }) {
            return false
        }
        var current: UIView? = field
        while let view = current {
            if let override = view.smartKeyboardToolbarEnabled {
                return override
            }
            current = view.superview
        }
        return enableAutoToolbar
    }

    // MARK: - Layout Adjustment

    private func scheduleAdjustment(
        field: UIView,
        window: UIWindow,
        keyboardFrame: CGRect,
        duration: Double,
        curveRaw: UInt
    ) {
        pendingAdjustmentTask?.cancel()
        pendingAdjustmentTask = Task { @MainActor [weak self, weak field, weak window] in
            guard !Task.isCancelled,
                  let self,
                  let field,
                  let window,
                  self.activeField === field else { return }

            self.pendingAdjustmentTask = nil

            let effectiveFrame = self.effectiveKeyboardFrame(keyboardFrame, for: field)
            self.updateKeyboardHeight(effectiveFrame.height)

            self.applyAdjustment(
                field: field,
                window: window,
                keyboardFrame: effectiveFrame,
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
        if isDisabled(for: field, in: window) {
            resetAdjustment(duration: duration, curveRaw: curveRaw)
            return
        }

        let targetFrame = targetFrameInWindow(for: field, in: window)
        let padding = effectiveDistance(for: field, in: window)
        let options = UIView.AnimationOptions(rawValue: curveRaw << 16)

        guard KeyboardOffsetCalculator.shouldAvoidKeyboard(
            fieldFrameInWindow: targetFrame,
            keyboardFrameInWindow: keyboardFrame,
            windowBounds: window.bounds,
            padding: padding
        ) else {
            resetAdjustment(duration: duration, curveRaw: curveRaw)
            return
        }

        // 1. Prefer adjusting an enclosing vertical UIScrollView so navigation bars stay fixed.
        if let scrollView = enclosingScrollView(for: field) {
            if adjustedScrollView !== scrollView {
                resetAdjustment(duration: 0, curveRaw: curveRaw)
                savedContentInsetBottom = scrollView.contentInset.bottom
                savedScrollIndicatorInsetBottom = scrollView.verticalScrollIndicatorInsets.bottom
                adjustedScrollView = scrollView
            }

            if lastAdjustedField === field,
               lastAdjustedKeyboardFrame == keyboardFrame,
               lastAdjustedTargetRect == targetFrame {
                return
            }

            let isAnchored = KeyboardOffsetCalculator.isAnchoredToBottom(
                keyboardFrameInWindow: keyboardFrame,
                windowBounds: window.bounds
            )
            let systemBottomInset = scrollView.adjustedContentInset.bottom - scrollView.contentInset.bottom
            let targetContentInsetBottom = isAnchored
                ? KeyboardOffsetCalculator.scrollContentInsetBottom(
                    keyboardHeight: keyboardFrame.height,
                    systemBottomInset: systemBottomInset,
                    savedContentInsetBottom: savedContentInsetBottom
                )
                : savedContentInsetBottom
            let targetIndicatorInsetBottom = isAnchored
                ? KeyboardOffsetCalculator.scrollContentInsetBottom(
                    keyboardHeight: keyboardFrame.height,
                    systemBottomInset: systemBottomInset,
                    savedContentInsetBottom: savedScrollIndicatorInsetBottom
                )
                : savedScrollIndicatorInsetBottom

            let deltaY = KeyboardOffsetCalculator.scrollDeltaY(
                fieldFrameInWindow: targetFrame,
                keyboardFrameInWindow: keyboardFrame,
                padding: padding
            )

            lastAdjustedField = field
            lastAdjustedKeyboardFrame = keyboardFrame
            lastAdjustedTargetRect = targetFrame
            if duration > 0, deltaY > 0 {
                isScrollAnimationInFlight = true
            }

            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: options,
                animations: {
                    if scrollView.contentInset.bottom != targetContentInsetBottom {
                        scrollView.contentInset.bottom = targetContentInsetBottom
                        scrollView.layoutIfNeeded()
                    }
                    scrollView.verticalScrollIndicatorInsets.bottom = targetIndicatorInsetBottom
                    if deltaY > 0 {
                        scrollView.contentOffset.y += deltaY
                    }
                },
                completion: { [weak self] _ in
                    Task { @MainActor in
                        self?.isScrollAnimationInFlight = false
                    }
                }
            )
            return
        }

        // 2. Fall back to shifting a marked container or the owning UIViewController's view.
        guard let container = shiftTargetView(for: field) else { return }
        if shiftedView !== container {
            resetAdjustment(duration: 0, curveRaw: curveRaw)
            shiftedView = container
        }

        let shiftY = KeyboardOffsetCalculator.shiftY(
            fieldFrameInWindow: targetFrame,
            keyboardFrameInWindow: keyboardFrame,
            currentShiftY: currentShiftY,
            padding: padding
        )
        currentShiftY = shiftY
        lastAdjustedField = field
        lastAdjustedKeyboardFrame = keyboardFrame
        lastAdjustedTargetRect = targetFrame

        UIView.animate(withDuration: duration, delay: 0, options: options) {
            container.transform = shiftY > 0
                ? CGAffineTransform(translationX: 0, y: -shiftY)
                : .identity
        }
    }

    private func resetAdjustment(duration: Double, curveRaw: UInt) {
        let options = UIView.AnimationOptions(rawValue: curveRaw << 16)
        let viewToReset = shiftedView
        let scrollViewToReset = adjustedScrollView
        let originalBottom = savedContentInsetBottom
        let originalIndicatorBottom = savedScrollIndicatorInsetBottom

        currentShiftY = 0
        shiftedView = nil
        adjustedScrollView = nil
        savedContentInsetBottom = 0
        savedScrollIndicatorInsetBottom = 0
        lastAdjustedField = nil
        lastAdjustedKeyboardFrame = nil
        lastAdjustedTargetRect = nil
        isScrollAnimationInFlight = false

        UIView.animate(withDuration: duration, delay: 0, options: options) {
            viewToReset?.transform = .identity
            scrollViewToReset?.contentInset.bottom = originalBottom
            scrollViewToReset?.verticalScrollIndicatorInsets.bottom = originalIndicatorBottom
        }
    }

    // MARK: - Per-View & SwiftUI Overrides

    private func isDisabled(for field: UIView, in window: UIWindow) -> Bool {
        if let vc = owningViewController(for: field),
           disabledViewControllerTypes.contains(where: { vc.isKind(of: $0) }) {
            return true
        }

        var current: UIView? = field
        while let view = current {
            if let override = view.smartKeyboardDisabledOverride {
                return override
            }
            current = view.superview
        }

        #if canImport(SwiftUI)
        if let swiftUIDisabled = SmartKeyboardScopeRegistry.shared.resolvedOverride(for: field, in: window).disabled {
            return swiftUIDisabled
        }
        #endif

        return false
    }

    private func effectiveDistance(for field: UIView, in window: UIWindow) -> CGFloat {
        var current: UIView? = field
        while let view = current {
            if let override = view.smartKeyboardDistanceFromTextField {
                return override
            }
            current = view.superview
        }

        #if canImport(SwiftUI)
        if let swiftUIDistance = SmartKeyboardScopeRegistry.shared.resolvedOverride(for: field, in: window).distance {
            return swiftUIDistance
        }
        #endif

        return keyboardDistanceFromTextField
    }

    private func targetFrameInWindow(for field: UIView, in window: UIWindow) -> CGRect {
        if let textView = field as? UITextView,
           let selectedRange = textView.selectedTextRange {
            let caretRect = textView.caretRect(for: selectedRange.end)
            let clamped = KeyboardOffsetCalculator.clampedCaretRect(caretRect, within: textView.bounds)
            return textView.convert(clamped, to: window)
        }
        return field.convert(field.bounds, to: window)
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
            if let customHook = shouldResignOnTouch {
                return customHook(touchedView)
            }
            var current: UIView? = touchedView
            while let view = current {
                if view is UITextField || view is UITextView || view is UIControl || view is SmartKeyboardToolbar {
                    return false
                }
                current = view.superview
            }
        }
        return true
    }

    // MARK: - Responder Chain & Hierarchy Helpers

    private func activeKeyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }

    private func enclosingScrollView(for view: UIView) -> UIScrollView? {
        var current = view.superview
        while let superview = current {
            if let scrollView = superview as? UIScrollView, scrollView.isScrollEnabled {
                let isHorizontalOnly = (scrollView.contentSize.width > scrollView.bounds.width)
                    && (scrollView.contentSize.height <= scrollView.bounds.height)
                    && !scrollView.alwaysBounceVertical
                if !isHorizontalOnly {
                    return scrollView
                }
            }
            current = superview.superview
        }
        return nil
    }

    private func shiftTargetView(for field: UIView) -> UIView? {
        var current = field.superview
        while let superview = current {
            if superview.isSmartKeyboardShiftContainer {
                return superview
            }
            current = superview.superview
        }
        return owningViewController(for: field)?.view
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

    private func orderedResponderFields(for field: UIView) -> [UIView] {
        guard let root = owningViewController(for: field)?.view ?? field.window,
              let window = field.window ?? root.window else {
            return []
        }

        var collected: [UIView] = []
        collectFocusableFields(in: root, into: &collected)

        return collected.sorted { lhs, rhs in
            let lf = lhs.convert(lhs.bounds, to: window)
            let rf = rhs.convert(rhs.bounds, to: window)
            if abs(lf.minY - rf.minY) > 4 {
                return lf.minY < rf.minY
            }
            return lf.minX < rf.minX
        }
    }

    private func collectFocusableFields(in view: UIView, into result: inout [UIView]) {
        guard !view.isHidden, view.alpha > 0.01, view.isUserInteractionEnabled else { return }

        if let textField = view as? UITextField {
            if textField.isEnabled, textField.canBecomeFirstResponder, textField.smartKeyboardDisabledOverride != true {
                result.append(textField)
            }
            return
        }

        if let textView = view as? UITextView {
            if textView.isEditable, textView.canBecomeFirstResponder, textView.smartKeyboardDisabledOverride != true {
                result.append(textView)
            }
            return
        }

        for subview in view.subviews {
            collectFocusableFields(in: subview, into: &result)
        }
    }
}

@MainActor
private protocol SmartKeyboardEditableField: UIView {
    var inputAccessoryView: UIView? { get set }
    var returnKeyType: UIReturnKeyType { get set }
}

extension UITextField: SmartKeyboardEditableField {}
extension UITextView: SmartKeyboardEditableField {}
#endif
