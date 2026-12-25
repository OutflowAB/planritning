import CoreLocation
import SwiftUI

/// Where the address is written, or put right. What is written is what will stand on the plan.
struct AddressView: View {
    @State var address: String
    let onDone: (String) -> Void

    @State private var suggestions: AddressSuggestions
    @FocusState private var isWriting: Bool
    @Environment(\.dismiss) private var dismiss

    init(address: String, near place: CLLocation?, onDone: @escaping (String) -> Void) {
        _address = State(initialValue: address)
        _suggestions = State(initialValue: AddressSuggestions(near: place))
        self.onDone = onDone
    }

    var body: some View {
        NavigationStack {
            RitbyPage {
                TextField("Adress", text: $address, prompt: .hint("Ekvägen 12"))
                    .textContentType(.streetAddressLine1)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($isWriting)
                    .onSubmit(done)
                    .modifier(RitbyField(isActive: isWriting))
                VStack(spacing: 0) {
                    ForEach(suggestions.found.filter { $0 != written }, id: \.self) { place in
                        Button {
                            address = place
                            done()
                        } label: {
                            Text(place)
                                .font(.body)
                                .foregroundStyle(Color.ritbyInk)
                                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(Color.ritbyGlass)
                    }
                }
                .padding(EdgeInsets(top: 8, leading: 18, bottom: 0, trailing: 18))
                Spacer(minLength: 0)
            }
            .navigationTitle("Adress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Klar", action: done).fontWeight(.semibold) }
            }
        }
        .tint(Color.ritbyInk)
        .presentationDetents([.medium, .large])
        .presentationBackground { RitbyGround() }
        .onAppear { isWriting = true }
        .onChange(of: address, initial: true) { suggestions.look(for: address) }
    }

    /// No longer than the web keeps.
    private var written: String { String(address.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) }

    private func done() {
        onDone(written)
        dismiss()
    }
}
