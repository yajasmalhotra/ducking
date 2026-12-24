import UIKit
import SwiftUI

private struct Globe: UIViewRepresentable {
    weak var controller: UIInputViewController?
    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type:.system)
        button.setImage(UIImage(systemName:"globe"),for:.normal)
        button.tintColor = .label
        button.accessibilityLabel = "Switch keyboard"
        button.addTarget(controller,action:#selector(UIInputViewController.handleInputModeList(from:with:)),for:.allTouchEvents)
        return button
    }
    func updateUIView(_ uiView: UIButton, context: Context) {}
}

// Give the entire grid one UIKit target, including the blank margins.
// Never take a touch from the suggestions, bottom row or system controls.
private final class KeyboardInputView: UIInputView {
    weak var gridSurface: UIView?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01, bounds.contains(point),
              let surface = gridSurface, surface.window === window,
              surface.isDescendant(of:self), !surface.isHidden, surface.isUserInteractionEnabled
        else { return super.hitTest(point,with:event) }

        let local = surface.convert(point,from:self)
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

final class KeyboardController: UIInputViewController {
    private let typing = Typing(url:Bundle.main.url(forResource:"model",withExtension:"tsv"))
    private let presses = KeyPressObserver(target:nil,action:nil)
    private var host: UIHostingController<Board>?
    private var document: UUID?
    private var vocabularyTask: Task<Void,Never>?
    private var height: NSLayoutConstraint?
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
        typing.deferSwipeSpace = true
        typing.context = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.selectedText?.isEmpty != false else { return nil }
            return proxy.documentContextBeforeInput.map { String($0.suffix(96)) } ?? ""
        }
        typing.afterCursor = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.selectedText?.isEmpty != false,
                  let suffix = proxy.documentContextAfterInput else { return "" }
            return String(suffix.prefix(32))
        }
        typing.canReplace = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.selectedText?.isEmpty != false else { return false }
            guard let next = proxy.documentContextAfterInput?.first else { return true }
            return next.isWhitespace || ".,!?:;)".contains(next)
        }
        let checker = UITextChecker()
        typing.systemRecognizes = { word in
            UITextChecker.hasLearnedWord(word) || checker.rangeOfMisspelledWord(in:word,range:NSRange(location:0,length:word.utf16.count),
                startingAt:0,wrap:false,language:"en_US").location == NSNotFound
        }
        typing.insert = { [weak self] in self?.textDocumentProxy.insertText($0) }
        typing.move = { [weak self] in self?.textDocumentProxy.adjustTextPosition(byCharacterOffset:$0) }
        typing.erase = { [weak self] in self?.textDocumentProxy.deleteBackward() }
        typing.deleteFeedback = { [weak self] in self?.presses.pulse() }
        let child = UIHostingController(rootView:Board(typing:typing))
        child.safeAreaRegions = []
        host = child
        addChild(child)
        child.view.backgroundColor = .clear
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        child.didMove(toParent:self)
        presses.attach(to:view)
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        let size = view.heightAnchor.constraint(equalToConstant:keyboardHeight)
        size.priority = UILayoutPriority(999)
        height = size
        NSLayoutConstraint.activate([size,child.view.leadingAnchor.constraint(equalTo:view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            child.view.topAnchor.constraint(equalTo:view.topAnchor),
            child.view.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        typing.symbols = false
        typing.apply(.load())
        vocabularyTask?.cancel()
        vocabularyTask = typing.preferences.useAppleSuggestions ? Task { [weak self] in
            guard let lexicon = await self?.requestSupplementaryLexicon(), !Task.isCancelled else { return }
            let entries = lexicon.entries.map { ($0.userInput,$0.documentText) }
            let vocabulary = await Task.detached(priority:.utility) { SystemVocabulary(entries) }.value
            if !Task.isCancelled { self?.typing.systemVocabulary = vocabulary }
        } : nil
        presses.intensity = typing.preferences.keyImpact
        presses.prepare()
        host?.rootView = Board(typing:typing,
            switcher:needsInputModeSwitchKey ? AnyView(Globe(controller:self)) : nil,
            selectionFeedback:{ [weak self] in self?.presses.select() },systemBackdrop:true,
            allowPaste:hasFullAccess,nextKeyboard:{ [weak self] in self?.advanceToNextInputMode() },
            registerGrid:{ [weak self] surface in
                (self?.inputView as? KeyboardInputView)?.gridSurface = surface
            })
        update()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        vocabularyTask?.cancel()
        vocabularyTask = nil
        typing.systemVocabulary = SystemVocabulary()
        typing.endSession()
    }
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        height?.constant = keyboardHeight
    }
    override func textDidChange(_ textInput: UITextInput?) { update() }
    override func selectionDidChange(_ textInput: UITextInput?) { update() }
    private func update() {
        let proxy = textDocumentProxy
        let field: Field
        let kind = proxy.textContentType ?? nil
        let sensitive = proxy.isSecureTextEntry == true || kind == .username || kind == .password ||
            kind == .newPassword || kind == .oneTimeCode || kind == .creditCardNumber ||
            kind == .creditCardSecurityCode
        switch proxy.keyboardType {
        // Preserve the host's numeric pad for OTPs and card fields.
        // Number pads already disable prediction, review and clipboard.
        case .numberPad, .asciiCapableNumberPad: field = .number
        case .decimalPad: field = .decimal
        case _ where sensitive: field = .credential
        case .emailAddress: field = .email
        case .URL: field = .url
        default: field = .normal
        }
        // During cold launch UIKit can send textDidChange before attaching
        // a document. Its nonnull UUID getter can then return nil and trap
        // in Swift's UUID bridge. Read the public getter once as nullable.
        let getter = #selector(getter: UITextDocumentProxy.documentIdentifier)
        let current = proxy.perform(getter)?.takeUnretainedValue() as? UUID
        if current == nil || document != current || typing.field != field {
            document = current
            typing.endSession()
            typing.symbols = false
            typing.field = field
        }
        let label: String
        switch proxy.returnKeyType {
        case .go: label = "go"
        case .search, .google, .yahoo: label = "search"
        case .next: label = "next"
        case .send: label = "send"
        case .done: label = "done"
        case .join: label = "join"
        case .continue: label = "continue"
        default: label = "return"
        }
        if typing.returnLabel != label { typing.returnLabel = label }
        let literal = field.literal
        typing.capitalize = !literal && proxy.autocapitalizationType != UITextAutocapitalizationType.none
        typing.predictions = current != nil && !literal && proxy.autocorrectionType != .no
        typing.refresh(external:true)
    }
}
