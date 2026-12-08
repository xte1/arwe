import SwiftUI
import UIKit
import WebKit

/// Owns one web view and forwards hand taps into the page.
@MainActor
final class WebModel: NSObject, WKUIDelegate {
    private var home: URL?

    private(set) lazy var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.uiDelegate = self
        return view
    }()

    func loadHome(_ address: String) {
        guard home == nil, let url = URL(string: address) else { return }
        home = url
        webView.load(URLRequest(url: url))
    }

    func goHome() {
        guard let home else { return }
        webView.load(URLRequest(url: home))
    }

    /// Opens an address, or searches the web when the text is not one.
    func open(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var url: URL?
        if trimmed.contains(".") && !trimmed.contains(" ") {
            url = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed)
        } else {
            var search = URLComponents(string: "https://www.google.com/search")
            search?.queryItems = [URLQueryItem(name: "q", value: trimmed)]
            url = search?.url
        }
        guard let url else { return }
        webView.load(URLRequest(url: url))
    }

    /// Clicks whatever the page shows at a screen point.
    func click(atScreenPoint point: CGPoint) {
        let local = webView.convert(point, from: nil)
        guard webView.bounds.contains(local) else { return }
        let script = """
        (() => {
          const view = window.visualViewport;
          const x = \(Double(local.x)) / view.scale + view.offsetLeft;
          const y = \(Double(local.y)) / view.scale + view.offsetTop;
          const element = document.elementFromPoint(x, y);
          if (!element) return;
          const field = element.closest('input, textarea, [contenteditable="true"]');
          if (field) field.focus();
          element.dispatchEvent(new MouseEvent('click', {bubbles: true, cancelable: true, clientX: x, clientY: y}));
        })();
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // There are no tabs, so open "new window" links in place.
        webView.load(navigationAction.request)
        return nil
    }
}

private struct WebContainer: UIViewRepresentable {
    let model: WebModel

    func makeUIView(context: Context) -> WKWebView {
        model.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct SpatialWebAppView: View {
    private let homeAddress: String
    private let showsAddressBar: Bool
    private let isActive: Bool

    @State private var model = WebModel()
    @State private var address = ""
    @FocusState private var isEditing: Bool

    private let shortcuts = [("Google", "google.com"),
                             ("Wikipedia", "wikipedia.org"),
                             ("Apple", "apple.com")]

    init(homeAddress: String, showsAddressBar: Bool, isActive: Bool) {
        self.homeAddress = homeAddress
        self.showsAddressBar = showsAddressBar
        self.isActive = isActive
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                button("chevron.left", label: "Back") { model.webView.goBack() }
                button("chevron.right", label: "Forward") { model.webView.goForward() }
                button("house.fill", label: "Home page") { model.goHome() }
                if showsAddressBar {
                    TextField("Search or address", text: $address)
                        .focused($isEditing)
                        .keyboardType(.webSearch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { model.open(address) }
                        .padding(8)
                        .background(.white.opacity(0.12), in: Capsule())
                        .handTap { isEditing = true }
                } else {
                    Spacer()
                }
                button("arrow.clockwise", label: "Reload") { model.webView.reload() }
            }

            // Shortcuts allow browsing by hand without typing.
            if showsAddressBar {
                HStack(spacing: 6) {
                    ForEach(shortcuts, id: \.1) { name, link in
                        Button {
                            model.open(link)
                        } label: {
                            Text(name)
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 30)
                                .background(.white.opacity(0.1), in: Capsule())
                        }
                        .handTap { model.open(link) }
                    }
                }
            }

            WebContainer(model: model)
                .handTarget(onTap: { point, _ in model.click(atScreenPoint: point) })
        }
        .padding(8)
        .onAppear { model.loadHome(homeAddress) }
        .onChange(of: isActive) { _, active in
            if !active {
                isEditing = false
                model.webView.pauseAllMediaPlayback(completionHandler: nil)
            }
        }
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(SpatialPressStyle())
        .accessibilityLabel(label)
        .handTap(action)
    }
}
