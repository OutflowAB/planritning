import CoreImage
import Vision

/// What can be wrong with the picture of an old drawing. The names go along to the web when the picture is used anyway.
nonisolated enum PaperFault: String, CaseIterable {
    /// No drawing in it.
    case empty
    /// A part of the drawing lies outside the picture.
    case cut
    case blurred
    case dark
    /// A reflection or a shadow lies over the drawing.
    case glare
    case slanted
    /// Too few points for the smallest text.
    case small

    /// What is wrong, and what to do about it.
    var words: String {
        switch self {
        case .empty: "Det syns ingen ritning på bilden. Lägg pappret på ett bord och ta om bilden."
        case .cut: "Hela ritningen är inte med. Håll telefonen lite längre bort och ta om bilden."
        case .blurred: "Texten är suddig. Håll telefonen stilla och ta om bilden."
        case .dark: "Bilden är för mörk. Tänd en lampa och ta om bilden."
        case .glare: "Det ligger en skugga eller ett blänk över ritningen. Flytta dig lite och ta om bilden."
        case .slanted: "Bilden är tagen för snett. Håll telefonen rakt över pappret och ta om bilden."
        case .small: "Ritningen är för liten på bilden för att texten ska gå att läsa. Gå närmare och ta om bilden."
        }
    }
}

/// The corners of the paper in a picture, as parts of its width and height from the top left.
nonisolated struct PaperCorners: Equatable, Sendable {
    var topLeft, topRight, bottomRight, bottomLeft: CGPoint
    var all: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }
}

/// What the check measures. Everything is said as a part of the paper, so that it is the same for every camera.
nonisolated struct PaperMeasures: Sendable {
    /// Nil when nothing but paper is to be seen, as in a scan.
    var corners: PaperCorners?
    /// The longest side of the paper, in points of the picture.
    var longSide = 0.0
    /// Into how many parts the longest side can be told apart: the points, for as far as they are sharp. Nil when too little is
    /// drawn to tell.
    var detail: Double?
    /// How light the paper is, 0 to 1.
    var light = 1.0
    /// How much of the paper is so bright that nothing can be seen on it.
    var blown = 0.0
    /// How much of the paper lies in the dark, while the rest does not.
    var shaded = 0.0
    /// The shorter of two opposite sides, as a part of the longer. 1 is straight from above.
    var straightness = 1.0
    /// How many long and straight lines there are on the paper.
    var lines = 0
    /// The paper or its lines go on outside the picture.
    var isCut = false

    /// The gravest first. Only the first is said.
    var faults: [PaperFault] {
        let detail = detail ?? .infinity, points = min(longSide, PaperLimits.workingSide)
        // Where the points are few it does not help to hold still, and where they are smeared it does not help to go nearer.
        let isBlurred = detail / points < PaperLimits.leastDetail / PaperLimits.workingSide
        let isSmall = !isBlurred && detail < (corners == nil ? PaperLimits.leastDetailOfScan : PaperLimits.leastDetailOfFew)
        let isDark = light < PaperLimits.leastLight
        var found: [PaperFault] = []
        // In the dark, and in a very blurred picture, the lines are gone as well. That is not what is to be put right.
        if lines < PaperLimits.fewestLines, !isDark, !isBlurred { found.append(.empty) }
        if isCut { found.append(.cut) }
        if isDark { found.append(.dark) }
        if blown > PaperLimits.mostBlown || shaded > PaperLimits.mostShaded { found.append(.glare) }
        if straightness < PaperLimits.leastStraight { found.append(.slanted) }
        if isBlurred { found.append(.blurred) }
        if isSmall { found.append(.small) }
        return found
    }
}

/// What the phone sees while one is still aiming, for the three lines beside the shutter.
nonisolated struct PaperGlance: Equatable, Sendable {
    var corners: PaperCorners?
    var isWhole = false, isStraight = false, isLight = false
}

/// The phone looks at a picture of an old drawing before it is sent. All of it is done here, off the main thread.
nonisolated enum PaperCheck {
    static func faults(in picture: CGImage) async -> [PaperFault] { await look(at: picture).faults }

    static func look(at picture: CGImage) async -> PaperMeasures { await look(at: picture, corners(in: CIImage(cgImage: picture))) }
    @concurrent static func look(at picture: CGImage, _ corners: PaperCorners?) async -> PaperMeasures { measure(picture, corners) }

    /// The same measures as afterwards, on a picture so small that it is done in a moment.
    static func glance(at picture: CIImage) -> PaperGlance {
        guard let corners = corners(in: picture) else { return PaperGlance() }
        var seen = PaperGlance(corners: corners)
        seen.isWhole = corners.isWhole
        seen.isStraight = corners.straightness(in: picture.extent.size) >= PaperLimits.wellStraight
        if let ground = Gray(paper(in: picture, corners), longest: 480)?.ground() {
            seen.isLight = ground.light >= PaperLimits.leastLight && ground.blown <= PaperLimits.mostBlown && ground.shaded <= PaperLimits.mostShaded
        }
        return seen
    }

    // MARK: - The paper

    /// Where the paper lies. Nil when there is no edge to be seen between it and something else.
    static func corners(in picture: CIImage, isSure: Bool = true) -> PaperCorners? {
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(ciImage: picture).perform([request])
        guard let found = request.results?.first, Double(found.confidence) >= PaperLimits.surestOfPaper else { return nil }
        func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: 1 - point.y) }
        let corners = PaperCorners(
            topLeft: place(found.topLeft), topRight: place(found.topRight), bottomRight: place(found.bottomRight), bottomLeft: place(found.bottomLeft)
        )
        guard corners.area >= PaperLimits.smallestPaper else { return nil }
        guard isSure, let gray = Gray(picture, longest: 640) else { return corners }
        return gray.isOther(around: corners) ? corners : nil
    }

    /// The paper alone, laid out straight and with the proportions that it has on the table.
    static func paper(in picture: CIImage, _ corners: PaperCorners) -> CIImage {
        let (wide, high) = (picture.extent.width, picture.extent.height)
        func vector(_ point: CGPoint) -> CIVector { CIVector(x: picture.extent.minX + point.x * wide, y: picture.extent.minY + (1 - point.y) * high) }
        let flat = picture.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": vector(corners.topLeft), "inputTopRight": vector(corners.topRight),
            "inputBottomRight": vector(corners.bottomRight), "inputBottomLeft": vector(corners.bottomLeft),
        ])
        let size = corners.size(in: picture.extent.size)
        return flat
            .transformed(by: CGAffineTransform(translationX: -flat.extent.minX, y: -flat.extent.minY))
            .transformed(by: CGAffineTransform(scaleX: size.width / flat.extent.width, y: size.height / flat.extent.height))
    }

    /// How many quarters of a turn clockwise the paper needs for its words to stand upright. Nil when the phone can read none of them,
    /// as with most of what is written by hand.
    static func turns(of paper: CIImage) -> Int? {
        let request = VNRecognizeTextRequest()
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(ciImage: paper).perform([request])
        // Every word says which way it is read, and the long ones say it louder.
        var letters = [0, 0, 0, 0]
        for line in request.results ?? [] {
            guard let word = line.topCandidates(1).first, word.confidence >= 0.3 else { continue }
            let count = word.string.count(where: \.isLetter)
            guard count >= 3 else { continue }
            let (across, up) = ((line.topRight.x - line.topLeft.x) * paper.extent.width, (line.topRight.y - line.topLeft.y) * paper.extent.height)
            letters[(Int((atan2(up, across) / (.pi / 2)).rounded()) + 4) % 4] += count
        }
        let most = letters.indices.max { letters[$0] < letters[$1] }!
        let next = letters.indices.filter { $0 != most }.map { letters[$0] }.max()!
        return letters[most] >= PaperLimits.fewestLetters && letters[most] >= next * 2 ? most : nil
    }

    static let context = CIContext(options: [.cacheIntermediates: false])

    // MARK: - The measures

    static func measure(_ picture: CGImage, _ corners: PaperCorners?) -> PaperMeasures {
        let whole = CIImage(cgImage: picture)
        let paper = corners.map { self.paper(in: whole, $0) } ?? whole
        var found = PaperMeasures(corners: corners)
        found.longSide = max(paper.extent.width, paper.extent.height)
        found.straightness = corners?.straightness(in: whole.extent.size) ?? 1
        guard let gray = Gray(paper, longest: PaperLimits.workingSide) else { return found }
        let ground = gray.ground()
        (found.light, found.blown, found.shaded) = (ground.light, ground.blown, ground.shaded)
        let edges = gray.edges(over: max(PaperLimits.faintest * ground.light * 255, gray.grain() * 7))
        found.detail = Gray.width(of: edges.widths).map { Double(max(gray.wide, gray.high)) / $0 }
        found.lines = gray.longLines(edges.points)
        found.isCut = corners.map { !$0.isWhole } ?? (gray.mostCrossings(ground) >= PaperLimits.fewestCrossings)
        return found
    }
}

nonisolated extension PaperCorners {
    var area: Double {
        let corners = all
        return abs(zip(corners, corners.dropFirst() + corners.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
    }

    /// None of the corners lies on the edge of the picture.
    var isWhole: Bool { all.allSatisfy { min($0.x, $0.y, 1 - $0.x, 1 - $0.y) >= PaperLimits.nearestEdge } }

    private func sides(in size: CGSize) -> (top: Double, right: Double, bottom: Double, left: Double) {
        func length(_ from: CGPoint, _ to: CGPoint) -> Double { hypot((to.x - from.x) * size.width, (to.y - from.y) * size.height) }
        return (length(topLeft, topRight), length(topRight, bottomRight), length(bottomLeft, bottomRight), length(topLeft, bottomLeft))
    }

    /// The shorter of two opposite sides, as a part of the longer.
    func straightness(in size: CGSize) -> Double {
        let side = sides(in: size)
        return min(min(side.top, side.bottom) / max(side.top, side.bottom, 1), min(side.left, side.right) / max(side.left, side.right, 1))
    }

    /// How large the paper is laid out straight, with every point of the picture kept. The rooms are to keep their proportions,
    /// and a paper that is seen from the side looks shorter than it is: how much is told by where its sides would meet.
    /// (Zhang and He, "Whiteboard scanning and image enhancement", 2006.)
    func size(in picture: CGSize) -> CGSize {
        let side = sides(in: picture)
        let (wide, high) = (max(side.top, side.bottom), max(side.left, side.right))
        func from(_ point: CGPoint) -> SIMD3<Double> { SIMD3((point.x - 0.5) * picture.width, (point.y - 0.5) * picture.height, 1) }
        func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
            SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
        }
        func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
        let (one, two, three, four) = (from(topLeft), from(topRight), from(bottomLeft), from(bottomRight))
        let second = dot(cross(one, four), three) / dot(cross(two, four), three), third = dot(cross(one, four), two) / dot(cross(three, four), two)
        let across = second * two - one, along = third * three - one
        var proportion = wide / high
        if abs(across.z) > 0.02, abs(along.z) > 0.02 {
            // How far away the camera's picture is thought to lie, squared.
            let depth = -(across.x * along.x + across.y * along.y) / (across.z * along.z)
            let known = pow(max(picture.width, picture.height), 2)
            if depth > known * 0.2, depth < known * 9 {
                func length(_ side: SIMD3<Double>) -> Double { ((side.x * side.x + side.y * side.y) / depth + side.z * side.z).squareRoot() }
                proportion = length(across) / length(along)
            }
        }
        return proportion > wide / high ? CGSize(width: high * proportion, height: high) : CGSize(width: wide, height: wide / proportion)
    }
}

/// A picture as shades of gray, small enough to be looked through in a moment.
nonisolated struct Gray {
    let wide: Int, high: Int
    private var shades: [UInt8]
    subscript(_ x: Int, _ y: Int) -> Int { Int(shades[y * wide + x]) }

    init?(_ picture: CIImage, longest: Double) {
        let size = picture.extent.size
        guard size.width >= 8, size.height >= 8, size.width.isFinite else { return nil }
        let scale = min(1, longest / max(size.width, size.height))
        // Averaged on the way down, so that thin lines do not fall between the points.
        let small = scale == 1 ? picture : picture.applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": scale, "inputAspectRatio": 1])
        (wide, high) = (Int((size.width * scale).rounded(.down)), Int((size.height * scale).rounded(.down)))
        shades = [UInt8](repeating: 0, count: wide * high)
        let place = CGRect(x: small.extent.minX.rounded(.up), y: small.extent.minY.rounded(.up), width: Double(wide), height: Double(high))
        guard let tones = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2) else { return nil }
        let row = wide
        shades.withUnsafeMutableBytes { PaperCheck.context.render(small, toBitmap: $0.baseAddress!, rowBytes: row, bounds: place, format: .L8, colorSpace: tones) }
    }

    /// The paper itself without what is drawn on it, a square at a time.
    struct Ground {
        var side: Int, across: Int, down: Int
        var shades: [Int]
        /// Lines are lighter than the paper, as on a blueprint.
        var isInverted: Bool
        var light: Double, blown: Double, shaded: Double
        func at(_ x: Int, _ y: Int) -> Int { shades[min(y / side, down - 1) * across + min(x / side, across - 1)] }
    }

    func ground() -> Ground {
        let side = max(12, max(wide, high) / 50)
        let (across, down) = (max(1, wide / side), max(1, high / side))
        var middles = [Int](repeating: 0, count: across * down), whole = [Int](repeating: 0, count: 256)
        for row in 0..<down {
            for column in 0..<across {
                var count = [Int](repeating: 0, count: 256)
                for y in stride(from: row * side, to: (row + 1) * side, by: 2) { for x in stride(from: column * side, to: (column + 1) * side, by: 2) { count[self[x, y]] += 1 } }
                for shade in 0..<256 { whole[shade] += count[shade] }
                middles[row * across + column] = Self.shade(at: 0.5, of: count)
            }
        }
        // A wall that is filled in is a whole square of ink. The paper is what lies around it.
        var ground = middles
        for row in 0..<down {
            for column in 0..<across {
                var near: [Int] = []
                for y in max(0, row - 1)...min(down - 1, row + 1) { for x in max(0, column - 1)...min(across - 1, column + 1) { near.append(middles[y * across + x]) } }
                ground[row * across + column] = near.sorted()[near.count / 2]
            }
        }
        let sorted = ground.sorted(), middle = sorted[sorted.count / 2]
        let lightest = Self.shade(at: 0.98, of: whole), darkest = Self.shade(at: 0.02, of: whole)
        let isInverted = lightest - middle > middle - darkest && middle < 128
        let much = Double(ground.count)
        // A scan is as white as can be all over, and that is no reflection.
        let blown = middle > 236 || isInverted ? 0 : Double(middles.count { $0 >= 250 }) / much
        let shaded = isInverted ? 0 : Double(ground.count { Double($0) < PaperLimits.leastLight * 255 && $0 * 2 < middle }) / much
        return Ground(
            side: side, across: across, down: down, shades: ground, isInverted: isInverted,
            light: Double(isInverted ? lightest : middle) / 255, blown: blown, shaded: shaded
        )
    }

    private static func shade(at part: Double, of count: [Int]) -> Int {
        let wanted = Int(Double(count.reduce(0, +)) * part)
        var seen = 0
        for shade in 0..<256 {
            seen += count[shade]
            if seen > wanted { return shade }
        }
        return 255
    }

    struct Edge { var x: Int, y: Int, angle: Double }

    /// How far one point differs from its neighbours where nothing is drawn: the grain of a picture that was taken in poor light.
    func grain() -> Double {
        var count = [Int](repeating: 0, count: 512), all = 0
        for y in stride(from: 1, to: high - 1, by: 5) {
            for x in stride(from: 1, to: wide - 1, by: 3) {
                count[min(511, abs(self[x - 1, y] - 2 * self[x, y] + self[x + 1, y]))] += 1
                all += 1
            }
        }
        var (seen, middle) = (0, 0)
        while middle < 511, seen + count[middle] < all / 2 { seen += count[middle]; middle += 1 }
        return Double(middle) * 1.48 / 6.0.squareRoot()
    }

    /// Where the drawing goes from paper to ink, and over how many points it does so. The two directions are looked at one by one,
    /// for a hand that shakes blurs only one of them.
    func edges(over least: Double) -> (widths: [[Double]], points: [Edge]) {
        var points: [Edge] = [], widths = [[Double]](repeating: [], count: 2)
        guard wide > 40, high > 40 else { return (widths, []) }
        shades.withUnsafeBufferPointer { shades in
            let steps = [1, wide]
            for y in stride(from: 14, to: high - 14, by: 2) {
                for x in stride(from: 14, to: wide - 14, by: 1) {
                    let here = y * wide + x
                    // Three rows together: the grain of a dark picture is not an edge.
                    let across = Double(slope(shades, here, 1, wide)), down = Double(slope(shades, here, wide, 1))
                    let steep = max(abs(across), abs(down))
                    if steep * 2.2 < least { continue }
                    points.append(Edge(x: x, y: y, angle: atan2(down, across)))
                    let way = abs(across) > abs(down) ? 0 : 1
                    guard min(abs(across), abs(down)) < steep * 0.35 else { continue }
                    let step = steps[way], aside = steps[1 - way]
                    guard steep >= abs(Double(slope(shades, here - step, step, aside))), steep > abs(Double(slope(shades, here + step, step, aside))) else { continue }
                    var (low, top) = (255, 0)
                    for far in -12...12 {
                        let shade = Int(shades[here + far * step])
                        (low, top) = (min(low, shade), max(top, shade))
                    }
                    if Double(top - low) > least { widths[way].append(Double(top - low) / steep) }
                }
            }
        }
        return (widths, points)
    }

    /// Over how many points the edges go, in the direction where they go over the most. Nil when there are too few to tell.
    static func width(of widths: [[Double]]) -> Double? {
        let counts = widths.map(\.count)
        guard let most = counts.max(), most >= PaperLimits.fewestEdges else { return nil }
        // Walls go both ways. When one way is all but gone, the hand has wiped it out.
        guard Double(counts.min()!) >= Double(most) * PaperLimits.oneWay else { return 24 }
        // The slope is measured over two points and three rows, so the sharpest edge there is seems to be two points wide.
        return widths.map { $0.sorted()[$0.count / 2] }.max().map { max(1, $0 * $0 - 3).squareRoot() }
    }

    /// How steep it is at a point, in shades for each step.
    private func slope(_ shades: UnsafeBufferPointer<UInt8>, _ here: Int, _ step: Int, _ aside: Int) -> Float {
        var sum = 0
        for row in [-aside, 0, aside] { sum += Int(shades[here + row + step]) - Int(shades[here + row - step]) }
        return Float(sum) / 6
    }

    /// Walls are long and straight and lie in two directions, whichever way the paper is turned. A page of text has none.
    func longLines(_ edges: [Edge]) -> Int {
        guard edges.count > 200 else { return 0 }
        var ways = [Int](repeating: 0, count: 90)
        for edge in edges { ways[(Int((edge.angle * 180 / .pi).rounded()) + 360) % 90] += 1 }
        /// With its neighbours, for nothing on a table lies in whole degrees.
        func much(_ way: Int) -> Int {
            var sum = 0
            for near in 88...92 { sum += ways[(way + near) % 90] }
            return sum
        }
        let main = (0..<90).max { much($0) < much($1) }!
        let turn = Double(main) * .pi / 180, (cosine, sine) = (cos(turn), sin(turn))
        let reach = Int(hypot(Double(wide), Double(high))) / 2 + 4
        let least = Int(Double(max(wide, high)) * PaperLimits.longLine) / 2
        var count = 0
        for way in 0..<2 {
            // Every row is one place aside of the lines, and every step in it one along them.
            var seen = [Bool](repeating: false, count: reach * 2 * reach * 2)
            for edge in edges {
                var off = (edge.angle - turn - Double(way) * .pi / 2).truncatingRemainder(dividingBy: .pi)
                if off > .pi / 2 { off -= .pi } else if off < -.pi / 2 { off += .pi }
                guard abs(off) < 0.09 else { continue }
                let (x, y) = (Double(edge.x) - Double(wide) / 2, Double(edge.y) - Double(high) / 2)
                let (along, aside) = (x * cosine + y * sine, -x * sine + y * cosine)
                let (row, step) = way == 0 ? (along, aside) : (aside, along)
                let place = (Int(row / 2) + reach) * reach * 2 + Int(step / 2) + reach
                if place >= 0, place < seen.count { seen[place] = true }
            }
            var skipped = 0
            for row in 1..<(reach * 2 - 1) {
                if skipped > 0 { skipped -= 1; continue }
                var (start, last, longest) = (-1, -1, 0)
                for step in 0..<(reach * 2) where seen[row * reach * 2 + step] || seen[(row + 1) * reach * 2 + step] {
                    if start < 0 || step - last > 4 { start = step }
                    last = step
                    longest = max(longest, last - start)
                }
                if longest >= least {
                    count += 1
                    // The other side of the same wall.
                    skipped = 3
                }
            }
        }
        return count
    }

    /// Lines that run straight out over an edge of the picture, on the side that has the most of them.
    func mostCrossings(_ ground: Ground) -> Int {
        let least = max(18, Int(ground.light * 36))
        func isLine(_ x: Int, _ y: Int) -> Bool { abs(self[x, y] - ground.at(x, y)) > least }
        // As far in as a dot or the edge of the paper never reaches.
        let depths = Array(max(1, max(wide, high) / 250)...max(4, max(wide, high) / 32))
        func crossings(_ long: Int, _ at: (Int, Int) -> (Int, Int)) -> Int {
            var (count, width) = (0, 0)
            for place in 3..<(long - 3) {
                let goesOut = depths.allSatisfy { depth in (-1...1).contains { let (x, y) = at(place + $0, depth); return isLine(x, y) } }
                if goesOut { width += 1; continue }
                // A wide one is the shadow of the paper's edge.
                if width > 0, width < long / 40 { count += 1 }
                width = 0
            }
            return count
        }
        return max(
            crossings(wide) { ($0, $1) }, crossings(wide) { ($0, high - 1 - $1) },
            crossings(high) { ($1, $0) }, crossings(high) { (wide - 1 - $1, $0) }
        )
    }

    /// Just outside the paper it looks other than just inside it, on three sides at least. Else the four corners are a frame that
    /// is drawn on the paper, and what lies outside belongs to the drawing as well.
    func isOther(around corners: PaperCorners) -> Bool {
        let all = corners.all, middle = CGPoint(x: all.map(\.x).reduce(0, +) / 4, y: all.map(\.y).reduce(0, +) / 4)
        func shade(_ side: Int, _ out: Double) -> Int? {
            let (from, to) = (all[side], all[(side + 1) % 4])
            var found: [Int] = []
            for step in 1..<40 {
                let part = Double(step) / 40
                let edge = CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
                let away = hypot(edge.x - middle.x, edge.y - middle.y)
                let (x, y) = (edge.x + (edge.x - middle.x) / away * out, edge.y + (edge.y - middle.y) / away * out)
                if x >= 0, y >= 0, x < 1, y < 1 { found.append(self[Int(x * Double(wide)), Int(y * Double(high))]) }
            }
            return found.count < 12 ? nil : found.sorted()[found.count / 2]
        }
        let sides = (0..<4).map { side -> Bool? in
            guard let out = shade(side, 0.02), let within = shade(side, -0.02) else { return nil }
            return abs(out - within) >= PaperLimits.otherThanPaper
        }
        // A side that lies along the edge of the picture has nothing outside it.
        return sides.count { $0 == true } >= 3 || (sides.contains { $0 == nil } && sides.count { $0 == true } >= 2 && !sides.contains(false))
    }
}
