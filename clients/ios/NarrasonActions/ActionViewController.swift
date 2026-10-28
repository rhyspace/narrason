import AppIntents
import SwiftUI
import UIKit

@MainActor
final class ActionViewController: UIViewController {
    private var didLoadInput = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        preferredContentSize = CGSize(width: 420, height: 300)
        show(.loading)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didLoadInput else { return }
        didLoadInput = true
        Task {
            do {
                let content = try await SharedTextInput.readContent(from: extensionContext?.inputItems ?? [])
                switch content {
                case .text(let text): show(.ready(text))
                case .file(let file): show(.file(file))
                }
            } catch {
                show(.failed(error.localizedDescription))
            }
        }
    }

    private func show(_ state: ActionState) {
        for child in children {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        let host = UIHostingController(rootView: ActionContent(state: state) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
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
    case failed(String)
}

private struct ActionContent: View {
    let state: ActionState
    let close: () -> Void

    #if NARRASON_LISTEN_LATER_ACTION
    private let title = "稍后听"
    private let icon = "NarrasonListenLater"
    #else
    private let title = "朗读"
    private let icon = "NarrasonNarrate"
    #endif

    private func isWebLink(_ text: String) -> Bool {
        guard !text.contains(where: { $0.isWhitespace }), let url = URL(string: text) else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(icon).font(.system(size: 40)).foregroundStyle(Color(red: 103/255, green: 86/255, blue: 232/255))
                    .accessibilityHidden(true)
                switch state {
                case .loading:
                    ProgressView("正在接收内容…")
                case .ready(let text):
                    Text(isWebLink(text) ? "网页链接 · 将先提取正文" : "\(text.count.formatted()) 字").foregroundStyle(.secondary)
                    #if NARRASON_LISTEN_LATER_ACTION
                    Button(intent: SaveSharedTextForLaterIntent(text: text)) {
                        Label("保存到稍后听", image: icon).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    #else
                    Button(intent: NarrateSharedTextIntent(text: text)) {
                        Label("开始朗读", image: icon).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    #endif
                case .file(let file):
                    Text(file.filename).lineLimit(2).foregroundStyle(.secondary)
                    Text("最多 10 MB · PDF 最多 50 页").font(.caption).foregroundStyle(.secondary)
                    #if NARRASON_LISTEN_LATER_ACTION
                    Button(intent: SaveSharedFileForLaterIntent(file: file)) {
                        Label("提取并保存到稍后听", image: icon).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    #else
                    Button(intent: NarrateSharedFileIntent(file: file)) {
                        Label("提取并朗读", image: icon).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    #endif
                case .failed(let message):
                    Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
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
}

