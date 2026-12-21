import SwiftUI
import UIKit

/// The share sheet's entry: Share, then WinLab, from Photos, Safari, Files or any app. It hosts ShareScreen with what
/// was shared and ends the request when the member sends or cancels.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let screen = ShareScreen(
            providers: items.flatMap { $0.attachments ?? [] },
            done: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) },
            cancel: { [weak self] in
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            },
            openApp: { [weak self] in self?.openApp() })
        let host = UIHostingController(rootView: screen)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    /// Signed out: the app signs in. An extension has no openURL of its own, so it asks the application up the
    /// responder chain to open winlab://, then closes.
    private func openApp() {
        var responder: UIResponder? = self
        while let next = responder {
            if let application = next as? UIApplication {
                application.open(URL(string: "winlab://")!)
                break
            }
            responder = next.next
        }
        extensionContext?.completeRequest(returningItems: nil)
    }
}
