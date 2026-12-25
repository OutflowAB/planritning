import SwiftUI
import WebKit

/// A page of the web that is shown in the app as it is. None of them has prices, see Apple's rules on purchases.
enum WebPlace: Identifiable, Hashable {
    /// The drawing tool. The plan has to have a `filePath`.
    case draw(Plan)
    case template
    case office
    case phones

    var id: String { path }

    var title: String {
        switch self {
        case .draw(let plan): plan.title
        case .template: "Er mall"
        case .office: "Kontoret"
        case .phones: "Telefoner"
        }
    }

    var path: String {
        switch self {
        case .draw(let plan):
            var address = URLComponents()
            address.path = "/verktyg"
            address.queryItems = [URLQueryItem(name: "imageId", value: "\(plan.id)"), URLQueryItem(name: "imagePath", value: plan.filePath)]
            return address.string ?? "/verktyg"
        case .template: return "/mall"
        case .office: return "/installningar/kontoret"
        case .phones: return "/installningar/telefoner"
        }
    }

    /// Everything the page leads to that may be shown here. Any other address means that the person is done with it.
    var home: String {
        switch self {
        case .draw: "/verktyg"
        case .template: "/mall"
        case .office, .phones: path
        }
    }

    /// The template and the office lead to each other.
    func leads(to path: String) -> Bool {
        let homes = if case .draw = self { [home] } else { [WebPlace.template, .office, .phones].map(\.home) }
        return homes.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
}

/// The web's own page, already signed in and without the web's own menu. It lies on the app's own ground, so that it looks like
/// the pages beside it.
struct WebPageView: View {
    let workspace: Workspace
    let place: WebPlace
    @State private var page: WebPage
    /// Only for whoever has to wait.
    @State private var isSlow = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(workspace: Workspace, place: WebPlace) {
        (self.workspace, self.place) = (workspace, place)
        _page = State(initialValue: WebPage(place, access: workspace.access))
    }

    var body: some View {
        Group {
            if case .draw(let plan) = place { tool(plan) } else { pages }
        }
        .tint(Color.ritbyInk)
        .preferredColorScheme(.dark)
        .task { await page.begin() }
        .task {
            // The login that the page has been lent is a short one.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await page.keepLogin()
            }
        }
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await page.keepLogin() } } }
        // The web has just answered, so the network is back.
        .onChange(of: workspace.sync.inStep) { if case .failed = page.step { open() } }
        .onChange(of: page.isDone) { if page.isDone { dismiss() } }
        .onChange(of: workspace.sync.login == nil) { _, isOut in if isOut { dismiss() } }
        .alert(page.trouble ?? "", isPresented: Binding { page.trouble != nil } set: { if !$0 { page.trouble = nil } }) { Button("OK") {} }
    }

    /// The template and the settings, under the app's own bar.
    private var pages: some View {
        NavigationStack {
            ZStack {
                web.ignoresSafeArea(edges: page.hasOwnBar ? [] : .all)
                if page.step == .opens {
                    ProgressView()
                        .controlSize(.large)
                        .tint(Color.ritbySoft)
                        .opacity(isSlow ? 1 : 0)
                        .accessibilityLabel("Öppnar \(place.title)")
                        .task {
                            try? await Task.sleep(for: .seconds(1))
                            withAnimation(Motion.says) { isSlow = true }
                        }
                }
                failure
            }
            .background { RitbyGround() }
            .navigationTitle(page.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if page.isFurtherIn {
                        Button("Tillbaka", systemImage: "chevron.left") { page.goBack() }
                    } else {
                        Button("Stäng", systemImage: "xmark") { dismiss() }
                    }
                }
            }
            // Where the template is drawn the page has a row of its own. One is enough.
            .toolbar(page.hasOwnBar ? .hidden : .visible, for: .navigationBar)
        }
    }

    /// The drawing tool takes the whole screen. Its own row has "Lämna" and "Klar", that save first. Until it is there the app shows one
    /// just like it, with the plan under it where the tool will have it, so that nothing moves when the tool comes.
    private func tool(_ plan: Plan) -> some View {
        ZStack {
            web
            VStack(spacing: 0) {
                if page.step != .isOpen || !page.hasOwnBar {
                    HStack(spacing: 10) {
                        Button("Stäng", systemImage: "xmark") { dismiss() }
                            .labelStyle(.iconOnly)
                            .fontWeight(.medium)
                            .frame(width: 44, height: 44)
                            .background(Color.ritbyGlass, in: Circle())
                            .contentShape(Circle())
                        Text(place.title).fontWeight(.medium).lineLimit(1)
                        Spacer()
                    }
                    .foregroundStyle(Color.ritbyInk)
                    .padding(EdgeInsets(top: 8, leading: 8, bottom: 6, trailing: 8))
                }
                if page.step == .opens {
                    PlanPaper(library: workspace.library, plan: plan, office: workspace.sync.office, isLarge: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.bottom, WebPage.toolsHeight)
                        .accessibilityElement()
                        .accessibilityLabel("Öppnar ritverktyget")
                }
                failure
                Spacer(minLength: 0)
            }
            // The tool is there before this goes.
            .transition(.opacity)
        }
        .background { RitbyGround() }
    }

    private var web: some View {
        WebPagePart(page: page)
            .opacity(page.step == .isOpen ? 1 : 0)
            .accessibilityHidden(page.step != .isOpen)
    }

    @ViewBuilder private var failure: some View {
        if case .failed(let title, let words) = page.step {
            RitbyMessage(title: title, message: words, action: "Försök igen") { open() }
        }
    }

    private func open() { Task { await page.open() } }

    /// What the pages have kept on the phone goes away with the login. A page that was open is not quite gone yet and may put
    /// something back, so it is done once more after that.
    static func forget() {
        Task {
            for wait in [Duration.zero, WebPagePart.leaving + .seconds(1)] {
                try? await Task.sleep(for: wait)
                await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            }
        }
    }
}
