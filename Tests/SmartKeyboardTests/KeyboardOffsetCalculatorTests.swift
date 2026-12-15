import XCTest
@testable import SmartKeyboard

final class KeyboardOffsetCalculatorTests: XCTestCase {
    func testFieldAlreadyAboveKeyboardReturnsZeroShift() {
        let field = CGRect(x: 20, y: 120, width: 350, height: 48)
        let keyboard = CGRect(x: 0, y: 500, width: 390, height: 344)

        let shift = KeyboardOffsetCalculator.shiftY(
            fieldFrameInWindow: field,
            keyboardFrameInWindow: keyboard,
            currentShiftY: 0,
            padding: 12
        )

        XCTAssertEqual(shift, 0)
    }

    func testCoveredFieldReturnsExactShiftToSitAboveKeyboardWithPadding() {
        let field = CGRect(x: 20, y: 520, width: 350, height: 48) // maxY = 568
        let keyboard = CGRect(x: 0, y: 500, width: 390, height: 344) // minY = 500

        let shift = KeyboardOffsetCalculator.shiftY(
            fieldFrameInWindow: field,
            keyboardFrameInWindow: keyboard,
            currentShiftY: 0,
            padding: 12
        )

        // (568 + 12) - 500 = 80
        XCTAssertEqual(shift, 80)
    }

    func testSwitchingToAnotherFieldWhileShiftedAccountsForCurrentShiftY() {
        // Original unshifted field maxY is 640, currently shifted up by 80 -> visible maxY = 560
        let shiftedField = CGRect(x: 20, y: 512, width: 350, height: 48)
        let keyboard = CGRect(x: 0, y: 500, width: 390, height: 344)

        let shift = KeyboardOffsetCalculator.shiftY(
            fieldFrameInWindow: shiftedField,
            keyboardFrameInWindow: keyboard,
            currentShiftY: 80,
            padding: 12
        )

        // (560 + 80 + 12) - 500 = 152
        XCTAssertEqual(shift, 152)
    }

    func testSwitchingToTopFieldWhileShiftedResetsShiftToZero() {
        // Original unshifted field maxY is 200, currently shifted up by 80 -> visible maxY = 120
        let shiftedTopField = CGRect(x: 20, y: 72, width: 350, height: 48)
        let keyboard = CGRect(x: 0, y: 500, width: 390, height: 344)

        let shift = KeyboardOffsetCalculator.shiftY(
            fieldFrameInWindow: shiftedTopField,
            keyboardFrameInWindow: keyboard,
            currentShiftY: 80,
            padding: 12
        )

        XCTAssertEqual(shift, 0)
    }

    func testZeroHeightKeyboardReturnsZeroShift() {
        let field = CGRect(x: 20, y: 700, width: 350, height: 48)
        let keyboard = CGRect(x: 0, y: 844, width: 390, height: 0)

        let shift = KeyboardOffsetCalculator.shiftY(
            fieldFrameInWindow: field,
            keyboardFrameInWindow: keyboard,
            currentShiftY: 80,
            padding: 12
        )

        XCTAssertEqual(shift, 0)
    }

    func testScrollDeltaReturnsOverlapWhenFieldCoveredInScrollView() {
        let field = CGRect(x: 20, y: 510, width: 350, height: 48) // maxY = 558
        let keyboard = CGRect(x: 0, y: 500, width: 390, height: 344)

        let delta = KeyboardOffsetCalculator.scrollDeltaY(
            fieldFrameInWindow: field,
            keyboardFrameInWindow: keyboard,
            padding: 12
        )

        // (558 + 12) - 500 = 70
        XCTAssertEqual(delta, 70)
    }

    func testScrollContentInsetBottomSubtractsSystemBottomInset() {
        // SwiftUI / system safe area already covers full keyboard height -> no extra contentInset
        XCTAssertEqual(
            KeyboardOffsetCalculator.scrollContentInsetBottom(
                keyboardHeight: 341,
                systemBottomInset: 341,
                savedContentInsetBottom: 0
            ),
            0
        )

        // Home indicator safe area (34 pt) already present -> only add remaining 307 pt
        XCTAssertEqual(
            KeyboardOffsetCalculator.scrollContentInsetBottom(
                keyboardHeight: 341,
                systemBottomInset: 34,
                savedContentInsetBottom: 0
            ),
            307
        )

        // Existing custom bottom inset is preserved if larger than uncovered keyboard height
        XCTAssertEqual(
            KeyboardOffsetCalculator.scrollContentInsetBottom(
                keyboardHeight: 341,
                systemBottomInset: 341,
                savedContentInsetBottom: 24
            ),
            24
        )

        // Zero keyboard height preserves saved contentInset.bottom
        XCTAssertEqual(
            KeyboardOffsetCalculator.scrollContentInsetBottom(
                keyboardHeight: 0,
                systemBottomInset: 34,
                savedContentInsetBottom: 16
            ),
            16
        )
    }

    func testShouldAvoidKeyboardHandlesAnchoredFloatingAndNonOverlappingFrames() {
        let windowBounds = CGRect(x: 0, y: 0, width: 768, height: 1024)
        let field = CGRect(x: 40, y: 600, width: 300, height: 48)

        // Anchored bottom keyboard overlapping horizontally -> should avoid
        let anchoredKeyboard = CGRect(x: 0, y: 700, width: 768, height: 324)
        XCTAssertTrue(
            KeyboardOffsetCalculator.shouldAvoidKeyboard(
                fieldFrameInWindow: field,
                keyboardFrameInWindow: anchoredKeyboard,
                windowBounds: windowBounds,
                padding: 12
            )
        )
        XCTAssertTrue(
            KeyboardOffsetCalculator.isAnchoredToBottom(
                keyboardFrameInWindow: anchoredKeyboard,
                windowBounds: windowBounds
            )
        )

        // Floating iPad keyboard on the right side (no horizontal overlap) -> should not avoid
        let floatingRight = CGRect(x: 420, y: 550, width: 320, height: 260)
        XCTAssertFalse(
            KeyboardOffsetCalculator.shouldAvoidKeyboard(
                fieldFrameInWindow: field,
                keyboardFrameInWindow: floatingRight,
                windowBounds: windowBounds,
                padding: 12
            )
        )
        XCTAssertFalse(
            KeyboardOffsetCalculator.isAnchoredToBottom(
                keyboardFrameInWindow: floatingRight,
                windowBounds: windowBounds
            )
        )

        // Floating iPad keyboard overlapping the field -> should avoid
        let floatingOverlapping = CGRect(x: 100, y: 620, width: 320, height: 260)
        XCTAssertTrue(
            KeyboardOffsetCalculator.shouldAvoidKeyboard(
                fieldFrameInWindow: field,
                keyboardFrameInWindow: floatingOverlapping,
                windowBounds: windowBounds,
                padding: 12
            )
        )

        // Floating keyboard completely above the field -> should not avoid
        let floatingAbove = CGRect(x: 100, y: 100, width: 320, height: 260)
        XCTAssertFalse(
            KeyboardOffsetCalculator.shouldAvoidKeyboard(
                fieldFrameInWindow: field,
                keyboardFrameInWindow: floatingAbove,
                windowBounds: windowBounds,
                padding: 12
            )
        )
    }

    func testClampedCaretRectClampsWithinBoundsAndFallsBackWhenInvalid() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 120)

        let validCaret = CGRect(x: 12, y: 80, width: 2, height: 20)
        XCTAssertEqual(
            KeyboardOffsetCalculator.clampedCaretRect(validCaret, within: bounds),
            validCaret
        )

        let outOfBoundsCaret = CGRect(x: 12, y: 200, width: 2, height: 20)
        XCTAssertEqual(
            KeyboardOffsetCalculator.clampedCaretRect(outOfBoundsCaret, within: bounds),
            CGRect(x: 12, y: 100, width: 2, height: 20)
        )

        XCTAssertEqual(
            KeyboardOffsetCalculator.clampedCaretRect(.null, within: bounds),
            bounds
        )
        XCTAssertEqual(
            KeyboardOffsetCalculator.clampedCaretRect(.infinite, within: bounds),
            bounds
        )
    }
}
