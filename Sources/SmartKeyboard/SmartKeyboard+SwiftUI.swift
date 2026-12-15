#if canImport(UIKit) && canImport(SwiftUI)
import SwiftUI
import UIKit

@MainActor
internal final class SmartKeyboardScopeRegistry {
    static let shared = SmartKeyboardScopeRegistry()

    private struct WeakMarker {
        weak var view: SmartKeyboardScopeMarkerView?
    }

    private var markers: [WeakMarker] = []

    func register(_ view: SmartKeyboardScopeMarkerView) {
        prune()
        if !markers.contains(where: { $0.view === view }) {
            markers.append(WeakMarker(view: view))
        }
    }

    func unregister(_ view: SmartKeyboardScopeMarkerView) {
        markers.removeAll { $0.view == nil || $0.view === view }
    }

    func resolvedOverride(for field: UIView, in window: UIWindow) -> (disabled: Bool?, distance: CGFloat?) {
        prune()
        let fieldFrame = field.convert(field.bounds, to: window)
        let matching = markers
            .compactMap(\.view)
            .filter { marker in
                guard marker.window === window, !marker.isHidden, marker.alpha > 0.01 else {
                    return false
                }
                let markerFrame = marker.convert(marker.bounds, to: window)
                return markerFrame.width > 0 && markerFrame.height > 0 && markerFrame.intersects(fieldFrame)
            }
            .sorted { lhs, rhs in
                let lf = lhs.convert(lhs.bounds, to: window)
                let rf = rhs.convert(rhs.bounds, to: window)
                return (lf.width * lf.height) < (rf.width * rf.height)
            }

        var resolvedDisabled: Bool?
        var resolvedDistance: CGFloat?
        for marker in matching {
            if resolvedDisabled == nil, let disabled = marker.isSmartKeyboardDisabled {
                resolvedDisabled = disabled
            }
            if resolvedDistance == nil, let distance = marker.distanceOverride {
                resolvedDistance = distance
            }
            if resolvedDisabled != nil && resolvedDistance != nil {
                break
            }
        }
        return (resolvedDisabled, resolvedDistance)
    }

    private func prune() {
        markers.removeAll { $0.view == nil }
    }
}

internal final class SmartKeyboardScopeMarkerView: UIView {
    var isSmartKeyboardDisabled: Bool?
    var distanceOverride: CGFloat?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            SmartKeyboardScopeRegistry.shared.register(self)
        } else {
            SmartKeyboardScopeRegistry.shared.unregister(self)
        }
    }
}

private struct SmartKeyboardScopeRepresentable: UIViewRepresentable {
    var disabled: Bool?
    var distance: CGFloat?

    func makeUIView(context: Context) -> SmartKeyboardScopeMarkerView {
        let view = SmartKeyboardScopeMarkerView(frame: .zero)
        view.isSmartKeyboardDisabled = disabled
        view.distanceOverride = distance
        return view
    }

    func updateUIView(_ uiView: SmartKeyboardScopeMarkerView, context: Context) {
        uiView.isSmartKeyboardDisabled = disabled
        uiView.distanceOverride = distance
    }
}

@available(iOS 13.0, *)
public extension View {
    /// Disables (or re-enables) automatic `SmartKeyboard` layout adjustment for fields inside this view.
    func smartKeyboardDisabled(_ disabled: Bool = true) -> some View {
        background(SmartKeyboardScopeRepresentable(disabled: disabled, distance: nil))
    }

    /// Overrides `SmartKeyboard.shared.keyboardDistanceFromTextField` for fields inside this view.
    func smartKeyboardDistance(_ distance: CGFloat) -> some View {
        background(SmartKeyboardScopeRepresentable(disabled: nil, distance: distance))
    }

    /// Observes changes to `SmartKeyboard.shared.currentKeyboardHeight` in SwiftUI.
    func onKeyboardHeightChange(_ action: @escaping (CGFloat) -> Void) -> some View {
        onReceive(SmartKeyboard.shared.$currentKeyboardHeight, perform: action)
    }
}
#endif
