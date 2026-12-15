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
}
