#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import SmartKeyboard

@MainActor
final class SmartKeyboardTests: XCTestCase {
    private var window: UIWindow!
    private var viewController: UIViewController!
    private var scrollView: UIScrollView!
    private var textField: UITextField!

    override func setUp() async throws {
        try await super.setUp()
        SmartKeyboard.shared.isEnabled = false
        SmartKeyboard.shared.keyboardDistanceFromTextField = 12
        SmartKeyboard.shared.predictionBarHeight = 0
        SmartKeyboard.shared.enableAutoToolbar = false
        SmartKeyboard.shared.autoManageReturnKeyType = false
        SmartKeyboard.shared.disabledViewControllerTypes = []
        SmartKeyboard.shared.disabledToolbarViewControllerTypes = []
        SmartKeyboard.shared.shouldResignOnTouch = nil
        SmartKeyboard.shared.onKeyboardWillShow = nil
        SmartKeyboard.shared.onKeyboardWillHide = nil
        SmartKeyboard.shared.onKeyboardHeightDidChange = nil

        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 812))
        viewController = UIViewController()
        scrollView = UIScrollView(frame: window.bounds)
        scrollView.contentSize = CGSize(width: 375, height: 1000)

        textField = UITextField(frame: CGRect(x: 20, y: 502, width: 335, height: 48)) // maxY = 550
        textField.keyboardType = .numberPad
        textField.autocorrectionType = .no

        scrollView.addSubview(textField)
        viewController.view.addSubview(scrollView)
        window.rootViewController = viewController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()

        SmartKeyboard.shared.isEnabled = true
    }

    override func tearDown() async throws {
        SmartKeyboard.shared.isEnabled = false
        window.isHidden = true
        window = nil
        viewController = nil
        scrollView = nil
        textField = nil
        try await super.tearDown()
    }

    func testScrollViewWithSystemBottomInsetDoesNotDoubleInset() async {
        viewController.additionalSafeAreaInsets.bottom = 341
        window.layoutIfNeeded()

        postBeginEditing(textField)
        postKeyboardFrame(
            name: UIResponder.keyboardWillChangeFrameNotification,
            frame: CGRect(x: 0, y: 471, width: 375, height: 341)
        )

        await settleMainActorTasks()

        // systemBottomInset already covers 341 pt, so contentInset.bottom should remain 0.
        XCTAssertEqual(scrollView.contentInset.bottom, 0, accuracy: 0.5)
    }

    func testDuplicateKeyboardDidChangeFrameDoesNotReapplyDeltaY() async {
        // Disable safe-area inset so we isolate SmartKeyboard's scroll offset math.
        scrollView.contentInsetAdjustmentBehavior = .never
        window.layoutIfNeeded()

        let kbFrame = CGRect(x: 0, y: 471, width: 375, height: 341)
        // field maxY = 550, kb minY = 471, padding = 12 -> expected offset = 91
        postBeginEditing(textField)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame)
        await settleMainActorTasks()

        let offsetAfterWillChange = scrollView.contentOffset.y
        XCTAssertEqual(offsetAfterWillChange, 91, accuracy: 1.0)

        // Simulate keyboardDidChangeFrame firing with the exact same frame.
        postKeyboardFrame(name: UIResponder.keyboardDidChangeFrameNotification, frame: kbFrame)
        await settleMainActorTasks()

        XCTAssertEqual(scrollView.contentOffset.y, offsetAfterWillChange, accuracy: 1.0)
    }

    func testRapidWillChangeFrameNotificationsCancelPreviousTask() async {
        scrollView.contentInsetAdjustmentBehavior = .never
        window.layoutIfNeeded()

        postBeginEditing(textField)
        // Two rapid notifications before the scheduled Task runs:
        postKeyboardFrame(
            name: UIResponder.keyboardWillChangeFrameNotification,
            frame: CGRect(x: 0, y: 521, width: 375, height: 291)
        )
        postKeyboardFrame(
            name: UIResponder.keyboardWillChangeFrameNotification,
            frame: CGRect(x: 0, y: 471, width: 375, height: 341)
        )

        await settleMainActorTasks()

        // Only the final frame (minY = 471 -> offset = 91) should be applied, not stacked.
        XCTAssertEqual(scrollView.contentOffset.y, 91, accuracy: 1.0)
    }

    func testInFlightAnimationSkipsDuplicateDidChangeFrameAndHideCancelsPendingTask() async {
        scrollView.contentInsetAdjustmentBehavior = .never
        window.layoutIfNeeded()

        let kbFrame = CGRect(x: 0, y: 471, width: 375, height: 341)
        postBeginEditing(textField)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame, duration: 0.25)
        await settleMainActorTasks()

        // Fire keyboardDidChangeFrame while the 0.25s animation is still in flight.
        postKeyboardFrame(name: UIResponder.keyboardDidChangeFrameNotification, frame: kbFrame, duration: 0.25)
        await settleMainActorTasks()

        XCTAssertEqual(scrollView.contentOffset.y, 91, accuracy: 1.0)

        // Reset, schedule a new adjustment, and immediately hide before the Task runs.
        NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil)
        await settleMainActorTasks()
        scrollView.contentOffset.y = 0

        postBeginEditing(textField)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame, duration: 0.25)
        NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil)
        await settleMainActorTasks()

        XCTAssertEqual(scrollView.contentOffset.y, 0, accuracy: 1.0)
        XCTAssertEqual(scrollView.contentInset.bottom, 0, accuracy: 0.5)
    }

    func testAutoToolbarAttachesOnlyWhenInputAccessoryViewIsNilAndNavigatesFields() async {
        SmartKeyboard.shared.enableAutoToolbar = true
        SmartKeyboard.shared.autoManageReturnKeyType = true

        let secondField = UITextField(frame: CGRect(x: 20, y: 580, width: 335, height: 48))
        let customField = UITextField(frame: CGRect(x: 20, y: 650, width: 335, height: 48))
        let customAccessory = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 44))
        customField.inputAccessoryView = customAccessory

        scrollView.addSubview(secondField)
        scrollView.addSubview(customField)
        window.layoutIfNeeded()

        // First field becomes active -> gets SmartKeyboard toolbar and .next return key
        textField.becomeFirstResponder()
        postBeginEditing(textField)
        await settleMainActorTasks()

        XCTAssertNotNil(textField.inputAccessoryView)
        XCTAssertEqual(textField.returnKeyType, .next)
        XCTAssertFalse(SmartKeyboard.shared.canGoPrevious)
        XCTAssertTrue(SmartKeyboard.shared.canGoNext)

        // Navigate forward to secondField
        XCTAssertTrue(SmartKeyboard.shared.goNext())
        postBeginEditing(secondField)
        await settleMainActorTasks()

        XCTAssertTrue(SmartKeyboard.shared.canGoPrevious)
        XCTAssertTrue(SmartKeyboard.shared.canGoNext)

        // Navigate forward to customField -> existing custom accessory must not be overwritten
        XCTAssertTrue(SmartKeyboard.shared.goNext())
        postBeginEditing(customField)
        await settleMainActorTasks()

        XCTAssertTrue(customField.inputAccessoryView === customAccessory)
        XCTAssertEqual(customField.returnKeyType, .done)
        XCTAssertFalse(SmartKeyboard.shared.canGoNext)

        // Navigate backward to secondField
        XCTAssertTrue(SmartKeyboard.shared.goPrevious())
        await settleMainActorTasks()
        XCTAssertTrue(secondField.isFirstResponder)
    }

    func testAutoToolbarUsesClassicOpaqueBarAppearance() async {
        SmartKeyboard.shared.enableAutoToolbar = true

        textField.becomeFirstResponder()
        postBeginEditing(textField)
        await settleMainActorTasks()

        guard let toolbar = textField.inputAccessoryView as? UIToolbar else {
            return XCTFail("Expected UIToolbar inputAccessoryView")
        }

        XCTAssertFalse(toolbar.isTranslucent)
        XCTAssertEqual(toolbar.standardAppearance.backgroundColor, .secondarySystemBackground)
        if #available(iOS 15.0, *) {
            XCTAssertEqual(toolbar.scrollEdgeAppearance?.backgroundColor, .secondarySystemBackground)
        }
        if #available(iOS 26.0, *) {
            let visibleItems = (toolbar.items ?? []).filter { $0.title != nil || $0.image != nil }
            XCTAssertEqual(visibleItems.count, 3)
            for item in visibleItems {
                XCTAssertTrue(item.hidesSharedBackground)
            }
        }
    }

    func testPerViewOverridesAndDisabledState() async {
        scrollView.contentInsetAdjustmentBehavior = .never
        textField.smartKeyboardDistanceFromTextField = 30
        window.layoutIfNeeded()

        let kbFrame = CGRect(x: 0, y: 471, width: 375, height: 341)
        postBeginEditing(textField)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame)
        await settleMainActorTasks()

        // field maxY = 550, kb minY = 471, per-field padding = 30 -> 550 + 30 - 471 = 109
        XCTAssertEqual(scrollView.contentOffset.y, 109, accuracy: 1.0)

        // Disable on ancestor container -> skips adjustment
        NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil)
        await settleMainActorTasks()
        scrollView.contentOffset.y = 0
        scrollView.smartKeyboardDisabled = true

        postBeginEditing(textField)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame)
        await settleMainActorTasks()

        XCTAssertEqual(scrollView.contentOffset.y, 0, accuracy: 1.0)
        scrollView.smartKeyboardDisabled = false
    }

    func testTextViewTextDidChangeTracksCaretLine() async {
        scrollView.contentInsetAdjustmentBehavior = .never
        let textView = UITextView(frame: CGRect(x: 20, y: 260, width: 335, height: 320)) // maxY = 580
        textView.font = UIFont.systemFont(ofSize: 16)
        textView.text = "Line 1"
        scrollView.addSubview(textView)
        window.layoutIfNeeded()

        let kbFrame = CGRect(x: 0, y: 471, width: 375, height: 341)
        textView.becomeFirstResponder()
        postTextViewBeginEditing(textView)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame)
        await settleMainActorTasks()

        // Caret on Line 1 is near top of textView (~268 + ~20 = ~288), well above 471 -> no scroll needed.
        XCTAssertEqual(scrollView.contentOffset.y, 0, accuracy: 1.0)

        // Add many lines so caret moves below keyboard minY (471)
        textView.text = (1...14).map { "Line \($0)" }.joined(separator: "\n")
        textView.selectedRange = NSRange(location: (textView.text as NSString).length, length: 0)
        NotificationCenter.default.post(name: UITextView.textDidChangeNotification, object: textView)
        await settleMainActorTasks()

        XCTAssertGreaterThan(scrollView.contentOffset.y, 0)
    }

    func testFloatingKeyboardWithoutOverlapDoesNotShiftOrInset() async {
        scrollView.contentInsetAdjustmentBehavior = .never
        textField.frame = CGRect(x: 20, y: 502, width: 200, height: 48)
        window.layoutIfNeeded()

        let floatingRightFrame = CGRect(x: 240, y: 400, width: 130, height: 260)
        postBeginEditing(textField)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: floatingRightFrame)
        await settleMainActorTasks()

        XCTAssertEqual(scrollView.contentOffset.y, 0, accuracy: 1.0)
        XCTAssertEqual(scrollView.contentInset.bottom, 0, accuracy: 0.5)
    }

    func testKeyboardCallbacksAndHeightPublisherFire() async {
        var shownHeights: [CGFloat] = []
        var changedHeights: [CGFloat] = []
        var hideCount = 0

        SmartKeyboard.shared.onKeyboardWillShow = { shownHeights.append($0) }
        SmartKeyboard.shared.onKeyboardHeightDidChange = { changedHeights.append($0) }
        SmartKeyboard.shared.onKeyboardWillHide = { hideCount += 1 }

        let kbFrame = CGRect(x: 0, y: 471, width: 375, height: 341)
        postBeginEditing(textField)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame)
        await settleMainActorTasks()

        XCTAssertEqual(shownHeights, [341])
        XCTAssertEqual(changedHeights.last, 341)
        XCTAssertEqual(SmartKeyboard.shared.currentKeyboardHeight, 341)

        NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil)
        await settleMainActorTasks()

        XCTAssertEqual(hideCount, 1)
        XCTAssertEqual(changedHeights.last, 0)
        XCTAssertEqual(SmartKeyboard.shared.currentKeyboardHeight, 0)
    }

    func testShiftContainerTranslatesOnlyMarkedContainerNotWholeViewController() async {
        let headerView = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 88))
        let bodyContainer = UIView(frame: CGRect(x: 0, y: 88, width: 375, height: 724))
        bodyContainer.isSmartKeyboardShiftContainer = true

        let vc = UIViewController()
        let field = UITextField(frame: CGRect(x: 20, y: 462, width: 335, height: 48)) // window maxY = 88 + 510 = 598
        bodyContainer.addSubview(field)
        vc.view.addSubview(headerView)
        vc.view.addSubview(bodyContainer)
        window.rootViewController = vc
        window.layoutIfNeeded()

        let kbFrame = CGRect(x: 0, y: 500, width: 375, height: 312)
        postBeginEditing(field)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame)
        await settleMainActorTasks()

        // Body container shifts up by (598 + 12) - 500 = 110; vc.view stays fixed.
        XCTAssertEqual(vc.view.transform.ty, 0, accuracy: 0.5)
        XCTAssertEqual(bodyContainer.transform.ty, -110, accuracy: 0.5)
    }

    func testSwiftUIModifiersScopeOverridesAndHeightObserver() async {
        var observedHeights: [CGFloat] = []
        let hostedField = UITextField(frame: .zero)
        let rootView = VStack(spacing: 0) {
            Color.clear.frame(height: 500)
            TestHostedFieldView(textField: hostedField)
                .frame(width: 335, height: 48)
                .smartKeyboardDistance(28)
            Spacer()
        }
        .edgesIgnoringSafeArea(.all)
        .onKeyboardHeightChange { observedHeights.append($0) }

        let host = UIHostingController(rootView: rootView)
        host.view.frame = window.bounds
        window.rootViewController = host
        window.layoutIfNeeded()
        await settleMainActorTasks()

        let fieldFrame = hostedField.convert(hostedField.bounds, to: window)
        let kbFrame = CGRect(x: 0, y: fieldFrame.maxY - 20, width: 375, height: window.bounds.height - (fieldFrame.maxY - 20))
        postBeginEditing(hostedField)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame)
        await settleMainActorTasks()

        // Overlap is 20 + per-field SwiftUI distance 28 = 48
        XCTAssertEqual(host.view.transform.ty, -48, accuracy: 2.0)
        XCTAssertTrue(observedHeights.contains(kbFrame.height))
    }

    func testSwiftUIScrollViewInsideUIHostingControllerDoesNotOverScroll() async {
        let field1 = UITextField(frame: .zero)
        let field2 = UITextField(frame: .zero)

        let rootView = ScrollView {
            VStack(spacing: 10) {
                Color.clear.frame(height: 360)
                TestHostedFieldView(textField: field1)
                    .frame(height: 56)
                TestHostedFieldView(textField: field2)
                    .frame(height: 56)
                Color.clear.frame(height: 220)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .edgesIgnoringSafeArea(.top)

        let host = UIHostingController(rootView: rootView)
        let containerVC = UIViewController()
        containerVC.addChild(host)
        containerVC.view.addSubview(host.view)
        host.view.frame = window.bounds
        host.didMove(toParent: containerVC)
        window.rootViewController = containerVC
        window.layoutIfNeeded()
        await settleMainActorTasks()

        let kbFrame = CGRect(x: 0, y: 471, width: 375, height: 341)

        // Simulate SwiftUI keyboard safe-area inset + SmartKeyboard notification
        host.additionalSafeAreaInsets.bottom = 341
        postBeginEditing(field2)
        postKeyboardFrame(name: UIResponder.keyboardWillChangeFrameNotification, frame: kbFrame, duration: 0.25)
        await settleMainActorTasks()
        try? await Task.sleep(nanoseconds: 300_000_000)

        let field2After = field2.convert(field2.bounds, to: window)

        // Field 2 should sit just above keyboard (471 - 12 = 459), NOT pushed far away from keyboard top!
        XCTAssertGreaterThanOrEqual(field2After.maxY, 440)
        XCTAssertLessThanOrEqual(field2After.maxY, 460)
    }

    // MARK: - Helpers

    private func postBeginEditing(_ field: UITextField) {
        NotificationCenter.default.post(
            name: UITextField.textDidBeginEditingNotification,
            object: field
        )
    }

    private func postTextViewBeginEditing(_ textView: UITextView) {
        NotificationCenter.default.post(
            name: UITextView.textDidBeginEditingNotification,
            object: textView
        )
    }

    private func postKeyboardFrame(name: Notification.Name, frame: CGRect, duration: Double = 0.0) {
        NotificationCenter.default.post(
            name: name,
            object: nil,
            userInfo: [
                UIResponder.keyboardFrameEndUserInfoKey: NSValue(cgRect: frame),
                UIResponder.keyboardAnimationDurationUserInfoKey: duration,
                UIResponder.keyboardAnimationCurveUserInfoKey: UInt(7)
            ]
        )
    }

    private func settleMainActorTasks() async {
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)
        await Task.yield()
    }
}

private struct TestHostedFieldView: UIViewRepresentable {
    let textField: UITextField

    func makeUIView(context: Context) -> UITextField { textField }
    func updateUIView(_ uiView: UITextField, context: Context) {}
}
#endif
