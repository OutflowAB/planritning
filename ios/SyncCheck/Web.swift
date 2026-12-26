import Foundation

/// Answers instead of the web, and remembers what it was asked.
nonisolated final class Web: URLProtocol, @unchecked Sendable {
    nonisolated struct Call { var method: String, path: String, body: Data, token: String? }
    nonisolated struct Answer {
        var status = 200
        var json = "{}"
        var headers: [String: String] = [:]
        /// The call went out, and this came instead of an answer.
        var lost: URLError.Code?
        var isNever = false
        /// The answer came, and then the line was cut.
        var cut: URLError.Code?
        static func no(_ status: Int, _ code: String, _ headers: [String: String] = [:]) -> Answer {
            Answer(status: status, json: #"{"code":"\#(code)","message":"\#(code)"}"#, headers: headers)
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored: [Call] = []
    /// Nil is no network.
    nonisolated(unsafe) static var answer: @Sendable (Call) -> Answer? = { _ in nil }
    static var calls: [Call] { lock.withLock { stored } }
    static func forgetCalls() { lock.withLock { stored = [] } }
    /// The address the web was last given for a plan. Read as values: the order of the keys is not the same every time.
    static func address(given plan: Int) -> String? {
        struct Given: Decodable { var ids: [Int], label: String }
        guard let call = calls.last(where: { $0.path == "/api/image-label" }), let given = try? JSONDecoder().decode(Given.self, from: call.body) else { return nil }
        return given.ids == [plan] ? given.label : nil
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host?.hasSuffix("ritby.test") == true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var piece = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&piece, maxLength: piece.count), count > 0 { body.append(contentsOf: piece[..<count]) }
            stream.close()
        }
        let path = request.url!.path + (request.url!.query.map { "?\($0)" } ?? "")
        let call = Call(method: request.httpMethod ?? "", path: path, body: body, token: request.value(forHTTPHeaderField: "Authorization"))
        Self.lock.withLock { Self.stored.append(call) }
        let answer = Self.answer(call)
        if answer?.isNever == true { return }
        guard let answer, answer.lost == nil else {
            client?.urlProtocol(self, didFailWithError: URLError(answer?.lost ?? .notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.json.utf8))
        guard let cut = answer.cut else {
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        // Time for what has come to be read.
        Thread.sleep(forTimeInterval: 0.1)
        client?.urlProtocol(self, didFailWithError: URLError(cut))
    }
}
