import UIKit
import SwiftUI

private struct Globe: UIViewRepresentable {
    weak var controller: UIInputViewController?
    var autoFill = false
    var compact = false
    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type:.system)
        if autoFill {
            var style = UIButton.Configuration.plain()
            // This control lives in a fixed-height keyboard strip. Otherwise
            // UIKit's scaled symbol can grow beyond the input view's bounds.
            style.image = UIImage(systemName:"key.fill")
            style.preferredSymbolConfigurationForImage = .init(pointSize:19,weight:.regular)
            style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var title = attributes
                title.font = UIFontMetrics(forTextStyle:.body).scaledFont(
                    for:.systemFont(ofSize:17),maximumPointSize:26)
                return title
            }
            style.imagePadding = 8
            style.titleLineBreakMode = .byTruncatingTail
            button.configuration = style
            button.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
            button.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
            button.accessibilityLabel = "Switch for AutoFill"
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.accessibilityHint = "Tap for the next keyboard or hold to choose Apple’s keyboard."
        } else {
            button.setImage(UIImage(systemName:"globe"),for:.normal)
            button.accessibilityLabel = "Switch keyboard"
        }
        button.tintColor = .label
        button.addTarget(controller,action:#selector(UIInputViewController.handleInputModeList(from:with:)),for:.allTouchEvents)
        return button
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:UIButton,context:Context) -> CGSize? {
        guard autoFill, let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width:width,height:44)
    }
    func updateUIView(_ uiView: UIButton, context: Context) {
        guard autoFill, var style = uiView.configuration else { return }
        let title = compact ? nil : "Switch for AutoFill"
        if style.title != title || (compact && style.contentInsets.leading != 0) {
            style.title = title
            style.contentInsets = .init(top:0,leading:compact ? 0 : 8,bottom:0,trailing:compact ? 0 : 8)
            uiView.configuration = style
        }
    }
}

// Give the entire grid one UIKit target, including the blank margins.
// Never take a touch from the suggestions, bottom row or system controls.
private final class KeyboardInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible:Bool { true }
    weak var gridSurface: UIView?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01, bounds.contains(point),
              let surface = gridSurface, surface.window === window,
              surface.isDescendant(of:self), !surface.isHidden, surface.isUserInteractionEnabled
        else { return super.hitTest(point,with:event) }

        let local = surface.convert(point,from:self)
        // Leave the expand handle to SwiftUI on the unused side only.
        if (surface as? GridTouchFiltering)?.narrow == true && !surface.bounds.contains(local) {
            return super.hitTest(point,with:event)
        }
        if surface.bounds.minY <= local.y && local.y < surface.bounds.maxY {
            // Use the input view's full width even if the hosting view has
            // horizontal safe-area insets. Contacts applies the user's cutoff.
            return surface.hitTest(local,with:event) ?? surface
        }
        return super.hitTest(point,with:event)
    }
}

// Observe touch-down without claiming the gesture or waiting for SwiftUI to
// render a changed key. This also covers two-thumb rollover and control keys.
private final class KeyPressObserver: UIGestureRecognizer {
    var intensity: CGFloat?
    weak var practicePlayback:PracticePlayback?
    private var lastPosition: CGPoint?
    private var impact: UIImpactFeedbackGenerator?
    private var selection: UISelectionFeedbackGenerator?

    func attach(to surface: UIView) {
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedTouchTypes = [NSNumber(value:UITouch.TouchType.direct.rawValue)]
        surface.addGestureRecognizer(self)
        impact = UIImpactFeedbackGenerator(style:.light,view:surface)
        selection = UISelectionFeedbackGenerator(view:surface)
    }

    func prepare() {
        lastPosition = nil
        if intensity != nil { impact?.prepare(); selection?.prepare() }
    }

    func pulse() {
        guard let intensity else { return }
        pulse(intensity)
    }

    func pulse(_ intensity:CGFloat) {
        if let lastPosition { impact?.impactOccurred(intensity:intensity,at:lastPosition) }
        else { impact?.impactOccurred(intensity:intensity) }
        impact?.prepare()
    }

    func select() {
        guard intensity != nil else { return }
        selection?.selectionChanged()
        selection?.prepare()
    }

    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent) {
        practicePlayback?.cancel()
        // The bottom row has separate SwiftUI gestures. Finish a preceding
        // grid contact before Space or Return can commit out of order.
        if let surface = (view as? KeyboardInputView)?.gridSurface,
           let grid = surface as? GridTouchFiltering,
           let next = touches.filter({ touch in
               guard let target = touch.view, !target.isDescendant(of:surface), target !== surface else { return false }
               return touch.location(in:surface).y >= surface.bounds.maxY
           }).min(by:{ $0.timestamp < $1.timestamp }) {
            grid.finish(at:next.timestamp,rollover:true)
        }
        guard intensity != nil, let view else { return }
        for touch in touches {
            // A letter's UIControl forwards to the same grid that decides
            // whether a contact at the edge counts as a key.
            let grid = (touch.view as? GridTouchFiltering) ?? (touch.view?.superview as? GridTouchFiltering)
            guard grid?.accepts(touch) != false else { continue }
            lastPosition = touch.location(in:view)
            pulse()
        }
    }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent) {
        if numberOfTouches <= touches.count { state = .failed }
    }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent) { state = .failed }
    override func canPrevent(_ other:UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other:UIGestureRecognizer) -> Bool { false }
}

// UIKit can create a new controller for every appearance in one process.
// Initialize the bundled indexes once on Typing's worker. The shared base
// never receives settings, user vocabulary, document text or tap history.
private enum KeyboardModel {
    private static let base: Predictor? = {
        guard let url = Bundle.main.url(forResource:"model",withExtension:"tsv"),
              let data = try? String(contentsOf:url,encoding:.utf8) else { return nil }
        return Predictor(data,directory:url.deletingLastPathComponent())
    }()

    static func session() -> Predictor? { base.map(Predictor.init(base:)) }
}

final class KeyboardController: UIInputViewController {
    private let typing = Typing(loadModel:KeyboardModel.session)
    private var settingsReader = Preferences.SessionReader()
    private let presses = KeyPressObserver(target:nil,action:nil)
    private var host: UIHostingController<Board>?
    private var document: UUID?
    private var pasteDocument:UUID?
    private var pasteAccess = false
    private var pasteWatcher:Task<Void,Never>?
    private var pasteWindow:PasteWindow?
    private var pasteRequest:UUID?
    private var pasteExpiry:Task<Void,Never>?
    private static let pasteKey = "ducking.recentPasteWindow"
    private var codeBoxes = CodeBoxSequence()
    private var playback:PracticePlayback?
    private var replayObservation:PracticeField.Observation?
    private var practice:PracticeField? {
        didSet {
            guard practice != oldValue else { return }
            oldValue?.report(visible:false)
            playback?.cancel()
            replayObservation = nil
            playback = practice.map { PracticePlayback(field:$0) }
            presses.practicePlayback = playback
            host?.rootView.practicePlayback = playback
            if let practice {
                replayObservation = PracticeField.Observation(replay:practice) { [weak self] in
                    guard let self, self.active, self.practice == practice,
                          self.typing.field == .normal, !self.typing.protectedInput,
                          self.typing.preferences.swipeSensitivity != .off,
                          !self.textDocumentProxy.hasText else { return }
                    self.playback?.id = UUID()
                }
                practice.report(visible:true)
            }
        }
    }
    private var vocabularyTask: Task<Void,Never>?
    private var active = false
    private var height: NSLayoutConstraint?
    private var boardHeight: NSLayoutConstraint?
    override func loadView() {
        // Let UIKit composite its keyboard material with the host surface.
        inputView = KeyboardInputView(frame:.zero,inputViewStyle:.keyboard)
    }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        [.left,.right]
    }
    private var keyboardHeight: CGFloat {
        SuggestionBar.keyboardHeight(compact:traitCollection.verticalSizeClass == .compact, width:view.bounds.width)
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        // UIKit owns the mic below the keyboard on supported devices.
        // Advertising a custom dictation key would suppress that control.
        hasDictationKey = false
        NotificationCenter.default.addObserver(self,selector:#selector(pasteboardChanged),
                                                name:UIPasteboard.changedNotification,object:nil)
        typing.finishPaste = { [weak self] offer,value in
            guard let self, self.typing.recentPaste == offer else { return }
            let allowed = self.pasteIsCurrent
            self.dismissPaste()
            if allowed, let value { self.typing.insertVerbatim(value) }
        }
        typing.deferSwipeSpace = true
        typing.context = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.selectedText?.isEmpty != false else { return nil }
            return proxy.documentContextBeforeInput.map { String($0.suffix(96)) } ?? ""
        }
        typing.localSelection = { [weak self] in
            guard let self, let document = self.document else { return nil }
            let proxy = self.textDocumentProxy
            let getter = #selector(getter: UITextDocumentProxy.documentIdentifier)
            guard proxy.isSecureTextEntry != true, (proxy.textContentType ?? nil) != .oneTimeCode,
                  (proxy.perform(getter)?.takeUnretainedValue() as? UUID) == document else { return nil }
            return proxy.selectedText
        }
        typing.selectionContext = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.isSecureTextEntry != true,
                  (proxy.textContentType ?? nil) != .oneTimeCode else { return nil }
            return (String((proxy.documentContextBeforeInput ?? "").suffix(96)),
                    String((proxy.documentContextAfterInput ?? "").prefix(32)))
        }
        typing.readSelection = { [weak self] in
            guard let self, self.hasFullAccess else { return nil }
            return self.typing.localSelection()
        }
        typing.sentenceDocumentIsCurrent = { [weak self] in
            guard let self, self.active, let document = self.document else { return false }
            let proxy = self.textDocumentProxy
            let getter = #selector(getter: UITextDocumentProxy.documentIdentifier)
            guard proxy.isSecureTextEntry != true,
                  (proxy.perform(getter)?.takeUnretainedValue() as? UUID) == document,
                  proxy.selectedText?.isEmpty != false,
                  proxy.documentContextAfterInput?.isEmpty != false else { return false }
            // Restrict implicit previews to ordinary prose. A selected
            // passage still has its own explicit editing path.
            if let kind = proxy.textContentType ?? nil {
                guard kind.rawValue == self.practice?.identifier else { return false }
            }
            switch proxy.keyboardType {
            case nil: return true
            case .default, .asciiCapable, .twitter: return true
            default: return false
            }
        }
        typing.hostHasText = { [weak self] in self?.textDocumentProxy.hasText ?? false }
        typing.startsNamePart = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.isSecureTextEntry != true,
                  proxy.selectedText?.isEmpty != false else { return false }
            // The engine only needs a boundary, never the name on the card.
            return Capitalization.words.shifts(after:proxy.documentContextBeforeInput.map {
                String($0.suffix(1))
            } ?? "")
        }
        typing.emptyCodeField = { [weak self] in
            guard let self, let document = self.document, !self.codeBoxes.isContinuation else { return false }
            let proxy = self.textDocumentProxy
            let getter = #selector(getter: UITextDocumentProxy.documentIdentifier)
            return (proxy.textContentType ?? nil) == .oneTimeCode && proxy.isSecureTextEntry != true &&
                !proxy.hasText && proxy.selectedText?.isEmpty != false &&
                (proxy.perform(getter)?.takeUnretainedValue() as? UUID) == document
        }
        typing.afterCursor = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.selectedText?.isEmpty != false,
                  let suffix = proxy.documentContextAfterInput else { return "" }
            return String(suffix.prefix(32))
        }
        typing.canReplace = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.selectedText?.isEmpty != false else { return false }
            guard let next = proxy.documentContextAfterInput?.first else { return true }
            return Typing.endsWord(next)
        }
        typing.useSystemSpelling()
        typing.insert = { [weak self] text in
            guard let self else { return }
            dismissPaste()
            let proxy = textDocumentProxy
            if typing.oneTimeCode, let document, text.utf8.count == 1,
               let key = text.first, key.isLetter || key.isNumber, !proxy.hasText {
                codeBoxes.typedOne(in:document,now:ProcessInfo.processInfo.systemUptime)
            }
            proxy.insertText(text)
        }
        typing.move = { [weak self] in
            self?.dismissPaste()
            self?.textDocumentProxy.adjustTextPosition(byCharacterOffset:$0)
        }
        typing.erase = { [weak self] in
            guard let self else { return }
            dismissPaste()
            if typing.oneTimeCode { codeBoxes.deleting() }
            textDocumentProxy.deleteBackward()
        }
        // UIKit checks visibility and the system Keyboard Feedback setting.
        typing.playClick = { UIDevice.current.playInputClick() }
        typing.cursorFeedback = { [weak self] strength in self?.presses.pulse(strength) }
        typing.deleteFeedback = { [weak self] in self?.presses.pulse() }
        presses.attach(to:view)
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        let size = view.heightAnchor.constraint(equalToConstant:keyboardHeight)
        size.priority = UILayoutPriority(999)
        height = size
        size.isActive = true
    }

    // Construct the extension board with its real capabilities. Keep its
    // SwiftUI identity when the host shows the same keyboard again.
    private func configureBoard() {
        let switchKey = needsInputModeSwitchKey
        let paste = pasteAccess
        if let host, (host.rootView.switcher != nil) == switchKey, host.rootView.allowPaste == paste { return }
        let board = Board(typing:typing,
            switcher:switchKey ? AnyView(Globe(controller:self)) : nil,
            selectionFeedback:{ [weak self] in self?.presses.select() },systemBackdrop:true,
            allowPaste:paste,autoFillSwitch:{ [weak self] compact in
                AnyView(Globe(controller:self,autoFill:true,compact:compact))
            },
            practicePlayback:playback,registerGrid:{ [weak self] surface in
                (self?.inputView as? KeyboardInputView)?.gridSurface = surface
            })
        if let host {
            host.rootView = board
            return
        }
        let child = UIHostingController(rootView:board)
        child.safeAreaRegions = []
        host = child
        addChild(child)
        child.view.backgroundColor = .clear
        child.view.translatesAutoresizingMaskIntoConstraints = false
        // UIKit can first give the extension the height of the screen,
        // then the bare rows, then the rows plus the suggestion strip.
        // Keep the bottom row fixed and reveal the strip above the keys.
        let h = keyboardHeight
        child.view.frame = CGRect(x:0,y:view.bounds.height-h,width:view.bounds.width,height:h)
        let fixed = child.view.heightAnchor.constraint(equalToConstant:h)
        boardHeight = fixed
        view.addSubview(child.view)
        child.didMove(toParent:self)
        NSLayoutConstraint.activate([child.view.leadingAnchor.constraint(equalTo:view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            fixed,
            child.view.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        prepareHeight()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        typing.beginSession(settingsReader.load())
        active = true
        pasteAccess = hasFullAccess
        presses.intensity = typing.preferences.keyImpact
        presses.prepare()
        update(starting:true)
        configureBoard()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        active = false
        pasteAccess = false
        stopPasteSession()
        codeBoxes = .init()
        practice = nil
        updateVocabulary()
        typing.endSession()
    }
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        prepareHeight()
    }
    private func prepareHeight() {
        guard let height, view.bounds.width > 0 else { return }
        let next = keyboardHeight
        if height.constant != next { height.constant = next }
        if let boardHeight, boardHeight.constant != next { boardHeight.constant = next }
    }
    override func textDidChange(_ textInput: UITextInput?) { update() }
    override func selectionDidChange(_ textInput: UITextInput?) { update() }
    private static let cardNames:Set<UITextContentType> = [
        .creditCardName, .creditCardGivenName, .creditCardMiddleName, .creditCardFamilyName
    ]
    private static let nameTypes:Set<UITextContentType> = [
        .name, .namePrefix, .givenName, .middleName, .familyName, .nameSuffix, .nickname, .organizationName
    ]

    private func update(starting:Bool = false) {
        let proxy = textDocumentProxy
        let field: Field
        let kind = proxy.textContentType ?? nil
        let purpose:Typing.AutoFillPurpose
        if proxy.isSecureTextEntry == true {
            purpose = .login
        } else {
            switch kind {
            case .oneTimeCode: purpose = .code
            case .username: purpose = proxy.keyboardType == .emailAddress ? .emailLogin : .login
            case .password, .newPassword: purpose = .login
            case .telephoneNumber: purpose = .phone
            case _ where kind.map(Self.cardNames.contains) == true: purpose = .payment
            case .creditCardNumber, .creditCardSecurityCode, .creditCardExpiration,
                 .creditCardExpirationMonth, .creditCardExpirationYear, .creditCardType: purpose = .payment
            default: purpose = .none
            }
        }
        switch proxy.keyboardType {
        // Preserve the host's numeric pad for OTPs and card fields.
        // Number pads already disable prediction, review and clipboard.
        case .numberPad, .asciiCapableNumberPad: field = .number
        case .decimalPad: field = .decimal
        case .numbersAndPunctuation: field = .numbersAndPunctuation
        // Many forms supply only a content type. Keep separators and ABC
        // available for formatted phone numbers and combined expiry dates.
        case _ where purpose == .phone: field = .numbersAndPunctuation
        case _ where purpose == .payment:
            switch kind {
            case .creditCardNumber, .creditCardSecurityCode,
                 .creditCardExpirationMonth, .creditCardExpirationYear: field = .number
            case .creditCardExpiration: field = .numbersAndPunctuation
            case .creditCardType: field = .credential
            default: field = .name
            }
        case _ where purpose != .none: field = .credential
        case .emailAddress: field = .email
        case _ where kind == .emailAddress: field = .email
        case .URL: field = .url
        case _ where kind == .URL: field = .url
        case .namePhonePad: field = .name
        case _ where kind.map(Self.nameTypes.contains) == true: field = .name
        default: field = .normal
        }
        // During cold launch UIKit can send textDidChange before attaching
        // a document. Its nonnull UUID getter can then return nil and trap
        // in Swift's UUID bridge. Read the public getter once as nullable.
        let getter = #selector(getter: UITextDocumentProxy.documentIdentifier)
        let current = proxy.perform(getter)?.takeUnretainedValue() as? UUID
        if starting || document != current || practice != nil {
            let raw = active && current != nil && purpose == .none ? kind?.rawValue : nil
            if raw != practice?.identifier { practice = PracticeField(raw) }
        }
        let documentChanged = document != current
        // UIKit briefly detaches the old proxy between adjacent boxes.
        // A missing document cannot fill a code, but isn't a new form.
        if let current {
            if purpose != .code {
                codeBoxes = .init()
            } else if documentChanged {
                codeBoxes.entered(current,hasText:proxy.hasText,now:ProcessInfo.processInfo.systemUptime)
            } else {
                codeBoxes.updated(hasText:proxy.hasText,now:ProcessInfo.processInfo.systemUptime)
            }
        }
        if current == nil || documentChanged {
            document = current
            if !starting { typing.endSession() }
        }
        let layout:InputLayout
        switch proxy.keyboardType {
        case .webSearch: layout = .webSearch
        case .twitter: layout = .social
        default: layout = .standard
        }
        if typing.inputLayout != layout { typing.inputLayout = layout }
        let action:ReturnAction
        switch proxy.returnKeyType {
        case .go: action = .go
        case .search, .google, .yahoo: action = .search
        case .next: action = .next
        case .send: action = .send
        case .done: action = .done
        case .join: action = .join
        case .continue: action = .continue
        case .route: action = .route
        case .emergencyCall: action = .emergency
        default: action = .return
        }
        if typing.returnAction != action { typing.returnAction = action }
        typing.requiresText = proxy.enablesReturnKeyAutomatically == true
        let capitalization:Capitalization
        switch proxy.autocapitalizationType ?? .sentences {
        case .none: capitalization = .none
        case .words: capitalization = .words
        case .allCharacters: capitalization = .allCharacters
        default: capitalization = .sentences
        }
        typing.configureField(field,capitalization:capitalization,autoFill:purpose,
                              predictions:current != nil && proxy.autocorrectionType != .no,
                              starting:starting || documentChanged)
        typing.refresh(external:true)
        updatePasteSession()
        updateVocabulary()
    }

    private func updatePasteSession() {
        guard active, pasteAccess, let document, typing.preferences.suggestRecentPaste,
              typing.permitsTextTools, typing.field == .normal || typing.field == .url else {
            if pasteDocument != nil { stopPasteSession() }
            return
        }
        guard pasteDocument != document else { return }
        stopPasteSession()
        pasteDocument = document
        // iOS doesn't always post changedNotification across the process
        // boundary. Check only the generation while an eligible field is
        // visible. Don't put pasteboard IPC on the key or layout path.
        pasteWatcher = Task { [weak self] in
            guard !Task.isCancelled, self?.pasteDocument == document else { return }
            self?.pasteboardChanged()
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(1),tolerance:.milliseconds(200)) }
                catch { return }
                guard let self, self.pasteDocument == document else { return }
                if self.pasteWindow?.change != UIPasteboard.general.changeCount { self.pasteboardChanged() }
            }
        }
    }

    private func stopPasteSession() {
        pasteWatcher?.cancel()
        pasteWatcher = nil
        pasteDocument = nil
        clearPaste()
    }

    private func clearPaste() {
        pasteRequest = nil
        pasteExpiry?.cancel()
        pasteExpiry = nil
        if typing.recentPaste != nil { typing.recentPaste = nil }
    }

    private func dismissPaste() {
        guard pasteRequest != nil else { return }
        clearPaste()
        pasteWindow?.dismiss()
        savePasteWindow()
    }

    private func savePasteWindow() {
        guard let pasteWindow, let data = try? JSONEncoder().encode(pasteWindow) else { return }
        UserDefaults.standard.set(data,forKey:Self.pasteKey)
    }

    private var pasteIsCurrent:Bool {
        guard active, let pasteDocument, pasteDocument == document, hasFullAccess,
              typing.permitsTextTools, typing.preferences.suggestRecentPaste else { return false }
        let proxy = textDocumentProxy
        let getter = #selector(getter:UITextDocumentProxy.documentIdentifier)
        guard proxy.isSecureTextEntry != true, proxy.selectedText?.isEmpty != false,
              (proxy.perform(getter)?.takeUnretainedValue() as? UUID) == pasteDocument else { return false }
        if let type = proxy.textContentType ?? nil, type != .URL && type.rawValue != practice?.identifier { return false }
        return pasteWindow?.available(UIPasteboard.general.changeCount,now:Date()) == true
    }

    @objc private func pasteboardChanged() {
        guard active, pasteDocument != nil, hasFullAccess else { return }
        let board = UIPasteboard.general
        let change = board.changeCount
        if pasteWindow == nil, let data = UserDefaults.standard.data(forKey:Self.pasteKey) {
            pasteWindow = try? JSONDecoder().decode(PasteWindow.self,from:data)
        }
        if pasteWindow?.change == change && pasteRequest != nil { return }
        clearPaste()
        if pasteWindow?.change != change {
            pasteWindow = PasteWindow(change:change,now:Date())
            savePasteWindow()
        }
        guard pasteIsCurrent, board.numberOfItems == 1 else { return }
        let request = UUID()
        pasteRequest = request
        if board.hasImages {
            showPaste(.image,request:request)
        } else if board.hasURLs {
            showPaste(board.hasStrings ? .link : .urlOnly,request:request)
        } else if board.hasStrings {
            // The pattern result contains no URL or clipboard string.
            board.detectPatterns(for:[\.probableWebURL]) { [weak self] result in
                let link = (try? result.get().isEmpty) == false
                Task { @MainActor in self?.showPaste(link ? .link : .text,request:request) }
            }
        } else { clearPaste() }
    }

    private func showPaste(_ kind:RecentPaste.Kind,request:UUID) {
        guard request == pasteRequest, pasteIsCurrent, let pasteWindow else { return }
        if typing.field == .url && (kind == .image || kind == .text) { clearPaste(); return }
        typing.recentPaste = RecentPaste(kind:kind)
        let seconds = max(0,pasteWindow.deadline.timeIntervalSinceNow)
        pasteExpiry = Task { [weak self] in
            try? await Task.sleep(for:.seconds(seconds))
            if !Task.isCancelled, self?.pasteRequest == request { self?.clearPaste() }
        }
    }

    // A field change doesn't always cause another viewWillAppear. Only
    // request Apple's lexicon while this field can actually use it.
    private func updateVocabulary() {
        guard active, typing.predictions, typing.preferences.useAppleSuggestions else {
            if let task = vocabularyTask {
                task.cancel()
                vocabularyTask = nil
                typing.systemVocabulary = SystemVocabulary()
            }
            return
        }
        guard vocabularyTask == nil else { return }
        vocabularyTask = Task { [weak self] in
            guard !Task.isCancelled, let lexicon = await self?.requestSupplementaryLexicon(),
                  !Task.isCancelled else { return }
            let entries = lexicon.entries.map { ($0.userInput,$0.documentText) }
            let vocabulary = await Task.detached(priority:.utility) { SystemVocabulary(entries) }.value
            if !Task.isCancelled { self?.typing.systemVocabulary = vocabulary }
        }
    }
}
