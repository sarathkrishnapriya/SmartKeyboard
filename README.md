# SmartKeyboard

Automatic, zero-boilerplate keyboard avoidance for **UIKit** and **SwiftUI** — inspired by `IQKeyboardManagerSwift`.

Enable once at app launch and every `UITextField`, `UITextView`, SwiftUI `TextField`, and `TextEditor` automatically moves just above the keyboard.

## Features

- **One-line global setup** — works across all screens without per-screen delegates or modifiers
- **UIKit + SwiftUI support** — works with `UIViewController`, `UIScrollView`, and SwiftUI `UIHostingController`
- **Smart container detection** — adjusts `contentInset` + `contentOffset` inside `UIScrollView` (without double-insetting SwiftUI safe-area scroll views), or shifts a marked container / owning view controller
- **Automatic toolbar & field navigation** — optional Previous / Next / Done `UIToolbar` (`enableAutoToolbar`), `goPrevious()` / `goNext()`, and `autoManageReturnKeyType`
- **Multiline `UITextView` caret tracking** — follows the active caret line as text grows
- **Per-view & SwiftUI overrides** — `.smartKeyboardDisabled()`, `.smartKeyboardDistance(_:)`, and `UIView` overrides
- **Reactive height & callbacks** — `ObservableObject` (`$currentKeyboardHeight`), `.onKeyboardHeightChange`, and lifecycle callbacks
- **Floating / hardware keyboard guard** — ignores non-overlapping floating iPad or hardware keyboards
- **Tap outside to dismiss** — enabled by default (`resignOnTouchOutside = true`) with `shouldResignOnTouch` hook

## Requirements

- iOS 13.0+
- Swift 5.9+ (Xcode 15+)

## Installation (Swift Package Manager)

### Option 1: Xcode
1. Open your Xcode project.
2. Go to **File → Add Package Dependencies...**
3. Enter the repository URL:
   ```text
   https://github.com/sarathkrishnapriya/SmartKeyboard.git
   ```
4. Set Dependency Rule to **Up to Next Major Version** (`1.0.0`) and click **Add Package**.
5. Add **SmartKeyboard** to your app target.

### Option 2: `Package.swift`
Add `SmartKeyboard` to your `dependencies` and target dependencies:

```swift
dependencies: [
    .package(url: "https://github.com/sarathkrishnapriya/SmartKeyboard.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourTarget",
        dependencies: ["SmartKeyboard"]
    )
]
```

## Quick Start (One Line)

### SwiftUI (`App` lifecycle — no `AppDelegate`)
```swift
import SwiftUI
import SmartKeyboard

@main
struct MyApp: App {
    init() {
        SmartKeyboard.shared.isEnabled = true
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
```

### UIKit (`SceneDelegate.swift` — no `AppDelegate`)
```swift
import UIKit
import SmartKeyboard

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        SmartKeyboard.shared.isEnabled = true
    }
}
```

### UIKit (`AppDelegate.swift`)
```swift
import UIKit
import SmartKeyboard

func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
) -> Bool {
    SmartKeyboard.shared.isEnabled = true
    return true
}
```

## Configuration

```swift
// Extra spacing between the active field and the top of the keyboard (default: 12 pt)
SmartKeyboard.shared.keyboardDistanceFromTextField = 12

// Attach an automatic Previous / Next / Done toolbar when inputAccessoryView is nil
SmartKeyboard.shared.enableAutoToolbar = true
SmartKeyboard.shared.toolbarTintColor = .systemBlue
SmartKeyboard.shared.toolbarDoneButtonTitle = "Done"
SmartKeyboard.shared.autoManageReturnKeyType = true

// Dismiss keyboard when tapping outside text inputs (default: true)
SmartKeyboard.shared.resignOnTouchOutside = true
SmartKeyboard.shared.shouldResignOnTouch = { touchedView in
    !(touchedView is UIButton)
}

// Opt specific view controllers out of automatic shifting or toolbars
SmartKeyboard.shared.disabledViewControllerTypes = [MyCustomViewController.self]
SmartKeyboard.shared.disabledToolbarViewControllerTypes = [MyCustomViewController.self]

// Read or observe the current visible keyboard height (in points)
let keyboardHeight = SmartKeyboard.shared.currentKeyboardHeight
SmartKeyboard.shared.onKeyboardWillShow = { height in print("Shown:", height) }
SmartKeyboard.shared.onKeyboardWillHide = { print("Hidden") }
SmartKeyboard.shared.onKeyboardHeightDidChange = { height in print("Height:", height) }
```

### Per-View & SwiftUI Modifiers

```swift
// SwiftUI
VStack {
    TextField("Name", text: $name)
        .smartKeyboardDistance(24)

    TextField("Notes", text: $notes)
        .smartKeyboardDisabled()
}
.onKeyboardHeightChange { height in
    print("Keyboard height:", height)
}

// UIKit per-view overrides & fixed-header container shifting
textField.smartKeyboardDistanceFromTextField = 20
textField.smartKeyboardDisabled = true
textField.smartKeyboardToolbarEnabled = false
contentContainerView.isSmartKeyboardShiftContainer = true
```

## How It Works

1. Reads the keyboard's `height` and top edge (`kbFrame.minY`) in window coordinates.
2. Reads the active `UITextField` or `UITextView` bottom edge (`fieldFrame.maxY`) in window coordinates.
3. Calculates the exact upward shift: `max(0, (unshiftedFieldMaxY + padding) - kbFrame.minY)`.
4. Animates in sync with the keyboard's system curve and duration, and resets cleanly on dismiss.

## License

MIT
