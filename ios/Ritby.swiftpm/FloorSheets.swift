import SwiftUI

/// The sheets of a home side by side, the lowest floor first, with a part of the next in sight. With one floor it is the sheet and
/// nothing else.
struct FloorSheets<Sheet: View>: View {
    @Bindable var house: HouseInHand
    /// Whether anything can be changed. Not when the scan has been sent.
    var isOpen = true
    @ViewBuilder let sheet: (HomeInHand) -> Sheet

    /// A balcony is being pulled, and then the sheets lie still.
    @State private var isHeld = false
    @State private var isNaming = false
    @State private var written = ""

    var body: some View {
        if house.floors.count == 1 {
            sheet(house.floors[0])
        } else {
            VStack(spacing: 10) {
                GeometryReader { place in
                    let wide = min(place.size.width * 0.8, place.size.height * PlanSheet.shape)
                    ScrollViewReader { sheets in
                        ScrollView(.horizontal) {
                            HStack(spacing: 14) {
                                ForEach(house.floors) { floor in
                                    sheet(floor)
                                        .frame(width: wide, height: place.size.height)
                                        .overlay {
                                            // One that is only seen in part is gone to, and not pressed on.
                                            if floor !== house.inFront {
                                                Color.clear.contentShape(Rectangle()).onTapGesture { withAnimation(.spring(duration: 0.4)) { house.shown = floor.id } }
                                            }
                                        }
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .contentMargins(.horizontal, (place.size.width - wide) / 2, for: .scrollContent)
                        .scrollTargetBehavior(.viewAligned)
                        .scrollPosition(id: $house.shown)
                        .scrollIndicators(.hidden)
                        .scrollClipDisabled()
                        .scrollDisabled(isHeld)
                        .onPreferenceChange(SheetIsHeld.self) { [$isHeld] held in Task { @MainActor in $isHeld.wrappedValue = held } }
                        // `scrollPosition` moves the sheets when another is chosen, but not when they come up.
                        .onAppear { if let id = house.inFront?.id { sheets.scrollTo(id, anchor: .center) } }
                    }
                }
                names
            }
            .alert("Vad heter våningen?", isPresented: $isNaming) {
                TextField("Våning", text: $written)
                Button("Klar") { change { await $0.rename($1, to: written) } }
                Button("Avbryt", role: .cancel) {}
            }
        }
    }

    /// The one that lies in front has a menu under its name. The others are gone to.
    private var names: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 22) {
                ForEach(house.floors) { floor in
                    let name = house.name(of: floor) ?? ""
                    if floor === house.inFront, isOpen {
                        Menu { choices(floor) } label: {
                            HStack(spacing: 5) {
                                Text(name).fontWeight(.medium)
                                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(Color.ritbyInk)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityHint("Byt namn, vrid eller ta bort våningen")
                    } else {
                        Button { withAnimation(.spring(duration: 0.4)) { house.shown = floor.id } } label: {
                            Text(name)
                                .foregroundStyle(floor === house.inFront ? Color.ritbyInk : Color.ritbySoft)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func choices(_ floor: HomeInHand) -> some View {
        Menu("Byt namn", systemImage: "pencil") {
            Button("Entréplan") { change { await $0.comeIn(on: $1) } }
            ForEach(House.usualNames, id: \.self) { name in Button(name) { change { await $0.rename($1, to: name) } } }
            Button("Annat namn") {
                written = house.name(of: floor) ?? ""
                isNaming = true
            }
        }
        Button("Vrid", systemImage: "rotate.right") { floor.turn() }
        if let whole = house.whole(of: floor) {
            Button("Sätt ihop med \(house.name(of: whole) ?? "")", systemImage: "square.on.square") { change { await $0.fit($1, on: whole) } }
        }
        if house.mayBeApart(floor) { Button("Det är en egen våning", systemImage: "square.stack.3d.up") { change { house, _ in await house.setApart() } } }
        if let other = house.otherWay {
            Button(other.words, systemImage: "square.stack") { change { house, _ in await house.divide(other.cut) } }
        }
        Button("Ta bort våningen", systemImage: "trash", role: .destructive) { change { await $0.remove($1) } }
    }

    private func change(_ change: @escaping (HouseInHand, HomeInHand) async -> Void) {
        guard let floor = house.inFront else { return }
        Task { await change(house, floor) }
    }
}

/// Said by a sheet where something is held by a finger.
nonisolated struct SheetIsHeld: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// "En våning till": which way, and then a page that stands there while one walks. The camera starts when one is there, so that
/// the stairs and the floor one came from do not come with.
struct NextFloorView: View {
    let house: HouseInHand
    let onStart: (HouseInHand.Next) -> Void

    @State private var next: HouseInHand.Next?

    var body: some View {
        RitbyPage {
            Spacer()
            if let next, let way = next.goal.way {
                Image(systemName: way.sign)
                    .font(.system(size: 64, weight: .light))
                    .foregroundStyle(Color.ritbySignal)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 18)
                    .accessibilityHidden(true)
                RitbyHeading(way.words)
                Text("Gå dit. Starta när du är framme.")
                    .foregroundStyle(Color.ritbySoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
                Spacer()
                Spacer()
                Button("Starta") { onStart(next) }.buttonStyle(.ritbyMain)
            } else {
                RitbyHeading("Vart går du?")
                    .padding(.bottom, 24)
                VStack(spacing: 14) {
                    ForEach(House.Way.allCases, id: \.self) { way in
                        Button { next = house.next(way) } label: {
                            HStack(spacing: 18) {
                                Image(systemName: way.sign).font(.system(size: 30, weight: .light)).foregroundStyle(Color.ritbySignal)
                                Text(way.words).font(.title3.weight(.medium))
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(Color.ritbyInk)
                            .padding(.horizontal, 24)
                            .frame(maxWidth: .infinity, minHeight: 104)
                            .background(Color.ritbyGlass, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer()
                Spacer()
            }
        }
        .animation(.easeOut(duration: 0.25), value: next?.goal.level)
    }
}

private extension House.Way {
    var sign: String { self == .up ? "arrow.up" : "arrow.down" }
}
