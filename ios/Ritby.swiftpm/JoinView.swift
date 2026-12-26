import SwiftUI

/// "Ett rum till": the two scans as one sheet, with the new part in bronze, and the question whether it lies right. Both are safe on
/// the phone for as long as it is asked.
struct JoinView: View {
    let house: HouseInHand
    let joining: HouseInHand.Joining

    var body: some View {
        RitbyPage(top: 0) {
            RitbyHeading("Sitter den rätt?")
            Text("Det nya är i brons.")
                .foregroundStyle(Color.ritbySoft)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            JoinedPaper(joined: joining.joined)
                .frame(minHeight: 260, maxHeight: .infinity)
                .padding(EdgeInsets(top: 18, leading: 8, bottom: 24, trailing: 8))
            VStack(spacing: 12) {
                Button("Ja") { Task { await house.accept() } }.buttonStyle(.ritbyMain)
                if joining.places.count > 1 { Button("Prova ett annat läge", action: house.tryNextPlace).buttonStyle(.ritbyQuiet) }
                Button("Spara för sig", action: house.keepApart)
                    .foregroundStyle(Color.ritbySoft)
                    .frame(minHeight: 44)
            }
        }
        .sensoryFeedback(.selection, trigger: joining.index)
    }
}

private struct JoinedPaper: View {
    let joined: SheetPlan.Joined

    var body: some View {
        GeometryReader { paper in
            let wide = paper.size.width
            let (page, added) = joined.onPage
            SheetPicture(page: page, lying: 1)
                .overlay {
                    Canvas { context, size in
                        let placed = SheetOnPage.Placed(low: page.home.low, high: page.home.high, wide: size.width, tall: size.height)
                        for piece in added {
                            var line = Path()
                            line.move(to: placed.at(piece.from))
                            line.addLine(to: placed.at(piece.to))
                            context.stroke(line, with: .color(.ritbyBronze), style: StrokeStyle(lineWidth: max(HomeModel.usualThickness * placed.scale, 3.5), lineCap: .round))
                        }
                    }
                    .allowsHitTesting(false)
                }
                .padding(wide * 0.11)
        }
        .background {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(red: 0.949, green: 0.945, blue: 0.929))
                .shadow(color: .black.opacity(0.5), radius: 17, y: 18)
        }
        .aspectRatio(PlanSheet.shape, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Planritning med den nya delen")
    }
}
