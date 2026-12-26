import SwiftUI
import UIKit

// Checks that the office's own logo is fetched, kept on the phone and taken away with the login, against a pretend web in this process.
// It reads pictures as the phone does, so it is built for the Mac Catalyst that comes with the Mac's tools:
//   sdk=$(xcrun --show-sdk-path); swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -target arm64-apple-ios17.0-macabi -sdk $sdk \
//     -Fsystem $sdk/System/iOSSupport/System/Library/Frameworks -I $sdk/System/iOSSupport/usr/lib/swift -L $sdk/System/iOSSupport/usr/lib/swift \
//     ios/Ritby.swiftpm/{ScanPlan,WebAppClient,RitbyAPI,OfficeAPI,Outbox,Sync,Keychain,PairingLink,HomeModel,OfficeLogo}.swift \
//     ios/LogoCheck/LogoCheck.swift -o /tmp/logo-check && /tmp/logo-check

/// Answers instead of the web.
nonisolated final class Web: URLProtocol, @unchecked Sendable {
    /// Nil is no network, and an empty one a web that has no logo to give.
    nonisolated(unsafe) static var logo: Data?
    nonisolated(unsafe) static var tag = "\"1\""
    nonisolated(unsafe) static var given = 0

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "logo.ritby.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let logo = Self.logo else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let isLogo = request.url!.path == "/api/app/v1/logo" && !logo.isEmpty
        let isKnown = isLogo && request.value(forHTTPHeaderField: "If-None-Match") == Self.tag
        if isLogo, !isKnown { Self.given += 1 }
        let status = isKnown ? 304 : isLogo ? 200 : 404
        let answer = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: isLogo ? ["ETag": Self.tag] : [:])!
        client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: status == 200 ? logo : Data())
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main enum LogoCheck {
    static func check(_ condition: Bool, _ message: String, line: Int = #line) {
        if !condition {
            print("FAIL (line \(line)): \(message)")
            exit(1)
        }
    }

    static func picture(_ width: Double, _ height: Double) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { page in
            UIColor.brown.setFill()
            page.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    static func main() async {
        URLProtocol.registerClass(Web.self)
        // With a space in it, as in the phone's "Application Support".
        let place = URL.temporaryDirectory.appending(path: "logo check \(UUID())")
        let folder = place.appending(path: "Logga"), id = "logo-check-\(UUID())"
        let settings = UserDefaults(suiteName: id)!
        func phone(isSignedIn: Bool = true) -> Sync {
            settings.set("https://logo.ritby.test", forKey: "webAppAddress")
            if isSignedIn { settings.set(true, forKey: "webAppSignedIn") }
            return Sync(outbox: Outbox(folder: place.appending(path: "queue")), about: .init(name: "Mac", model: "", systemVersion: "", appVersion: ""), kept: settings, keychain: Keychain(service: "\(id)-\(UUID())"), hasOwnServer: true)
        }
        defer {
            settings.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: place)
        }

        // A web that has none to give: the office's name stands there instead.
        Web.logo = Data()
        let sync = phone(), logo = OfficeLogo(sync: sync, folder: folder)
        await logo.refresh()
        check(logo.faces == nil, "no logo is made up")

        // A wide one comes as it is.
        Web.logo = picture(660, 100)
        await logo.refresh()
        check(logo.faces?.onLight.size == CGSize(width: 660, height: 100) && logo.faces?.onDark != nil, "both faces have come, in the shape they have")
        check(Web.given == 2, "one for light things and one for dark")
        await logo.refresh()
        check(Web.given == 2 && logo.faces != nil, "a logo that is known is not fetched again")

        // The next time the app is opened, without a network.
        Web.logo = nil
        let again = OfficeLogo(sync: phone(), folder: folder)
        check(again.faces?.onLight.size.width == 660, "it is there at once, from the phone's own disk")
        await again.refresh()
        check(again.faces != nil, "and stays although nobody answers")

        // The office has got another one.
        (Web.logo, Web.tag) = (picture(300, 300), "\"2\"")
        await again.refresh()
        check(again.faces?.onLight.size == CGSize(width: 300, height: 300), "a new logo takes its place")
        // What is not a picture does not take the logo away.
        (Web.logo, Web.tag) = (Data("<html>".utf8), "\"3\"")
        await again.refresh()
        check(again.faces?.onLight.size.width == 300, "a page is not a logo")

        // Nobody is signed in: neither shown nor kept.
        let after = OfficeLogo(sync: phone(isSignedIn: false), folder: folder)
        check(after.faces == nil, "it goes with the login")
        check(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)), "and from the disk")
        print("OK")
        exit(0)
    }
}
