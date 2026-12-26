import Foundation

// The web's own routes, the ones its pages ask: the office's plans, and old drawings that become new ones. They want
// the cookie that WebAccess sees to. Foundation only, for the same reason as RitbyAPI.

/// One picture at the office as /api/images tells of it: a plan, a scan or an original.
nonisolated struct ImageRow: Decodable, Hashable {
    var id: Int
    var filePath: String
    var createdAt: String
    var savedAt: String?
    var sourceId: Int?
    var version: String?
    var label: String?
    var floor: String?
    /// Only told of by a web that has `kind=library`.
    var isBegun: Bool?

    enum CodingKeys: String, CodingKey {
        case id, version, label
        case filePath = "file_path", createdAt = "created_at", savedAt = "saved_at"
        case sourceId = "source_upload_id", floor = "floor_label", isBegun = "is_begun"
    }

    enum Size: String { case thumb, full }
    static func address(of id: Int, _ size: Size, version: String? = nil) -> String {
        "/api/image?id=\(id)&variant=\(size.rawValue)" + (version.map { "&v=\($0)" } ?? "")
    }
}

/// A plan that has been drawn from an old drawing, and that nobody has approved yet.
nonisolated struct Drawn: Codable, Hashable {
    var id: Int
    var filePath: String
}

/// The floors of one house are told apart, and kept together, by this. The lowest is number 0.
nonisolated struct FloorGroup: Codable, Hashable {
    /// Twelve hexadecimal digits, the same for the whole house.
    var run: String
    var position: Int
    var total: Int
}

/// What the web says while it draws.
nonisolated enum DrawingNews {
    /// "Ritar om planritningen".
    case says(String)
    /// The original as it lies on the finished sheet, to compare with.
    case done(Drawn, before: Data?)
    case failed(String)
}

nonisolated extension RitbyAPI {
    // MARK: - The way in

    /// A phone with a login of its own is lent the cookie that the web's pages have. Says for how long.
    func borrowSession() async throws -> Date {
        nonisolated struct Answer: Decodable { var expiresAt: Date }
        let answer: Answer = try decode(await call("POST", "/api/app/v1/session"))
        return answer.expiresAt
    }

    /// "admin" or "user". Only an administrator may take away finished plans.
    func role() async throws -> String? {
        nonisolated struct Answer: Decodable { var role: String? }
        let answer: Answer = try decode(await call("GET", "/api/auth/session"))
        return answer.role
    }

    /// Nil when the office has none to count down from.
    func creditsLeft() async throws -> Int? {
        nonisolated struct Answer: Decodable {
            nonisolated struct Standing: Decodable { var ofMonth: Int, saved: Int, bought: Int }
            var standing: Standing?
        }
        let answer: Answer = try decode(await call("GET", "/api/office/account"))
        return answer.standing.map { $0.ofMonth + $0.saved + $0.bought }
    }

    // MARK: - The office's plans

    private static let mostAtATime = 500

    /// Everything that is finished, and what is approved and not finished, the newest first.
    func finishedPlans() async throws -> [ImageRow] {
        var rows: [ImageRow] = []
        do {
            while true {
                let page = try await images("kind=library" + (rows.last.map { "&before=\($0.id)" } ?? ""))
                rows += page
                if page.count < Self.mostAtATime { return rows }
            }
        } catch let failure as APIFailure where failure.status == 400 && rows.isEmpty {
            // A web from before `library` and `before`.
            return try await images("kind=generated&saved=1")
        }
    }

    /// Only for a web that has no /api/app/v1/scans.
    func scansAsBefore() async throws -> [ImageRow] { try await images("kind=scans") }

    /// The number of the newest scan on such a web, 0 when it has none. Nil when it cannot tell.
    func newestScanAsBefore() async throws -> Int? {
        do {
            return try await images("kind=scans", atMost: 1).first?.id ?? 0
        } catch let failure as APIFailure where !failure.needsLogin {
            return nil
        }
    }

    /// The scan on such a web that is this very one, among those that have come after `newest`. It keeps no id from the phone,
    /// but the doors, the windows and the rooms are there to the millimetre. `isSure` when all of them could be looked at.
    /// Nil when this scan has nothing to know it by.
    func scanAsBefore(like scan: ScanPlan, after newest: Int) async throws -> (plan: Int?, isSure: Bool)? {
        let marks = SheetMarks(scan)
        guard !marks.isEmpty else { return nil }
        var isSure = true
        for row in try await images("kind=scans", atMost: 50) where row.id > newest {
            var question = URLComponents()
            question.path = "/api/floorplan-document"
            question.queryItems = [URLQueryItem(name: "imageId", value: "\(row.id)"), URLQueryItem(name: "imagePath", value: row.filePath)]
            do {
                let sheet: SheetMarks.Answer = try decode(await call("GET", question.string!))
                if marks.areOn(SheetMarks(sheet.sourceDocument ?? sheet.document)) { return (row.id, true) }
            } catch let failure as APIFailure where !failure.needsLogin {
                isSure = false
            }
        }
        return (nil, isSure)
    }

    /// The plan that came from this original, when the answer itself was lost on the way.
    func drawn(from original: Int) async throws -> Drawn? {
        try await images("kind=generated", atMost: 60).first { $0.sourceId == original }.map { Drawn(id: $0.id, filePath: $0.filePath) }
    }

    private func images(_ question: String, atMost limit: Int = mostAtATime) async throws -> [ImageRow] {
        nonisolated struct Answer: Decodable { var items: [ImageRow] }
        let answer: Answer = try decode(await call("GET", "/api/images?\(question)&limit=\(limit)", patience: 30))
        return answer.items
    }

    /// Nil takes the address away. Give the originals too: they are found by the same address.
    func setAddress(_ address: String?, of ids: [Int]) async throws {
        nonisolated struct Question: Encodable {
            var ids: [Int], label: String?
            // Null has to be written out.
            func encode(to encoder: any Encoder) throws {
                var fields = encoder.container(keyedBy: Key.self)
                try fields.encode(ids, forKey: .ids)
                try fields.encode(label, forKey: .label)
            }
            enum Key: CodingKey { case ids, label }
        }
        _ = try await call("POST", "/api/image-label", body: JSONEncoder().encode(Question(ids: ids, label: address)))
    }

    /// For an administrator. A scan that this phone has sent goes with `delete(_ scan:)`.
    func deletePlan(_ id: Int, _ filePath: String) async throws {
        nonisolated struct Question: Encodable { var id: Int, filePath: String }
        _ = try await call("POST", "/api/admin/delete-image", body: JSONEncoder().encode(Question(id: id, filePath: filePath)))
    }

    // MARK: - An old drawing becomes a new one

    /// Stores the picture among the office's originals. JPEG, PNG or WebP, at most four million bytes.
    func storeOriginal(_ picture: Data) async throws -> Int {
        nonisolated struct Answer: Decodable {
            nonisolated struct Item: Decodable { var id: Int }
            var item: Item
        }
        var form = Form()
        form.add("file", picture, named: "ritning.jpg", type: "image/jpeg")
        let answer: Answer = try decode(await call("POST", "/api/upload", body: form.finished, type: form.type, patience: 60))
        return answer.item.id
    }

    /// Asks for a new plan and follows the work, which takes a minute or two. Ends without `done` or `failed` when the
    /// line was cut: the web draws on all the same, and `drawn(from:)` finds the plan. Never asked twice by itself.
    func draw(_ picture: Data, original: Int, group: FloorGroup? = nil, comment: String? = nil, address: String? = nil, note: String? = nil) -> AsyncThrowingStream<DrawingNews, any Error> {
        var form = Form()
        form.add("file", picture, named: "ritning.jpg", type: "image/jpeg")
        form.add("sourceImageId", "\(original)")
        if let comment { form.add("feedback", comment) }
        // A web that is older than these leaves them unread.
        if let group, let words = try? JSONEncoder().encode(group) { form.add("floorGroup", String(decoding: words, as: UTF8.self)) }
        if let address { form.add("address", address) }
        if let note { form.add("pictureNote", note) }
        var question = request("POST", "/api/convert")
        question.setValue(form.type, forHTTPHeaderField: "Content-Type")
        question.httpBody = form.finished
        // As long as the web may take. It is silent for most of the time.
        question.timeoutInterval = 330

        return AsyncThrowingStream { [question] news in
            let work = Task {
                do {
                    let (bytes, response) = try await Self.session.bytes(for: question, delegate: followed)
                    guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
                        var words = Data()
                        for try await byte in bytes.prefix(20_000) { words.append(byte) }
                        throw refusal(in: words, response as! HTTPURLResponse)
                    }
                    for try await line in bytes.lines where line.hasPrefix("data:") {
                        if let heard = Self.heard(line.dropFirst(5)) { news.yield(heard) }
                    }
                    news.finish()
                } catch {
                    news.finish(throwing: error)
                }
            }
            news.onTermination = { _ in work.cancel() }
        }
    }

    private static func heard(_ line: Substring) -> DrawingNews? {
        nonisolated struct Event: Decodable {
            var type: String, message: String?
            var savedImageId: Int?, savedImagePath: String?, compareBefore: String?
        }
        guard let event = try? JSONDecoder().decode(Event.self, from: Data(line.utf8)) else { return nil }
        switch event.type {
        case "status": return event.message.map(DrawingNews.says)
        case "error": return .failed(event.message ?? "Kunde inte bearbeta bilden.")
        case "done":
            guard let id = event.savedImageId, let path = event.savedImagePath else { return nil }
            // "data:image/jpeg;base64,…"
            let before = event.compareBefore?.split(separator: ",").last.flatMap { Data(base64Encoded: String($0)) }
            return .done(Drawn(id: id, filePath: path), before: before)
        default: return nil
        }
    }

    /// Approved and finished at once, so that it lies under Planritningar for the whole office.
    func approve(_ plan: Drawn) async throws {
        try await answer(plan, "approve")
        nonisolated struct Question: Encodable { var imageId: Int, filePath: String }
        _ = try await call("POST", "/api/save-generation", body: JSONEncoder().encode(Question(imageId: plan.id, filePath: plan.filePath)))
    }

    /// Takes the plan away at the office. The comment goes along when it is drawn again, see `draw`.
    func sendBack(_ plan: Drawn, comment: String) async throws {
        try await answer(plan, "reject", comment)
    }

    private func answer(_ plan: Drawn, _ action: String, _ comment: String? = nil) async throws {
        nonisolated struct Question: Encodable { var action: String, imageId: Int, filePath: String, comment: String? }
        let question = Question(action: action, imageId: plan.id, filePath: plan.filePath, comment: comment)
        _ = try await call("POST", "/api/review-generation", body: JSONEncoder().encode(question))
    }
}

/// A form with files in it, as a browser sends one.
nonisolated struct Form {
    private let boundary = "ritby-\(UUID().uuidString)"
    private var parts = Data()

    var type: String { "multipart/form-data; boundary=\(boundary)" }
    var finished: Data { parts + Data("--\(boundary)--\r\n".utf8) }

    mutating func add(_ name: String, _ words: String) {
        parts += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(words)\r\n".utf8)
    }

    mutating func add(_ name: String, _ file: Data, named fileName: String, type: String) {
        parts += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(fileName)\"\r\nContent-Type: \(type)\r\n\r\n".utf8)
        parts += file + Data("\r\n".utf8)
    }
}

/// What a scan can be known by on a web that keeps no id for it: how wide its doors and windows are in millimetres, and what
/// its rooms are called.
private nonisolated struct SheetMarks {
    nonisolated struct Answer: Decodable { var document: Sheet, sourceDocument: Sheet? }
    nonisolated struct Sheet: Decodable {
        nonisolated struct Thing: Decodable { var type: String, width: Double?, text: String? }
        nonisolated struct Scale: Decodable { var pxPerMeter: Double }
        var objects: [Thing]
        var scale: Scale?
    }

    private var doors: [Int], windows: [Int], rooms: [String]
    private var count: Int { doors.count + windows.count + rooms.count }
    var isEmpty: Bool { count == 0 }

    init(_ scan: ScanPlan) {
        func width(_ opening: ScanPlan.Opening) -> Int { Int((opening.width * 1000).rounded()) }
        (doors, windows, rooms) = (scan.doors.map(width), scan.windows.map(width), scan.rooms.map { Self.written($0.name) })
    }

    init(_ sheet: Sheet) {
        func widths(_ type: String) -> [Int] {
            sheet.objects.filter { $0.type == type }.compactMap(\.width).map { Int(($0 / (sheet.scale?.pxPerMeter ?? 1) * 1000).rounded()) }
        }
        (doors, windows) = (widths("door"), widths("window"))
        rooms = sheet.objects.filter { $0.type == "roomLabel" }.compactMap(\.text).map(Self.written)
    }

    private static func written(_ name: String) -> String { name.uppercased(with: Locale(identifier: "sv_SE")) }

    /// Everything on the sheet is this scan's. The web may have left out some of it, but never most.
    func areOn(_ sheet: SheetMarks) -> Bool {
        func isPart(_ sheet: [Int], of mine: [Int]) -> Bool {
            var left = mine
            return sheet.allSatisfy { width in
                guard let same = left.firstIndex(where: { abs($0 - width) <= 3 }) else { return false }
                left.remove(at: same)
                return true
            }
        }
        return sheet.count * 2 > count && isPart(sheet.doors, of: doors) && isPart(sheet.windows, of: windows)
            && sheet.rooms.allSatisfy(rooms.contains)
    }
}
