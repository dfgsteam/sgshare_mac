import AppKit
import SwiftUI

final class ShareExtensionViewController: NSViewController {
    private var hostingController: NSHostingController<ShareExtensionView>?
    private let model = ShareExtensionModel()

    override func loadView() {
        let rootView = ShareExtensionView(model: model)
        let hostingController = NSHostingController(rootView: rootView)
        self.hostingController = hostingController
        self.view = hostingController.view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.attach(extensionContext: extensionContext)
        Task {
            await model.loadInputItems()
            guard model.errorMessage == nil else { return }
            await model.openInMainApp()
        }
    }
}
