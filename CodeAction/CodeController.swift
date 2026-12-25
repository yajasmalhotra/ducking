import SwiftUI
import UniformTypeIdentifiers

// Only the controller ever holds the code. Nothing is written until the
// user explicitly confirms a masked preview in the system action sheet.
final class CodeController:UIViewController {
    private enum Step:Equatable {
        case loading, confirm(VerificationCode.Preview,fromLine:Bool), invalid, expired, changed, unavailable
    }
    private final class Model:ObservableObject {
        @Published var step = Step.loading
    }
    private let model = Model()
    private var selected:VerificationCode?
    private var previous:UUID?
    private var load:Progress?
    private var expiry:Task<Void,Never>?
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self,selector:#selector(hostBackgrounded),
            name:.NSExtensionHostDidEnterBackground,object:nil)
        let host = UIHostingController(rootView:Confirmation(model:model,accept:{ [weak self] in
            self?.accept()
        },cancel:{ [weak self] in self?.finish(false) }))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent:self)
        preferredContentSize = CGSize(width:420,height:420)

        guard let items = extensionContext?.inputItems, items.count == 1,
              let item = items.first as? NSExtensionItem,
              let attachments = item.attachments, attachments.count == 1,
              let provider = attachments.first,
              !provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
              provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
        else { model.step = .invalid; return }
        load = provider.loadDataRepresentation(forTypeIdentifier:UTType.plainText.identifier) { [weak self] data,_ in
            let selection = data.flatMap(SharedCodeSelection.init)
            Task { @MainActor in self?.present(selection) }
        }
    }

    // Cancel an unfinished review when its source leaves the screen.
    // finish also invalidates any callback from an in-flight text provider.
    @objc private func hostBackgrounded() { finish(false) }

    private func present(_ selection:SharedCodeSelection?) {
        guard !finished else { return }
        load = nil
        guard let selection else { model.step = .invalid; return }
        selected = selection.code
        previous = CodeHandoff.preview()?.id
        let preview = selection.code.preview
        model.step = .confirm(preview,fromLine:selection.fromLine)
        expiry = Task { [weak self] in
            await preview.waitForExpiry()
            guard !Task.isCancelled else { return }
            self?.expire()
        }
    }

    private func expire() {
        selected = nil
        model.step = .expired
    }

    private func accept() {
        guard !finished, let selected, selected.valid(at:Date()) else { expire(); return }
        do {
            try CodeHandoff.offer(selected.value,destination:.reviewed(previous))
            finish(true)
        } catch CodeHandoff.Failure.changed {
            expiry?.cancel()
            self.selected = nil
            model.step = .changed
        } catch {
            expiry?.cancel()
            self.selected = nil
            model.step = .unavailable
        }
    }

    private func finish(_ confirmed:Bool) {
        guard !finished else { return }
        finished = true
        expiry?.cancel()
        load?.cancel()
        selected = nil
        if confirmed {
            extensionContext?.completeRequest(returningItems:nil)
        } else {
            extensionContext?.cancelRequest(withError:CocoaError(.userCancelled))
        }
    }

    private struct Confirmation:View {
        @ObservedObject var model:Model
        let accept:()->Void
        let cancel:()->Void
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body:some View {
            NavigationStack {
                ScrollView {
                    VStack(spacing:16) {
                        switch model.step {
                        case .loading: ProgressView("Checking selection…")
                        case .confirm(let preview,let fromLine):
                            Image(systemName:"key.fill").font(.system(size:38)).foregroundStyle(.tint)
                                .transition(reduceMotion ? .identity : .scale(scale:0.86).combined(with:.opacity))
                                .accessibilityHidden(true)
                            VStack(spacing:6) {
                                if fromLine {
                                    Text("From your selection")
                                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                                }
                                Text("Code "+preview.masked).font(.largeTitle.bold().monospacedDigit())
                                    .accessibilityLabel("Code ending in "+preview.ending)
                                HStack(spacing:4) {
                                    Text("Confirm within")
                                    CodeCountdown(interval:preview.interval)
                                }
                                .font(.subheadline).foregroundStyle(.secondary)
                                .accessibilityElement(children:.combine)
                                .accessibilityIdentifier("ducking.reviewDeadline")
                            }
                            Text(preview.insertionHint)
                            Button(action:accept) {
                                Text("Offer for 60 seconds").frame(maxWidth:.infinity,minHeight:32)
                            }
                            .accessibilityIdentifier("ducking.confirmOffer")
                            .buttonStyle(.glassProminent).controlSize(.large)
                            Text(fromLine ? "Check the last two characters. Only the code will be offered, replacing any previous offer." : "Only use this code on a site you trust. This replaces any previous offer.")
                                .font(.footnote).foregroundStyle(.secondary)
                        case .invalid:
                            message("Select just the code","Share 4–8 digits or 6–8 letters and digits together. Leave out links and the rest of the message.")
                        case .expired:
                            message("Selection expired","Select the code again to start a new offer.")
                        case .changed:
                            message("Pending code changed","Check the current offer in Ducking before sharing again.")
                        case .unavailable:
                            message("Couldn’t offer this code","Unlock your iPhone and try again.")
                        }
                    }
                    .multilineTextAlignment(.center).padding(24).frame(maxWidth:460)
                    .frame(maxWidth:.infinity)
                    .animation(reduceMotion ? nil : .smooth(duration:0.24),value:model.step)
                }
                .defaultScrollAnchor(UnitPoint(x:0.5,y:0.35),for:.alignment)
                .navigationTitle("Ducking").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {
                        Button("Cancel",systemImage:"xmark",action:cancel)
                            .accessibilityIdentifier("ducking.cancelOffer")
                    }
                }
            }
        }
        private func message(_ title:String,_ detail:String) -> some View {
            ContentUnavailableView {
                Label(title,systemImage:"text.viewfinder")
            } description: { Text(detail) }
        }
    }
}
