import SwiftUI
import UIKit

/// Share extension (docs/sharing.md "iOS"): runs in the sheet above the app one shares from,
/// picks the chat, sends itself and closes. It cannot open the main app (iOS does not allow
/// it). Swiping down closes before sending (nothing is sent) and is blocked while sending.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        model.intent = extensionContext?.intent
        model.finish = { [weak self] sent in
            guard let ctx = self?.extensionContext else { return }
            if sent {
                ctx.completeRequest(returningItems: nil)
            } else {
                ctx.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
            }
        }
        model.onLockChange = { [weak self] locked in
            self?.isModalInPresentation = locked
        }
        let host = UIHostingController(rootView: ShareRoot(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        model.start()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Swiped away before sending: nothing was queued; the copies go.
        if !model.locked { ShareModel.clearFolders() }
    }
}
