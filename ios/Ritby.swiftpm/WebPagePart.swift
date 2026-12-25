import SwiftUI
import UIKit
import WebKit

/// The web view itself. `WebPage` decides what is in it.
struct WebPagePart: UIViewRepresentable {
    let page: WebPage
    /// What was changed just before the page was closed may still be on its way to the web, so it gets this much more.
    static let leaving = Duration.seconds(3)

    func makeUIView(context: Context) -> WKWebView { page.view }

    func updateUIView(_ view: WKWebView, context: Context) {
        page.textSize = context.environment.dynamicTypeSize
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: ()) {
        Task {
            try? await Task.sleep(for: leaving)
            view.stopLoading()
        }
    }
}

/// A page of the web for as long as it is open in the app. It brings the login along, takes away the web's own menu, and tells when
/// the web has gone on to something that is not shown here.
@Observable
final class WebPage: NSObject {
    enum Step: Equatable {
        case opens, isOpen
        case failed(title: String, words: String)
    }

    private(set) var step = Step.opens
    private(set) var title: String
    /// The page has a row at the top with a way out that saves first, as the drawing tool has. Then the app shows none.
    private(set) var hasOwnBar = false
    /// One of the pages that the first one leads to.
    private(set) var isFurtherIn = false
    private(set) var isDone = false
    /// Something that went wrong while the page stays as it is.
    var trouble: String?

    /// What the drawing tool has below the plan on a phone.
    static let toolsHeight = 146.0

    @ObservationIgnored var textSize = DynamicTypeSize.large { didSet { fit() } }
    @ObservationIgnored private let place: WebPlace
    @ObservationIgnored private let access: WebAccess
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var patience: Task<Void, Never>?
    @ObservationIgnored private var askedForLogin = Date.distantPast
    @ObservationIgnored private var files: [ObjectIdentifier: URL] = [:]
    /// Made when it is shown, and not each time SwiftUI makes the page around it anew.
    @ObservationIgnored private(set) lazy var view = makeView()

    init(_ place: WebPlace, access: WebAccess) {
        (self.place, self.access) = (place, access)
        title = place.title
    }

    // MARK: - Opening

    /// Only once: the page also comes back into sight after the camera, and what was written on it is to be there.
    func begin() async {
        if view.url == nil, step == .opens { await open() }
    }

    func open() async {
        patience?.cancel()
        withAnimation(Motion.says) { step = .opens }
        do {
            try await bringLogin()
        } catch {
            return fail(error)
        }
        view.load(URLRequest(url: access.page(place.path), timeoutInterval: 20))
        // A page that has come only in part says nothing of it.
        giveUp(after: 30)
    }

    /// While the page is open, now and then: what it was lent does not last long.
    func keepLogin() async {
        if step == .isOpen { try? await bringLogin() }
    }

    private func bringLogin() async throws {
        let cookies = try await access.cookies()
        for cookie in cookies { await view.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) }
    }

    func goBack() {
        if view.canGoBack { view.goBack() } else { view.load(URLRequest(url: access.page(place.path))) }
    }

    /// With larger text on the phone the page is made for a narrower one, and so everything on it is larger. Asked for again whenever
    /// something has come: each page that is loaded is told anew, and the view has neither a size nor a place yet the first time.
    private func fit() {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(textSize))
        let wanted = UIFontMetrics(forTextStyle: .body).scaledValue(for: 100, compatibleWith: traits) / 100
        let width = view.bounds.width
        // The web's pages are made for nothing narrower than 320.
        let narrow = wanted > 1 && width > 320 ? max(320, width / wanted) : 0
        view.evaluateJavaScript("fit(\(Int(narrow)))", in: nil, in: .defaultClient)
        // The bar has to know what is scrolled under it, or it stays clear with the page's words behind its own.
        var next: UIResponder? = view
        while let responder = next, !(responder is UIViewController) { next = responder.next }
        (next as? UIViewController)?.setContentScrollView(view.scrollView, for: .top)
    }

    // MARK: - What the page says

    fileprivate func hear(_ news: [String: Bool]) {
        let hasOwnBar = news["hasOwnBar"] == true
        if self.hasOwnBar != hasOwnBar {
            self.hasOwnBar = hasOwnBar
            view.allowsBackForwardNavigationGestures = !hasOwnBar
        }
        fit()
        if news["isReady"] == true { show() }
    }

    private func show() {
        guard step == .opens else { return }
        patience?.cancel()
        withAnimation(Motion.says) { step = .isOpen }
    }

    private func fail(_ error: any Error) {
        let isNoContact = error is URLError || (error as? WebAppError).map { if case .network = $0 { true } else { false } } == true
        fail(isNoContact ? "Ingen kontakt" : Self.notOpened, isNoContact ? "Kontrollera nätet och försök igen." : error.words)
    }

    private func fail(_ title: String, _ words: String) {
        patience?.cancel()
        view.stopLoading()
        hasOwnBar = false
        withAnimation(Motion.says) { step = .failed(title: title, words: words) }
    }

    private static let notOpened = "Sidan gick inte att öppna"

    /// The page has not said that it is ready. If something can be read on it, it is shown all the same.
    private func giveUp(after seconds: Double) {
        patience?.cancel()
        patience = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, step == .opens else { return }
            let isReadable = try? await view.evaluateJavaScript("!document.querySelector('[data-view][role=status]') && document.body.innerText.trim() !== ''") as? Bool
            guard !Task.isCancelled, step == .opens else { return }
            if isReadable == true { show() } else { fail(URLError(.timedOut)) }
        }
    }

    // MARK: - Where it is

    /// The web's pages follow each other without anything being loaded, so the address itself is watched.
    private func hasMoved() {
        guard let url = view.url, isOurs(url), !isDone else { return }
        let path = url.path()
        if path == "/login" { return meetLogin() }
        guard place.leads(to: path) else { return finish() }
        isFurtherIn = path != place.home
    }

    private func isOurs(_ url: URL) -> Bool {
        let home = access.page("/")
        return url.scheme == home.scheme && url.host() == home.host() && url.port == home.port
    }

    private func finish() {
        isDone = true
        withAnimation(Motion.says) { step = .opens }
        view.stopLoading()
    }

    /// The web no longer takes what it was lent. It is asked for anew once, and not again and again.
    private func meetLogin() {
        view.stopLoading()
        guard askedForLogin.timeIntervalSinceNow < -60 else { return fail(Self.notOpened, "Logga ut under Konto och logga in igen.") }
        askedForLogin = .now
        withAnimation(Motion.says) { (step, hasOwnBar) = (.opens, false) }
        Task {
            // Finds out whether the cookie still counts, and gets another when it does not.
            _ = try? await access.ask { try await $0.creditsLeft() }
            await open()
        }
    }

    // MARK: - The view

    private func makeView() -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.applicationNameForUserAgent = "RitbyApp/\(AboutPhone.appVersion)"
        // In a world of its own, so that the page and this cannot disturb each other.
        settings.userContentController.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        settings.userContentController.add(Ear(page: self), contentWorld: .defaultClient, name: "ritby")
        let view = WKWebView(frame: .zero, configuration: settings)
        view.navigationDelegate = self
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.indicatorStyle = .white
        // The web's sheets are white, and so are the bar's words.
        if #available(iOS 26, *) { view.scrollView.topEdgeEffect.style = .hard }
        view.allowsLinkPreview = false
        view.allowsBackForwardNavigationGestures = true
        view.overrideUserInterfaceStyle = .dark
        #if DEBUG
        view.isInspectable = true
        #endif
        watches = [
            view.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.hasMoved() } },
            view.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.name() } },
        ]
        return view
    }

    /// "Er mall · Ritby" is what the web calls it.
    private func name() {
        if case .draw = place { return }
        guard let name = view.title?.components(separatedBy: " · ").first, !name.isEmpty, name != "Ritby", view.url.map(isOurs) == true else { return }
        title = name
    }

    /// Says to the web's pages that somebody is signed in, takes away what the app has itself (the menu, the way back, the headings that
    /// stand in the bar) and what may not be shown in an app (prices and orders), and tells when there is something to look at.
    private static let script = """
    (() => {
      try {
        localStorage.setItem("sm_planritning_auth", "true");
        localStorage.setItem("sm_planritning_auth_role", "user");
      } catch {}
      const look = new CSSStyleSheet();
      look.replaceSync(`
        html, body { background: transparent !important; -webkit-tap-highlight-color: transparent; -webkit-touch-callout: none; }
        [data-view] { --gap: 0px !important; --scene-radius: 0px !important; min-height: 0 !important; background: none !important; }
        [data-view] > header { display: none !important; }
        [data-view] > div:last-of-type { padding: 0 !important; }
        [data-view="page"] > div:last-of-type > div { min-height: 0 !important; padding: 0 0 32px !important; background: none !important; }
        [data-view="tool"] > div:last-of-type section { background: none !important; }
        [data-view="page"] h1, [data-view="page"] a:has(+ h1), nav[aria-label="Inställningar"] { display: none !important; }
        [data-view="page"] header:has(h1):not(:has(p)) { display: none !important; }
        a:is([href*="/abonnemang"], [href*="/inloggning"], [href^="/priser"], [href="/skannare"]) { display: none !important; }
        input, textarea, select { font-size: max(16px, 1em) !important; }
      `);
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, look];
      let told = "", wait = 0, narrow = 0, own = "";
      // A tool needs all the room there is, and what is drawn in it is made larger with two fingers.
      const widen = () => {
        const isNarrow = narrow > 0 && document.querySelector('[data-view="page"]') !== null;
        for (const size of document.querySelectorAll("meta[name=viewport]")) {
          own ||= size.content;
          const wanted = isNarrow ? `width=${narrow}` : own;
          if (size.content !== wanted) size.content = wanted;
        }
      };
      window.fit = (width) => { narrow = width; widen(); };
      const isReady = (frame) => {
        if (location.pathname === "/verktyg") return frame.querySelector("section canvas, section [role=alert]") !== null;
        if (frame.dataset.view === "tool") return frame.querySelector("section svg") !== null;
        const words = frame.querySelector("main")?.innerText.trim() ?? "";
        return words !== "" && words !== frame.querySelector("main [role=status]")?.innerText.trim();
      };
      const tell = () => {
        wait = 0;
        widen();
        const frame = document.querySelector("[data-view]:not([role=status])");
        const news = { isReady: frame !== null && isReady(frame), hasOwnBar: false };
        news.hasOwnBar = news.isReady && frame.dataset.view === "tool" && frame.querySelector("section header button") !== null;
        if (told === JSON.stringify(news)) return;
        told = JSON.stringify(news);
        window.webkit.messageHandlers.ritby.postMessage(news);
      };
      new MutationObserver(() => { wait ||= setTimeout(tell, 40); }).observe(document, { childList: true, subtree: true });
    })();
    """
}

/// Hears what the script tells. The web view keeps whoever it tells, and would never let go of the page itself.
private final class Ear: NSObject, WKScriptMessageHandler {
    private weak var page: WebPage?

    init(page: WebPage) { self.page = page }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let news = message.body as? [String: Bool] { page?.hear(news) }
    }
}

extension WebPage: WKNavigationDelegate {
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .download }
        guard let url = action.request.url, let scheme = url.scheme else { return .cancel }
        let isWeb = ["http", "https"].contains(scheme)
        if !isWeb, ["blob", "data", "about"].contains(scheme) { return .allow }
        if action.targetFrame?.isMainFrame == false { return .allow }
        // A letter to write, a number to call, or a page that wants a window of its own.
        if !isWeb || action.targetFrame == nil || (!isOurs(url) && action.navigationType == .linkActivated) {
            await UIApplication.shared.open(url)
            return .cancel
        }
        // A Wi-Fi that wants to be signed in to sends one on to a page of its own.
        guard isOurs(url) else {
            fail(URLError(.notConnectedToInternet))
            return .cancel
        }
        if url.path() == "/login" {
            meetLogin()
            return .cancel
        }
        guard place.leads(to: url.path()) else {
            finish()
            return .cancel
        }
        return .allow
    }

    func webView(_ view: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if !response.canShowMIMEType { return .download }
        guard response.isForMainFrame, let status = (response.response as? HTTPURLResponse)?.statusCode, status >= 400 else { return .allow }
        fail(Self.notOpened, "Webben svarar inte som den ska. Försök igen om en stund.")
        return .cancel
    }

    func webView(_ view: WKWebView, didCommit navigation: WKNavigation?) { fit() }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation?) {
        if step == .opens, !isDone { giveUp(after: 6) }
    }

    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) { hear(error) }
    func webView(_ view: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) { hear(error) }

    private func hear(_ error: any Error) {
        // What was stopped here has been said already.
        guard let error = error as? URLError, error.code != .cancelled, step == .opens, !isDone else { return }
        fail(error)
    }

    /// The phone needed the memory for something else.
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { Task { await open() } }

    func webView(_ view: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ view: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
}

/// What is fetched goes on to the phone's own share sheet, where it is sent, printed or saved among the files.
extension WebPage: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let folder = URL.temporaryDirectory.appending(path: "hamtat-\(UUID())")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: suggestedFilename)
        files[ObjectIdentifier(download)] = file
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = files.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.completionWithItemsHandler = { activity, isFinished, _, _ in
            // One that was only looked at leads back to the sheet, which still wants the file.
            if isFinished || activity == nil { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        }
        var top = view.window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(sheet, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        files.removeValue(forKey: ObjectIdentifier(download))
        trouble = "Filen kunde inte hämtas. Försök igen."
    }
}
