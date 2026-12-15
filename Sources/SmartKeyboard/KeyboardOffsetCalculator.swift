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
}
