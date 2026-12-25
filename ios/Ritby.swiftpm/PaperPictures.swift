import ImageIO
import PDFKit
import UIKit

/// The picture of an old drawing on its way to the web: upright, on white, and no larger than the web takes. Nothing here needs the
/// main thread, and a large picture takes its time.
nonisolated enum PaperPicture {
    /// More points than this the web does not use.
    static let longest = 4096.0
    /// The web takes 4.5 MB for everything that is sent at once.
    static let mostBytes = 4_000_000
    /// Nobody has a home of more floors, and a long document would fill the phone's memory.
    static let mostPages = 40

    /// First with a little less quality and only then smaller, for it is the points that the small text is made of.
    static func jpeg(_ picture: UIImage) -> Data? {
        var scale = min(1, longest / max(picture.size.width * picture.scale, picture.size.height * picture.scale))
        var quality = 0.9
        var ready = scale == 1 && picture.imageOrientation == .up ? picture : drawn(picture, scale)
        for _ in 0..<10 {
            guard let data = ready.jpegData(compressionQuality: quality) else { return nil }
            if data.count <= mostBytes { return data }
            if quality > 0.75 {
                quality -= 0.1
            } else {
                scale *= 0.8
                ready = drawn(picture, scale)
            }
        }
        return nil
    }

    /// Whatever format the phone can read. A very large one is made smaller as it is read, and never lies whole in the memory.
    static func read(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let wishes: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longest,
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, wishes as CFDictionary) else { return nil }
        // Black lines on nothing at all are to lie on white.
        let isWhole = [.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo)
        return isWhole ? UIImage(cgImage: picture) : drawn(UIImage(cgImage: picture), 1)
    }

    /// For the screen. It is unpacked already, so that it can move from the first moment.
    static func small(_ picture: UIImage, _ longest: Double = 1600) -> UIImage {
        let scale = min(1, longest / max(picture.size.width, picture.size.height))
        return picture.preparingThumbnail(of: CGSize(width: picture.size.width * scale, height: picture.size.height * scale)) ?? picture
    }

    /// The pages of a PDF as pictures, all of them or those that are asked for. Empty when it cannot be opened, as with a password.
    static func pages(of pdf: URL, only: [Int]? = nil, longest: Double = longest) -> [UIImage] {
        guard let document = PDFDocument(url: pdf), !document.isLocked else { return [] }
        return (only ?? numbers(of: pdf)).compactMap { number in
            guard let page = document.page(at: number) else { return nil }
            let size = page.bounds(for: .cropBox).size
            let isAside = page.rotation % 180 != 0
            let upright = isAside ? CGSize(width: size.height, height: size.width) : size
            let scale = longest / max(upright.width, upright.height, 1)
            return autoreleasepool {
                canvas(CGSize(width: upright.width * scale, height: upright.height * scale)) { paper in
                    // PDF counts from below.
                    paper.translateBy(x: 0, y: upright.height * scale)
                    paper.scaleBy(x: scale, y: -scale)
                    page.draw(with: .cropBox, to: paper)
                }
            }
        }
    }

    /// Which pages there are to open.
    static func numbers(of pdf: URL) -> [Int] {
        guard let document = PDFDocument(url: pdf), !document.isLocked else { return [] }
        return Array(0..<min(document.pageCount, mostPages))
    }

    /// The paper alone, laid out straight. Nil when the picture is all paper.
    static func straight(_ picture: UIImage, _ corners: PaperCorners?) -> UIImage? {
        guard let corners, let whole = picture.cgImage else { return nil }
        var paper = PaperCheck.paper(in: CIImage(cgImage: whole), corners)
        let scale = longest / max(paper.extent.width, paper.extent.height)
        if scale < 1 { paper = paper.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }
        return PaperCheck.context.createCGImage(paper, from: paper.extent.integral.insetBy(dx: 1, dy: 1)).map { UIImage(cgImage: $0) }
    }

    /// Quarters of a turn, clockwise.
    static func turned(_ picture: UIImage, _ turns: Int) -> UIImage {
        guard let points = picture.cgImage, turns % 4 != 0 else { return picture }
        let ways: [UIImage.Orientation] = [.up, .right, .down, .left]
        return drawn(UIImage(cgImage: points, scale: 1, orientation: ways[turns % 4]), 1)
    }

    private static func drawn(_ picture: UIImage, _ scale: Double) -> UIImage {
        let size = CGSize(width: picture.size.width * picture.scale * scale, height: picture.size.height * picture.scale * scale)
        return canvas(size) { _ in picture.draw(in: CGRect(origin: .zero, size: size)) }
    }

    private static func canvas(_ size: CGSize, _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        let size = CGSize(width: max(1, size.width.rounded()), height: max(1, size.height.rounded()))
        return UIGraphicsImageRenderer(size: size, format: format).image { paper in
            UIColor.white.setFill()
            paper.fill(CGRect(origin: .zero, size: size))
            draw(paper.cgContext)
        }
    }
}
