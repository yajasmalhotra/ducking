import SwiftUI

// A separate app with a normal iOS text field. No Ducking imports, group
// entitlements, custom input views or programmatic text injection.
@main struct KeyboardHost: App {
    @State private var text = ""
    @State private var keyboardShown = false
    @FocusState private var focused: Bool

    var body: some Scene {
        WindowGroup {
            VStack(alignment:.leading,spacing:20) {
                Text("Keyboard test").font(.title.bold())
                TextField("Write here",text:$text)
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
