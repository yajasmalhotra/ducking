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

final class KeyboardController: UIInputViewController {
    private let typing = Typing(url:Bundle.main.url(forResource:"model",withExtension:"tsv"))
    private var host: UIHostingController<Board>?
    private var document: UUID?
    private var height: NSLayoutConstraint?
    override func loadView() {
        // Let UIKit composite its keyboard material with the host surface.
        inputView = UIInputView(frame:.zero,inputViewStyle:.keyboard)
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        // UIKit owns the mic below the keyboard on supported devices.
        // Advertising a custom dictation key would suppress that control.
        hasDictationKey = false
        typing.context = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.selectedText?.isEmpty != false else { return nil }
            return proxy.documentContextBeforeInput.map { String($0.suffix(96)) } ?? ""
        }
        typing.canReplace = { [weak self] in
            guard let proxy = self?.textDocumentProxy, proxy.selectedText?.isEmpty != false else { return false }
            guard let next = proxy.documentContextAfterInput?.first else { return true }
            return next.isWhitespace || ".,!?:;)".contains(next)
        }
        let checker = UITextChecker()
        typing.systemRecognizes = { word in
            checker.rangeOfMisspelledWord(in:word,range:NSRange(location:0,length:word.utf16.count),
                startingAt:0,wrap:false,language:"en_US").location == NSNotFound
        }
        typing.insert = { [weak self] in self?.textDocumentProxy.insertText($0) }
        typing.move = { [weak self] in self?.textDocumentProxy.adjustTextPosition(byCharacterOffset:$0) }
        typing.erase = { [weak self] in self?.textDocumentProxy.deleteBackward() }
        let child = UIHostingController(rootView:Board(typing:typing))
        host = child
        addChild(child)
        child.view.backgroundColor = .clear
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        child.didMove(toParent:self)
        let size = view.heightAnchor.constraint(equalToConstant:266)
        size.priority = UILayoutPriority(999)
        height = size
        NSLayoutConstraint.activate([size,child.view.leadingAnchor.constraint(equalTo:view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            child.view.topAnchor.constraint(equalTo:view.topAnchor),
            child.view.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        typing.symbols = false
        typing.apply(.load())
        host?.rootView = Board(typing:typing,switcher:needsInputModeSwitchKey ? AnyView(Globe(controller:self)) : nil)
        update()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        typing.endSession()
    }
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        height?.constant = traitCollection.verticalSizeClass == .compact ? 202 : 266
    }
    override func textDidChange(_ textInput: UITextInput?) { update() }
    override func selectionDidChange(_ textInput: UITextInput?) { update() }
    private func update() {
        let proxy = textDocumentProxy
        let field: Field
        switch proxy.keyboardType {
        case .emailAddress: field = .email
        case .URL: field = .url
        case .numberPad, .asciiCapableNumberPad: field = .number
        case .decimalPad: field = .decimal
        default: field = .normal
        }
        if document != proxy.documentIdentifier || typing.field != field {
            document = proxy.documentIdentifier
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
        typing.predictions = !literal && proxy.autocorrectionType != .no
        typing.refresh(external:true)
    }
}
