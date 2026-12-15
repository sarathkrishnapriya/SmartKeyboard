import CoreGraphics

/// Pure coordinate math for positioning an active field just above the keyboard.
public enum KeyboardOffsetCalculator {
    /// Calculates how many points upward (`>= 0`) a container view must shift
    /// so `fieldFrameInWindow` sits `padding` points above `keyboardFrameInWindow`.
    ///
    /// Pass `currentShiftY` (the upward shift already applied to the container) so
    /// switching directly to another field while shifted computes the unshifted target.
    public static func shiftY(
        fieldFrameInWindow: CGRect,
        keyboardFrameInWindow: CGRect,
        currentShiftY: CGFloat,
        padding: CGFloat = 12
    ) -> CGFloat {
        guard keyboardFrameInWindow.height > 0 else { return 0 }

        let unshiftedFieldMaxY = fieldFrameInWindow.maxY + currentShiftY
        let keyboardTopY = keyboardFrameInWindow.minY
        return max(0, (unshiftedFieldMaxY + padding) - keyboardTopY)
    }

    /// Calculates the additional vertical `contentOffset` delta (`>= 0`) needed
    /// inside an already-scrolled `UIScrollView` so `fieldFrameInWindow` sits
    /// `padding` points above `keyboardFrameInWindow`.
    public static func scrollDeltaY(
        fieldFrameInWindow: CGRect,
        keyboardFrameInWindow: CGRect,
        padding: CGFloat = 12
    ) -> CGFloat {
        guard keyboardFrameInWindow.height > 0 else { return 0 }

        return max(0, (fieldFrameInWindow.maxY + padding) - keyboardFrameInWindow.minY)
    }

    /// Calculates the `contentInset.bottom` needed to cover `keyboardHeight`
    /// without double-counting bottom insets already applied by the system
    /// (such as SwiftUI keyboard safe-area or home-indicator insets).
    public static func scrollContentInsetBottom(
        keyboardHeight: CGFloat,
        systemBottomInset: CGFloat,
        savedContentInsetBottom: CGFloat
    ) -> CGFloat {
        guard keyboardHeight > 0 else { return savedContentInsetBottom }

        let uncoveredKeyboardHeight = max(0, keyboardHeight - max(0, systemBottomInset))
        return max(savedContentInsetBottom, uncoveredKeyboardHeight)
    }

    /// Returns `true` when `keyboardFrameInWindow` is docked/anchored to the bottom edge of `windowBounds`.
    public static func isAnchoredToBottom(
        keyboardFrameInWindow: CGRect,
        windowBounds: CGRect
    ) -> Bool {
        guard keyboardFrameInWindow.height > 0 else { return false }
        return keyboardFrameInWindow.maxY >= windowBounds.height - 1
    }

    /// Determines whether `SmartKeyboard` should adjust layout for `fieldFrameInWindow`
    /// given `keyboardFrameInWindow` (handles floating/split iPad keyboards and hardware keyboard bars).
    public static func shouldAvoidKeyboard(
        fieldFrameInWindow: CGRect,
        keyboardFrameInWindow: CGRect,
        windowBounds: CGRect,
        padding: CGFloat = 12
    ) -> Bool {
        guard keyboardFrameInWindow.height > 0, keyboardFrameInWindow.width > 0 else {
            return false
        }

        let horizontallyOverlaps =
            keyboardFrameInWindow.minX < fieldFrameInWindow.maxX &&
            keyboardFrameInWindow.maxX > fieldFrameInWindow.minX
        guard horizontallyOverlaps else {
            return false
        }

        if isAnchoredToBottom(keyboardFrameInWindow: keyboardFrameInWindow, windowBounds: windowBounds) {
            return true
        }

        // Floating/undocked keyboard: avoid only if it vertically overlaps the field (+ padding).
        return (fieldFrameInWindow.maxY + padding) > keyboardFrameInWindow.minY &&
            fieldFrameInWindow.minY < keyboardFrameInWindow.maxY
    }

    /// Clamps a text-view caret rect inside `bounds`, falling back to `bounds` if the caret rect is invalid.
    public static func clampedCaretRect(_ caretRect: CGRect, within bounds: CGRect) -> CGRect {
        guard !caretRect.isNull, !caretRect.isInfinite,
              caretRect.origin.x.isFinite, caretRect.origin.y.isFinite,
              caretRect.size.width.isFinite, caretRect.size.height.isFinite,
              bounds.width > 0, bounds.height > 0 else {
            return bounds
        }

        let width = min(max(1, caretRect.width), bounds.width)
        let height = min(max(1, caretRect.height), bounds.height)
        let x = min(max(bounds.minX, caretRect.minX), bounds.maxX - width)
        let y = min(max(bounds.minY, caretRect.minY), bounds.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
