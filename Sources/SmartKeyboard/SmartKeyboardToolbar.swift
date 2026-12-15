#if canImport(UIKit)
import UIKit

@MainActor
internal final class SmartKeyboardToolbar: UIToolbar {
    private let previousItem: UIBarButtonItem
    private let nextItem: UIBarButtonItem
    private let doneItem: UIBarButtonItem

    init(
        tintColor: UIColor?,
        doneTitle: String,
        target: AnyObject,
        previousAction: Selector,
        nextAction: Selector,
        doneAction: Selector
    ) {
        self.previousItem = UIBarButtonItem(
            image: SmartKeyboardToolbar.chevronImage(systemName: "chevron.up", fallbackTitle: "Prev"),
            style: .plain,
            target: target,
            action: previousAction
        )
        if #available(iOS 13.0, *), previousItem.image == nil {
            previousItem.title = "Prev"
        }

        self.nextItem = UIBarButtonItem(
            image: SmartKeyboardToolbar.chevronImage(systemName: "chevron.down", fallbackTitle: "Next"),
            style: .plain,
            target: target,
            action: nextAction
        )
        if #available(iOS 13.0, *), nextItem.image == nil {
            nextItem.title = "Next"
        }

        self.doneItem = UIBarButtonItem(
            title: doneTitle,
            style: .done,
            target: target,
            action: doneAction
        )

        super.init(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 44))

        barStyle = .default
        isTranslucent = true
        autoresizingMask = [.flexibleWidth]
        if let tintColor {
            self.tintColor = tintColor
        }

        let spacer = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        items = [previousItem, nextItem, spacer, doneItem]
        sizeToFit()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        tintColor: UIColor?,
        doneTitle: String,
        canGoPrevious: Bool,
        canGoNext: Bool
    ) {
        if let tintColor {
            self.tintColor = tintColor
        }
        doneItem.title = doneTitle
        previousItem.isEnabled = canGoPrevious
        nextItem.isEnabled = canGoNext
    }

    private static func chevronImage(systemName: String, fallbackTitle: String) -> UIImage? {
        if #available(iOS 13.0, *) {
            return UIImage(systemName: systemName)
        }
        return nil
    }
}
#endif
