import SwiftUI

/// Drop-in stand-in for SwiftUI's `@State`.
/// In newer macOS SDKs `@State` is a macro whose plugin ships only with full Xcode, so a build with
/// just the Command Line Tools fails. Wrapping `SwiftUI.State` directly avoids the macro and behaves the same.
@propertyWrapper
struct ViewState<Value>: DynamicProperty {
    private var storage: SwiftUI.State<Value>

    init(wrappedValue: Value) { storage = SwiftUI.State<Value>(initialValue: wrappedValue) }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}
