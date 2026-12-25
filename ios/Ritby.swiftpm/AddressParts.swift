import Foundation

/// "Ekvägen 12 B" is "Ekvägen " and "12 B": the number is what tells one sheet from the next.
nonisolated struct AddressParts: Equatable {
    var street: String
    var number: String

    init(_ address: String) {
        let digit = address.firstIndex { $0.isNumber }
        // "1:a Långgatan 3" begins with a number that belongs to the street.
        guard let digit, digit != address.startIndex else {
            (street, number) = (address, "")
            return
        }
        street = String(address[..<digit])
        number = String(address[digit...])
    }

    /// "Ekvägen 12", or "Ekvägen " when the number is not known, ready to be written after. Out in the country the map
    /// answers with a whole row of them, "70–80", and that is no number to put on a plan.
    static func found(street: String?, number: String?) -> String? {
        guard let street = street?.trimmingCharacters(in: .whitespaces), !street.isEmpty else { return nil }
        let isOne = number?.contains { "–-,;".contains($0) } == false
        return "\(street) \(isOne ? number ?? "" : "")"
    }
}
