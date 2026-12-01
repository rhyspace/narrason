import AppIntents
import SwiftUI
import UIKit

@MainActor
final class ActionViewController: UIViewController, @preconcurrency UIDocumentInteractionControllerDelegate {
    private var didLoadInput = false
    private var receivedContent: SharedTextInput.Content?
    private var documentController: UIDocumentInteractionController?
    private var outgoingURL: URL?
    private var didSendDocument = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        preferredContentSize = CGSize(width: 420, height: 340)
        show(.loading)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didLoadInput else { return }
        didLoadInput = true
        loadSharedContent()
    }

    private func loadSharedContent() {
        show(.loading)
        Task {
            do {
                let content = try await SharedTextInput.readContent(from: extensionContext?.inputItems ?? [])
                receivedContent = content
                showReadyContent()
            } catch { show(.failed(error.localizedDescription)) }
        }
    }

    private func showReadyContent() {
        switch receivedContent {
        case .text(let text): show(.ready(text))
        case .file(let file): show(.file(file))
        case nil: break
        }
    }

    private func handOffToApp() {
        guard documentController == nil else { return }
        guard let receivedContent else { loadSharedContent(); return }
        show(.sending)
        do {
            let content: SharedNarrationDocument.Content
            switch receivedContent {
            case .text(let text): content = .text(text)
            case .file(let file): content = .file(data: file.data, filename: file.filename)
            }
            #if NARRASON_LISTEN_LATER_ACTION
            let action = SharedNarrationDocument.Action.listenLater
            #else
            let action = SharedNarrationDocument.Action.narrate
            #endif
            let document = try SharedNarrationDocument(action: action, content: content)
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NarrasonShare", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // Only transient, explicitly shared content is written here. A unique name
            // prevents one share from replacing another share that is still being sent.
            let url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(SharedNarrationDocument.pathExtension)
            try document.encoded().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            outgoingURL = url
            let controller = UIDocumentInteractionController(url: url)
            controller.uti = SharedNarrationDocument.typeIdentifier
            controller.name = "Narrason"
            controller.delegate = self
            documentController = controller
            didSendDocument = false
            guard controller.presentOpenInMenu(from: view.bounds, in: view, animated: true) else {
                discardOutgoingDocument()
                show(.failed("系统未找到 Narrason 文件接收入口，请更新主 App 后重试。"))
                return
            }
        } catch {
            discardOutgoingDocument()
            show(.failed(error.localizedDescription))
        }
    }

    func documentInteractionController(_ controller: UIDocumentInteractionController, willBeginSendingToApplication application: String?) {
        didSendDocument = true
    }

    func documentInteractionController(_ controller: UIDocumentInteractionController, didEndSendingToApplication application: String?) {
        // Open In has copied the document to the app; the extension no longer owns work.
        discardOutgoingDocument()
        extensionContext?.completeRequest(returningItems: nil)
    }

    func documentInteractionControllerDidDismissOpenInMenu(_ controller: UIDocumentInteractionController) {
        guard !didSendDocument else { return }
        discardOutgoingDocument()
        showReadyContent()
    }

    private func discardOutgoingDocument() {
        documentController = nil
        if let outgoingURL { try? FileManager.default.removeItem(at: outgoingURL) }
        outgoingURL = nil
    }

    private func show(_ state: ActionState) {
        for child in children {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        let host = UIHostingController(rootView: ActionContent(state: state, send: { [weak self] in
            self?.handOffToApp()
        }, close: { [weak self] in
            self?.discardOutgoingDocument()
            self?.extensionContext?.completeRequest(returningItems: nil)
        }))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }
}

private enum ActionState {
    case loading
    case ready(String)
    case file(IntentFile)
    case sending
    case failed(String)
}

private struct ActionContent: View {
    let state: ActionState
    let send: () -> Void
    let close: () -> Void

    #if NARRASON_LISTEN_LATER_ACTION
    private let title = "稍后读文件"
    private let icon = "NarrasonListenLater"
    private let buttonTitle = "打开 Narrason 并保存"
    #else
    private let title = "现在读文件"
    private let icon = "NarrasonNarrate"
    private let buttonTitle = "打开 Narrason 并朗读"
    #endif

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(icon).font(.system(size: 40)).foregroundStyle(.primary).accessibilityHidden(true)
                switch state {
                case .loading: ProgressView("正在接收内容…")
                case .sending: ProgressView("请选择 Narrason 接收内容…")
                case .ready(let text):
                    Text("\(text.count.formatted()) 字").foregroundStyle(.secondary)
                    sendButton
                case .file(let file):
                    Text(file.filename).lineLimit(2).foregroundStyle(.secondary)
                    Text("最多 10 MB · PDF 最多 50 页").font(.caption).foregroundStyle(.secondary)
                    sendButton
                case .failed(let message):
                    Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("重试", action: send).buttonStyle(.bordered)
                }
            }
            .padding(28)
            .frame(maxWidth: 420, maxHeight: .infinity)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭", action: close) } }
            .tint(Color(red: 103/255, green: 86/255, blue: 232/255))
        }
    }

    private var sendButton: some View {
        VStack(spacing: 10) {
            Button(action: send) {
                Label(buttonTitle, image: icon).frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent)
            Text("在系统打开菜单中选择 Narrason，接收后自动继续。")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}
