import SwiftUI

// A separate app with a normal iOS text field. No Ducking imports, group
// entitlements, custom input views or programmatic text injection.
@main struct KeyboardHost: App {
    @State private var text = ""
    @State private var keyboardShown = false
    @State private var selection: TextSelection?
    private let observeInsertion = ProcessInfo.processInfo.arguments.contains("--observe-insertion")

    // Set only the cursor, never the text. This keeps insertion tests
    // independent of UIKit word snapping and edit-menu hit targets.
    private var atFirstSpace: Bool {
        guard let selection, case .selection(let range) = selection.indices, range.isEmpty,
              let space = text.firstIndex(of:" ") else { return false }
        return range.lowerBound == space || range.lowerBound == text.index(after:space)
    }
    @FocusState private var focused: Bool

    var body: some Scene {
        WindowGroup {
            VStack(alignment:.leading,spacing:20) {
                Text("Keyboard test").font(.title.bold())
                Group {
                    if observeInsertion { TextField("Write here",text:$text,selection:$selection) }
                    else { TextField("Write here",text:$text) }
                }
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("sample")
                .focused($focused)
                Button("Clear") {
                    text = ""
                    focused = true
                }
                if keyboardShown {
                    Text("Keyboard visible").accessibilityIdentifier("keyboardShown")
                }
                if observeInsertion {
                    Button("Move to first space") {
                        guard let space = text.firstIndex(of:" ") else { return }
                        selection = TextSelection(insertionPoint:space)
                    }
                    if atFirstSpace {
                        Text("Cursor at first space").accessibilityIdentifier("insertionBoundary")
                    }
                }
                Spacer()
            }
            .padding()
            .onAppear { focused = true }
            .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardDidShowNotification)) { event in
                let frame = event.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                keyboardShown = (frame?.height ?? 0) > 250
            }
            .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardDidHideNotification)) { _ in
                keyboardShown = false
            }
        }
    }
}
