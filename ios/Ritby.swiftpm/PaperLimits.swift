import Foundation

/// When a picture of an old drawing is good enough to be drawn from. All the limits are here, and the web can use the same ones.
///
/// They are measured on seventeen Swedish drawings from 1877 to 2006, by hand and by machine, black on white, washed, and white on
/// blue. A computer laid each of them on a table and photographed it as the phone does: 3024 by 4032 points, seen 7 degrees from the
/// side. Six of them were then made worse step by step, in 208 pictures: blurred, moved, dark, shaded, with reflections, slanted, small
/// and cut. For each the phone counted how many words it could still read, against the good picture of the same drawing.
/// Photographs from a real phone have not been measured yet.
///
/// Every part is a part of the paper, not of the picture. Light is 0 for black and 1 for white.
nonisolated enum PaperLimits {
    // MARK: - What makes a picture poor

    /// Parts of the paper's longest side that can be told apart, when the picture has points enough. The good ones have 740 to 1230,
    /// but for one that is soft already as a scan. Under 600 more than half of the words were lost in 31 of 36, over it in 4 of 58.
    static let leastDetail = 600.0
    /// The same for a picture with few points, as when the paper lies far away: they are fewer but clean. With 1400 to 1700
    /// points along the paper half of the words or more were left, with 1200 mostly less.
    static let leastDetailOfFew = 540.0
    /// The same for a scan, where nothing but the drawing is in the picture. One of 950 points has 490, and can be read.
    static let leastDetailOfScan = 480.0
    /// The light on the paper. The good ones have 0.62 to 0.92. At 0.29 most words were left, at 0.27 the faint drawings were gone.
    static let leastLight = 0.28
    /// How much of the paper may lie in the dark (`leastLight`, and less than half of the light on the rest). A shadow that takes
    /// half of the light does no harm and is not counted, for whoever holds the phone nearly always casts one.
    static let mostShaded = 0.05
    /// How much of the paper may be quite white from a reflection. On an A4 it is a spot of four by five centimetres. Words were lost
    /// from 0.16, but a door is hidden under less.
    static let mostBlown = 0.03
    /// The shorter of two opposite sides of the paper, as a part of the longer. It is 0.9 at 7 degrees from straight above, 0.6 at 45
    /// and 0.55 at 55. At 45 more than half of the words were left in all six, at 55 not.
    static let leastStraight = 0.57
    /// Long straight lines on the paper. The drawings have 11 or more, a letter and an empty paper none, a table of wood 6.
    static let fewestLines = 8
    /// How long such a line is, as a part of the paper's longest side.
    static let longLine = 0.08
    /// How near the edge of the picture a corner of the paper may lie, as a part of the picture's side. Nearer, it goes on outside.
    static let nearestEdge = 0.006
    /// Lines that run out over one side of the picture, where the paper itself has no edge to be seen. The scans that have everything
    /// with them have 4 at most, for a frame may touch the edge. The cut ones had up to 18.
    static let fewestCrossings = 5

    // MARK: - While one aims

    /// As `leastStraight`, for the line beside the shutter to say that it is right: 15 degrees from straight above.
    static let wellStraight = 0.75

    // MARK: - How it is measured

    /// The paper is looked at with its longest side in so many points. More of them say nothing more about the smallest text.
    static let workingSide = 2000.0
    /// How sure the phone has to be that it has found a paper, 0 to 1.
    static let surestOfPaper = 0.5
    /// The least part of the picture that is taken for the paper. A smaller one is a label, or a stamp on the drawing.
    static let smallestPaper = 0.03
    /// How much lighter or darker it is outside the paper's edge, of 255. Less, and it is a frame drawn on the paper.
    static let otherThanPaper = 12
    /// How much darker than the paper a line has to be, as a part of the paper's light.
    static let faintest = 0.06
    /// Edges between paper and ink, at least so many, before anything is said about how sharp they are.
    static let fewestEdges = 60
    /// Edges the one way as a part of those the other way. The drawings have 0.68 or more. A hand that shook over 20 points left 0.02.
    static let oneWay = 0.03
    /// Letters that the phone has to read to know which way is up.
    static let fewestLetters = 12
}
