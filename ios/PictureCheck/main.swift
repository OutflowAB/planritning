import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation

// Checks what the phone says about a picture of an old drawing, on pictures that are drawn here: one that is good, and the same one with
// what usually goes wrong. No phone, no Xcode: ios/checks.sh PictureCheck

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}

/// A plan of four rooms with their names and sizes, as it is drawn on paper.
func drawing(_ wide: Int = 2400, _ high: Int = 1700) -> CGImage {
    let page = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    page.setFillColor(CGColor(red: 0.95, green: 0.94, blue: 0.9, alpha: 1))
    page.fill(CGRect(x: 0, y: 0, width: wide, height: high))
    page.setStrokeColor(CGColor(gray: 0.1, alpha: 1))
    page.setLineWidth(14)
    let home = CGRect(x: 300, y: 250, width: 1800, height: 1200)
    page.stroke(home)
    page.setLineWidth(9)
    page.strokeLineSegments(between: [CGPoint(x: 1300, y: 250), CGPoint(x: 1300, y: 1450), CGPoint(x: 300, y: 900), CGPoint(x: 1300, y: 900), CGPoint(x: 1300, y: 700), CGPoint(x: 2100, y: 700)])
    page.setLineWidth(3)
    for (x, y) in [(1300.0, 450.0), (800, 900), (1300, 1050), (1700, 700)] {
        page.addArc(center: CGPoint(x: x, y: y), radius: 130, startAngle: 0, endAngle: .pi / 2, clockwise: false)
        page.strokePath()
    }
    page.strokeLineSegments(between: [CGPoint(x: 300, y: 140), CGPoint(x: 2100, y: 140), CGPoint(x: 180, y: 250), CGPoint(x: 180, y: 1450)])
    for (words, x, y) in [("VARDAGSRUM 24,5 m²", 420.0, 1200.0), ("KÖK 12,0 m²", 480, 560), ("SOVRUM 14,2 m²", 1420, 1200), ("BADRUM 5,1 m²", 1450, 480), ("Skala 1:100", 1700, 60), ("18,00", 1150, 155)] {
        let font = CTFontCreateWithName("Helvetica" as CFString, 46, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [kCTFontAttributeName as NSAttributedString.Key: font]))
        page.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, page)
    }
    return page.makeImage()!
}

/// The paper on a dark table, photographed from almost straight above. `at` is how much nearer or farther to the side it lies.
func photograph(_ paper: CGImage, moved: Double = 0, slanted: Double = 0, _ change: (CIImage) -> CIImage = { $0 }) -> CGImage {
    let frame = CGRect(x: 0, y: 0, width: 3200, height: 2400)
    let grain = CIFilter.randomGenerator().outputImage!
        .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.06, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.06, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0.06, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0.2, y: 0.13, z: 0.08, w: 1)])
    let lying = CIImage(cgImage: paper).applyingFilter("CIPerspectiveTransform", parameters: [
        "inputTopLeft": CIVector(x: 380 + moved + slanted, y: 2080), "inputTopRight": CIVector(x: 2830 + moved - slanted, y: 2050),
        "inputBottomRight": CIVector(x: 2850 + moved, y: 330), "inputBottomLeft": CIVector(x: 350 + moved, y: 310),
    ])
    return CIContext().createCGImage(change(lying.composited(over: grain).cropped(to: frame)).cropped(to: frame), from: frame)!
}
func blurred(_ much: Double) -> (CIImage) -> CIImage { { $0.clampedToExtent().applyingGaussianBlur(sigma: much) } }
func darkened(_ left: Double) -> (CIImage) -> CIImage {
    { $0.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: left, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: left, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: left, w: 0)]) }
}

let paper = drawing()
let good = await PaperCheck.look(at: photograph(paper))
check(good.corners != nil && good.faults.isEmpty, "a good picture is not remarked on: \(good.faults) \(good)")
if let corners = good.corners {
    check(abs(corners.topLeft.x - 380.0 / 3200) < 0.02 && abs(corners.topLeft.y - 320.0 / 2400) < 0.02, "the paper is found where it lies: \(corners.topLeft)")
    let size = corners.size(in: CGSize(width: 3200, height: 2400))
    check(abs(size.width / size.height - 2400.0 / 1700) < 0.06, "with the proportions that it has: \(size)")
}
check(await PaperCheck.faults(in: paper).isEmpty, "nor is a scan, where there is nothing but paper")

for (name, picture, fault) in [
    ("held unsteadily", photograph(paper, blurred(6)), PaperFault.blurred), ("in the dark", photograph(paper, darkened(0.04)), .dark),
    ("half outside", photograph(paper, moved: 900), .cut), ("from the side", photograph(paper, slanted: 600), .slanted),
    ("an empty paper", photograph(blank()), .empty),
] {
    let seen = await PaperCheck.look(at: picture)
    check(seen.faults.first == fault, "\(name): \(seen.faults), \(seen)")
}
func blank() -> CGImage {
    let page = CGContext(data: nil, width: 2400, height: 1700, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    page.setFillColor(CGColor(red: 0.95, green: 0.94, blue: 0.9, alpha: 1))
    page.fill(CGRect(x: 0, y: 0, width: 2400, height: 1700))
    return page.makeImage()!
}

// Photographed from the other side of the table: it is turned so that its words can be read.
for (way, turns) in [(CGImagePropertyOrientation.up, 0), (.right, 3), (.down, 2), (.left, 1)] {
    let found = PaperCheck.turns(of: CIImage(cgImage: paper).oriented(way))
    check(found == turns, "turned \(way.rawValue): \(found.map(String.init) ?? "nothing")")
}
check(PaperCheck.turns(of: CIImage(cgImage: blank())) == nil, "no words, and nothing is guessed")
print("PictureCheck: OK")
