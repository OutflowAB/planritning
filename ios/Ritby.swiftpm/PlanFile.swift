import ImageIO
import SwiftUI
import UIKit

/// A plan as a file to give to somebody: a PDF to print and to mail, or a picture for the advert.
nonisolated enum PlanFile {
    enum Kind { case pdf, picture }

    static func pdf(_ sheet: UIImage, title: String) throws -> URL { try pdf([sheet], title: title) }

    /// The floors of a house have a page each. A page is as long as an A4 and has the shape of its sheet, as on the web.
    static func pdf(_ sheets: [UIImage], title: String) throws -> URL {
        let file = try place(for: title, "pdf")
        let about = UIGraphicsPDFRendererFormat()
        about.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "Ritby"]
        try UIGraphicsPDFRenderer(bounds: page(for: sheets.first), format: about).writePDF(to: file) { paper in
            for sheet in sheets {
                let page = page(for: sheet)
                paper.beginPage(withBounds: page, pageInfo: [:])
                sheet.draw(in: page)
            }
        }
        return file
    }

    static func jpeg(_ sheet: UIImage, title: String) throws -> URL {
        let file = try place(for: title, "jpg")
        guard let picture = sheet.jpegData(compressionQuality: 0.92) else { throw CocoaError(.fileWriteUnknown) }
        try picture.write(to: file, options: .atomic)
        return file
    }

    /// 297 millimetres, in points.
    private static let longest = 297 / 25.4 * 72
    private static func page(for sheet: UIImage?) -> CGRect {
        guard let size = sheet?.size, size.width > 0, size.height > 0 else { return CGRect(x: 0, y: 0, width: 210 / 25.4 * 72, height: longest) }
        let scale = longest / max(size.width, size.height)
        return CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
    }

    /// The file is called what the plan is called: that is what whoever gets it sees.
    private static func place(for title: String, _ kind: String) throws -> URL {
        let name = title.replacing(/[\\\/:*?"<>|]+/, with: " ").replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "\(name.isEmpty ? "Planritning" : name).\(kind)")
    }

    private static let folder = URL.temporaryDirectory.appending(path: "Delas")
    /// What was shared last time. Whoever got it has it by now.
    fileprivate static func tidy() { try? FileManager.default.removeItem(at: folder) }

    /// A sheet from the web, unpacked away from the page. No larger than what can be seen of it on a phone: it takes the memory of
    /// every one of its points for as long as it is open.
    @concurrent static func unpacked(_ data: Data) async -> UIImage? {
        let how: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 3000,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, how as CFDictionary).map { UIImage(cgImage: $0) }
    }

    @concurrent fileprivate static func files(of sheets: [(title: String, sheet: UIImage)], as kind: Kind, title: String) async throws -> [URL] {
        tidy()
        switch kind {
        case .pdf: return [try pdf(sheets.map(\.sheet), title: title)]
        case .picture: return try sheets.map { try jpeg($0.sheet, title: $0.title) }
        }
    }

    /// A scan as this phone draws it, on white for a file and otherwise on the paper it has on the page.
    @MainActor static func drawn(_ scan: Outbox.Waiting, address: String?, floor: String? = nil, office: String?, logo: OfficeLogo.Faces?, isWhite: Bool) -> UIImage? {
        let (wide, high) = (340.0, 340 / PlanSheet.shape)
        let sheet = PlanSheet(page: .of(scan), address: address ?? "", office: office, floor: floor, comesUp: false)
            .environment(\.officeLogo, logo)
            .environment(\.isForPrint, isWhite)
            .frame(width: wide, height: high)
        let renderer = ImageRenderer(content: Group {
            if isWhite {
                // A little larger than the page, which keeps the paper's round corners outside.
                sheet.scaleEffect(1.03)
                    .frame(width: wide, height: high)
                    .clipped()
            } else {
                sheet
            }
        })
        renderer.scale = (isWhite ? 2480 : 1700) / wide
        renderer.isOpaque = isWhite
        return renderer.uiImage
    }
}

nonisolated extension Plan {
    /// The scan itself, for as long as nobody has changed it at the office. Then this phone draws the plan, with its rooms and its
    /// address: the web's picture of a scan has neither until somebody has finished it there.
    var drawing: Outbox.Waiting? { isFinished || isBegun ? nil : own }
}

extension Library {
    /// The sheet for a page that is open, to be looked at closely. Nil when it is not to be had just now.
    func largeSheet(of plan: Plan, office: String?, logo: OfficeLogo.Faces?) async -> UIImage? {
        if let scan = plan.drawing { return PlanFile.drawn(scan, address: plan.address, office: office, logo: logo, isWhite: false) }
        guard let data = await picture(plan.sheet) else { return nil }
        return await PlanFile.unpacked(data)
    }

    /// The sheet to give away, as sharp as it is. The office's own sheets have the floor on them already.
    fileprivate func wholeSheet(of plan: Plan, floor: String?, office: String?, logo: OfficeLogo.Faces?) async -> UIImage? {
        if let scan = plan.drawing { return PlanFile.drawn(scan, address: plan.address, floor: floor, office: office, logo: logo, isWhite: true) }
        return await picture(plan.sheet).flatMap(UIImage.init(data:))
    }
}

/// Makes a file of a plan and hands it to the phone's own share sheet.
@Observable
final class Sharing {
    /// It has to be fetched first, and takes so long that the button says so.
    private(set) var isSlow = false
    @ObservationIgnored private var isMaking = false

    /// The floors go together: a page each in one PDF, or a picture each.
    func share(_ floors: [Plan], of home: Home, as kind: PlanFile.Kind, from workspace: Workspace) async throws {
        guard !isMaking else { return }
        isMaking = true
        let slow = Task {
            try await Task.sleep(for: .milliseconds(350))
            isSlow = true
        }
        defer {
            slow.cancel()
            (isMaking, isSlow) = (false, false)
        }
        let title = home.address ?? (floors[0].isOnItsWay ? "Planritning" : "Planritning \(floors[0].id)")
        func name(_ floor: Plan) -> String { [title, home.name(of: floor)].compactMap(\.self).joined(separator: ", ") }
        var sheets: [(title: String, sheet: UIImage)] = []
        for floor in floors {
            guard let sheet = await workspace.library.wholeSheet(of: floor, floor: home.name(of: floor), office: workspace.sync.office, logo: workspace.logo.faces) else { throw URLError(.notConnectedToInternet) }
            sheets.append((name(floor), sheet))
        }
        open(try await PlanFile.files(of: sheets, as: kind, title: floors.count == 1 ? name(floors[0]) : title))
    }

    private func open(_ files: [URL]) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var page = (scene?.keyWindow ?? scene?.windows.first)?.rootViewController else { return }
        while let next = page.presentedViewController { page = next }
        let sheet = UIActivityViewController(activityItems: files, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = page.view
        page.present(sheet, animated: true)
    }
}
