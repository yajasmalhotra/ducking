import SwiftUI
#if targetEnvironment(simulator)
import WebKit
#endif

// A separate app with a normal iOS text field. No Ducking imports, group
// entitlements, custom input views or programmatic text injection.
@main struct KeyboardHost: App {
    @State private var text = ""
    @State private var keyboardShown = false
    @State private var measuredHeight = ""
    @State private var selection: TextSelection?
    private let observeInsertion = ProcessInfo.processInfo.arguments.contains("--observe-insertion")
    private let delayedFocus = ProcessInfo.processInfo.arguments.contains("--measure-presentation") &&
        ProcessInfo.processInfo.arguments.contains("--delayed-focus")

    // Set only the cursor, never the text. This keeps insertion tests
    // independent of UIKit word snapping and edit-menu hit targets.
    private var atFirstSpace: Bool {
        guard let selection, case .selection(let range) = selection.indices, range.isEmpty,
              let space = text.firstIndex(of:" ") else { return false }
        return range.lowerBound == space || range.lowerBound == text.index(after:space)
    }
    @FocusState private var focused: Bool
    private let scenario = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--field=") }
    @State private var submitted = false

    private var action:SubmitLabel {
        switch scenario {
        case "--field=send": return .send
        case "--field=go", "--field=url": return .go
        case "--field=done": return .done
        case "--field=email", "--field=next": return .next
        case "--field=continue": return .continue
        case "--field=join": return .join
        default: return .search
        }
    }

    private var layout:UIKeyboardType {
        switch scenario {
        case "--field=code", "--field=digits": return .numberPad
        case "--field=decimal": return .decimalPad
        case "--field=punctuation", "--field=punctuationcode": return .numbersAndPunctuation
        case "--field=email": return .emailAddress
        case "--field=url": return .URL
        case "--field=web": return .webSearch
        default: return .default
        }
    }

    private var content:UITextContentType? {
        switch scenario {
        case "--field=name": return .name
        case "--field=code", "--field=textcode", "--field=uppercode", "--field=punctuationcode": return .oneTimeCode
        default: return nil
        }
    }

    private var capitalization:TextInputAutocapitalization {
        switch scenario {
        case "--field=words": return .words
        case "--field=upper", "--field=uppercode": return .characters
        case "--field=lower": return .never
        default: return .sentences
        }
    }

    var body: some Scene {
        WindowGroup {
            VStack(alignment:.leading,spacing:20) {
                Text("Keyboard test").font(.title.bold())
                if scenario == "--field=signin" || scenario == "--field=account" {
                    SignInFields(hasPassword:scenario == "--field=signin")
                } else if scenario == "--field=checkout" {
                    CheckoutFields()
                } else if scenario == "--field=split" || scenario == "--field=markedBoxes" {
                    CodeBoxes(markAll:scenario == "--field=markedBoxes")
                } else if scenario == "--field=webcode" || scenario == "--field=webBoxes" {
                    #if targetEnvironment(simulator)
                    WebCodeForm(markAll:scenario == "--field=webBoxes")
                    #endif
                } else {
                    sample
                }
                #if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--recent-paste") {
                    RecentPasteSamples()
                }
                #endif
                if keyboardShown {
                    Text("Keyboard visible").accessibilityIdentifier("keyboardShown")
                }
                if ProcessInfo.processInfo.arguments.contains("--measure-switching") {
                    Button("End editing") { focused = false }
                    Button("Measure height") {
                        // Read the host's guide only at settled checkpoints.
                        guard let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                            .flatMap(\.windows).first(where:\.isKeyWindow)?.rootViewController?.view else { return }
                        measuredHeight = String(Int(root.keyboardLayoutGuide.layoutFrame.height.rounded()))
                    }
                    .accessibilityIdentifier("measureHeight")
                    .accessibilityValue(measuredHeight)
                }
                Spacer()
            }
            .padding()
            .onAppear {
                focused = !delayedFocus && scenario != "--field=signin" && scenario != "--field=webcode" &&
                    !ProcessInfo.processInfo.arguments.contains("--share-sample") &&
                    !ProcessInfo.processInfo.arguments.contains("--wait-for-code")
            }
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--measure-presentation"),
                      let probe = PresentationProbe(application:.shared) else { return }
                defer { probe.finish() }
                do {
                    // Separate app launch work from a first focus in a running host.
                    if delayedFocus { try await Task.sleep(for:.seconds(1)) }
                    probe.mark("focus")
                    if delayedFocus { focused = true }
                    try await Task.sleep(for:.milliseconds(1400))
                    for _ in 0..<2 {
                        focused = false
                        try await Task.sleep(for:.milliseconds(550))
                        probe.mark("focus")
                        focused = true
                        try await Task.sleep(for:.milliseconds(950))
                    }
                } catch { return }
            }
            .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardDidShowNotification)) { event in
                let frame = event.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                keyboardShown = (frame?.height ?? 0) > 250
            }
            .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardDidHideNotification)) { _ in
                keyboardShown = false
            }
        }
    }

    @ViewBuilder private var sample:some View {
        Group {
            if scenario == "--field=code" {
                TextField("Write here",text:$text,selection:$selection)
                    .keyboardType(layout)
                    .textContentType(content)
                    .submitLabel(action)
                    .onSubmit { submitted = true }
            } else if scenario != nil {
                TextField("Write here",text:$text)
                    .keyboardType(layout)
                    .textContentType(content)
                    .textInputAutocapitalization(capitalization)
                    .submitLabel(action)
                    .onSubmit { submitted = true }
            } else if observeInsertion { TextField("Write here",text:$text,selection:$selection) }
            else { TextField("Write here",text:$text) }
        }
        .textFieldStyle(.roundedBorder)
        .accessibilityIdentifier("sample")
        .focused($focused)
        Button("Clear") {
            text = ""
            focused = true
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--paste-samples") {
            HStack {
                ForEach(["Bare","SMS","Mail","Two","Trip"],id:\.self) { title in
                    Button(title) {
                        let sample:String = switch title {
                        case "Trip": "Booking ID: AB01234. Arrive on January 14, 2027."
                        case "Bare": "007 341"
                        case "SMS": "Use 001 521 to sign in to Example.\nDon't share it."
                        case "Mail": "Enter this code to verify your email address:\r\n\r\n  00rT6B\r\nValid for 10 minutes.\r\nIf you didn’t request this code, you can safely ignore this email."
                        default: "Verification code: 123456 or 654321"
                        }
                        UIPasteboard.general.setItems([["public.utf8-plain-text":sample]],
                            options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(60)])
                    }.frame(minWidth:60,minHeight:44)
                }
            }.buttonStyle(.borderless)
        } else if ProcessInfo.processInfo.arguments.contains("--share-prompt") {
            ShareLink("Share sign-in prompt",item:"Use the following code to sign in to Example Mail:\n\n00xT7Q\nIf you didn't request this, ignore this email.")
                .accessibilityIdentifier("shareSample")
        } else if ProcessInfo.processInfo.arguments.contains("--share-wrapped") {
            ShareLink("Share email excerpt",item:"Your sign-in code is:\r\n\r\n  00rT6B")
                .accessibilityIdentifier("shareSample")
        } else if ProcessInfo.processInfo.arguments.contains("--share-mail") {
            ShareLink("Share subject",item:"Your Example verification code is: 00rT6B.")
                .accessibilityIdentifier("shareSample")
        } else if ProcessInfo.processInfo.arguments.contains("--share-expiry") {
            ShareLink("Share one-time password",item:"Your one-time password for Example Mail is 00aB07. It expires in 5 minutes. Never share this code.")
                .accessibilityIdentifier("shareSample")
        } else if (scenario == "--field=textcode" || scenario == "--field=punctuationcode") &&
            ProcessInfo.processInfo.arguments.contains("--share-sample") {
            ShareLink("Share sample",item:"09rB3z").accessibilityIdentifier("shareSample")
        }
        #endif
        if scenario == "--field=code" {
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--share-sample") {
                if ProcessInfo.processInfo.arguments.contains("--select-digits") {
                    SampleMessage().frame(height:100)
                } else if ProcessInfo.processInfo.arguments.contains("--share-sms") {
                    ShareLink("Share line",item:"001 521 is your sign-in code. Don't share it.")
                        .accessibilityIdentifier("shareSample")
                } else if ProcessInfo.processInfo.arguments.contains("--share-two") {
                    ShareLink("Share two",item:"Your verification code is 001521 or 006391")
                        .accessibilityIdentifier("shareSample")
                } else {
                    ShareLink("Share sample",item:"007 341").accessibilityIdentifier("shareSample")
                    ShareLink("Share message",item:"Your code is 903814").accessibilityIdentifier("shareMessage")
                }
            }
            #endif
            Button("Move to start") { selection = TextSelection(insertionPoint:text.startIndex) }
            if let selection, case .selection(let range) = selection.indices,
               !text.isEmpty, range.isEmpty, range.lowerBound == text.startIndex {
                Text("At start").accessibilityIdentifier("startOfCode")
            }
        }
        if submitted { Text("Submitted").accessibilityIdentifier("submitted") }
        if observeInsertion {
            Button("Move to first space") {
                guard let space = text.firstIndex(of:" ") else { return }
                selection = TextSelection(insertionPoint:space)
            }
            if atFirstSpace {
                Text("Cursor at first space").accessibilityIdentifier("insertionBoundary")
            }
        }
    }
}

#if targetEnvironment(simulator)
// Exercise UIKit's real Select → Share workflow on a single word inside
// a message. The app has no access to Ducking's internal code storage.
private struct SampleMessage:UIViewRepresentable {
    func makeUIView(context:Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isScrollEnabled = false
        view.text = "Your sign-in code is\n005612\nDo not forward this message."
        view.font = .systemFont(ofSize:18)
        view.textAlignment = .center
        view.accessibilityIdentifier = "sampleMessage"
        return view
    }
    func updateUIView(_ view:UITextView,context:Context) {}
}
#endif

// Some forms mark just the first field, others mark every digit as a code.
// Like a paste-aware sign-in screen, the host distributes one whole insertion
// or advances focus after a single manual digit. No access to Ducking.
private struct CodeBoxes:View {
    let markAll:Bool
    @State private var boxes = Array(repeating:"",count:6)
    @FocusState private var focused:Int?

    private func value(_ index:Int) -> Binding<String> {
        Binding(get:{ boxes[index] },set:{ input in
            // UIKit can write the unchanged value back when focus moves.
            guard input != boxes[index] else { return }
            if index == 0 && input.count == boxes.count && boxes.allSatisfy({ $0.isEmpty }) {
                boxes = input.map { String($0) }
                focused = boxes.count - 1
            } else {
                boxes[index] = String(input.prefix(1))
                if input.count == 1 && index+1 < boxes.count { focused = index+1 }
            }
        })
    }

    var body:some View {
        HStack {
            ForEach(boxes.indices,id:\.self) { index in
                TextField("",text:value(index))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .textContentType(markAll || index == 0 ? .oneTimeCode : nil)
                    .keyboardType(.numberPad)
                    .focused($focused,equals:index)
                    .accessibilityIdentifier("box-\(index)")
            }
        }
        .onAppear { focused = 0 }
        if markAll {
            Button("Clear boxes") {
                boxes = Array(repeating:"",count:6)
                focused = 0
            }
        }
    }
}

// Content types alone, without an explicit keyboardType, are common in forms.
private struct CheckoutFields:View {
    private enum Step:String,CaseIterable {
        case phone, holder, number, expiration, security, notes, verification
        var content:UITextContentType? {
            switch self {
            case .phone: .telephoneNumber
            case .holder: .creditCardName
            case .number: .creditCardNumber
            case .expiration: .creditCardExpiration
            case .security: .creditCardSecurityCode
            case .notes: nil
            case .verification: .oneTimeCode
            }
        }
    }
    @State private var values = [Step:String]()
    @FocusState private var focus:Step?
    var body:some View {
        ForEach(Step.allCases,id:\.self) { step in
            TextField(step.rawValue.capitalized,text:Binding(get:{ values[step] ?? "" },set:{ values[step] = $0 }))
                .textContentType(step.content)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(step.rawValue)
                .focused($focus,equals:step)
        }
        .onAppear { focus = .phone }
    }
}

#if targetEnvironment(simulator)
private struct RecentPasteSamples:View {
    private func copy(_ item:[String:Any]) {
        UIPasteboard.general.setItems([item],options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(60)])
    }

    var body:some View {
        HStack {
            Button("Copy URL") {
                let link = "https://example.org/A%20B?q=12#part"
                copy(["public.url":URL(string:link)!,"public.utf8-plain-text":link])
            }
            Button("Copy link") { copy(["public.utf8-plain-text":"https://example.org/Case?a=b&c=d"]) }
            Button("Copy text") { copy(["public.utf8-plain-text":"teh  iOS!"]) }
            Button("Copy PNG") {
                let bounds = CGRect(x:0,y:0,width:32,height:64)
                let png = UIGraphicsImageRenderer(size:bounds.size).pngData { context in
                    UIColor.systemBlue.setFill()
                    context.fill(bounds)
                }
                copy(["public.png":png])
            }
        }.buttonStyle(.borderless)
    }
}
#endif

// Keep focus changes within one host process, as on a multipage sign-in
// form. The secure field is only focused to check the system handoff.
private struct SignInFields:View {
    let hasPassword:Bool
    @State private var account = ""
    @State private var pass = ""
    @State private var member = ""
    @State private var verification = ""
    @State private var note = ""
    @FocusState private var focus:Step?
    private enum Step { case account, password, member, code, note }
    var body:some View {
        Group {
            TextField("Email username",text:$account)
                .textContentType(.username).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .submitLabel(.next).focused($focus,equals:.account)
                .onSubmit { focus = hasPassword ? .password : .member }
                .accessibilityIdentifier("account")
            if hasPassword {
                SecureField("Password",text:$pass)
                    .textContentType(.password).focused($focus,equals:.password)
                    .accessibilityIdentifier("password")
            }
            TextField("Member ID",text:$member)
                .textContentType(.username).keyboardType(.numberPad)
                .submitLabel(.next).focused($focus,equals:.member)
                .onSubmit { focus = .code }
                .accessibilityIdentifier("member")
            TextField("Verification code",text:$verification)
                .textContentType(.oneTimeCode).keyboardType(.numberPad)
                .submitLabel(.done).focused($focus,equals:.code)
                .onSubmit { focus = .note }
                .accessibilityIdentifier("verification")
            TextField("Note",text:$note)
                .focused($focus,equals:.note)
                .accessibilityIdentifier("note")
        }
        .textFieldStyle(.roundedBorder)
        .onAppear { focus = .account }
    }
}

// Optional timing fixture. Follow an invisible marker pinned to UIKit's
// keyboard guide. This measures what moves in the host, never key content.
@MainActor private final class PresentationProbe: NSObject {
    private let start = CACurrentMediaTime()
    private let marker = UIView()
    private var link: CADisplayLink?
    private var rows = [String]()

    init?(application:UIApplication) {
        guard let root = application.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where:\.isKeyWindow)?.rootViewController?.view else { return nil }
        super.init()
        marker.isUserInteractionEnabled = false
        marker.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(marker)
        NSLayoutConstraint.activate([
            marker.topAnchor.constraint(equalTo:root.keyboardLayoutGuide.topAnchor),
            marker.leadingAnchor.constraint(equalTo:root.leadingAnchor),
            marker.widthAnchor.constraint(equalToConstant:1),
            marker.heightAnchor.constraint(equalToConstant:1)
        ])
        for name in [UIResponder.keyboardWillChangeFrameNotification,UIResponder.keyboardDidShowNotification] {
            NotificationCenter.default.addObserver(self,selector:#selector(event(_:)),name:name,object:nil)
        }
        let link = CADisplayLink(target:self,selector:#selector(sample))
        self.link = link
        link.add(to:.main,forMode:.common)
    }

    func mark(_ event:String, height:CGFloat = 0) {
        rows.append("\((CACurrentMediaTime()-start)*1000)\t\(event)\t\(height)")
    }
    @objc private func sample() {
        if let view = marker.superview, let layer = marker.layer.presentation() {
            mark("frame",height:view.bounds.height-layer.frame.minY)
        }
    }
    @objc private func event(_ note:Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        mark(note.name == UIResponder.keyboardDidShowNotification ? "shown" : "target",height:frame.height)
    }
    func finish() {
        link?.invalidate()
        NotificationCenter.default.removeObserver(self)
        marker.removeFromSuperview()
        try? rows.joined(separator:"\n").write(to:URL.cachesDirectory.appending(path:"presentation.tsv"),
                                              atomically:true,encoding:.utf8)
    }
}

#if targetEnvironment(simulator)
// A local page using real WebKit input traits. Only the page knows how
// to distribute a single insertion across its six visual boxes.
private struct WebCodeForm:UIViewRepresentable {
    let markAll:Bool
    func makeUIView(context:Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame:.zero, configuration:configuration)
        page.loadHTMLString("""
        <!doctype html>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; form-action 'none'">
        <style>
          input {font:18px system-ui; padding:8px; margin-bottom:10px; width:90%}
          div input {width:8%; text-align:center}
        </style>
        <input aria-label="Note" placeholder="Note">
        <input aria-label="Quantity" placeholder="Quantity" inputmode="numeric" autocomplete="off">
        <input aria-label="Numeric code" placeholder="Numeric code" inputmode="numeric" autocomplete="one-time-code">
        <input aria-label="Text code" placeholder="Text code" autocomplete="one-time-code" autocapitalize="characters">
        <div>
          <input aria-label="Digit 1" inputmode="numeric" autocomplete="one-time-code">
          <input aria-label="Digit 2" inputmode="numeric">
          <input aria-label="Digit 3" inputmode="numeric">
          <input aria-label="Digit 4" inputmode="numeric">
          <input aria-label="Digit 5" inputmode="numeric">
          <input aria-label="Digit 6" inputmode="numeric">
        </div>
        <script>
          const digits = document.querySelectorAll('div input');
          if (\(markAll)) {
            digits.forEach((box, index) => {
              box.autocomplete = 'one-time-code';
              box.addEventListener('input', () => {
                if (box.value.length === 1 && digits[index+1]) digits[index+1].focus();
              });
            });
          }
          digits[0].addEventListener('input', event => {
            const value = event.target.value;
            if (value.length !== digits.length) return;
            digits.forEach((box, index) => box.value = value[index]);
            digits[5].focus();
          });
        </script>
        """, baseURL:nil)
        return page
    }
    func updateUIView(_ page:WKWebView, context:Context) {}
}
#endif
