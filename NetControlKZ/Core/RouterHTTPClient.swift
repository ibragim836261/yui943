import Foundation

struct RouterHTTPResponse {
    let status: Int
    let data: Data
    /// Header names are lower-cased.
    let headers: [String: String]

    func header(_ name: String) -> String? {
        return headers[name.lowercased()]
    }

    var text: String {
        return String(decoding: data, as: UTF8.self)
    }
}

/// Answers HTTP Basic/Digest challenges and (only when the user allowed it) self-signed
/// HTTPS certificates. Credentials are sent exclusively to the configured router host.
final class RouterSessionDelegate: NSObject, URLSessionTaskDelegate {
    private let host: String
    private let username: String
    private let password: String
    private let trustSelfSigned: Bool

    init(host: String, username: String, password: String, trustSelfSigned: Bool) {
        self.host = host.lowercased()
        self.username = username
        self.password = password
        self.trustSelfSigned = trustSelfSigned
        super.init()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        let method = space.authenticationMethod
        let sameHost = space.host.lowercased() == host

        if method == NSURLAuthenticationMethodServerTrust {
            if trustSelfSigned, sameHost, let trust = space.serverTrust {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
            return
        }

        if method == NSURLAuthenticationMethodHTTPBasic || method == NSURLAuthenticationMethodHTTPDigest {
            if challenge.previousFailureCount == 0, sameHost, !username.isEmpty {
                let credential = URLCredential(user: username, password: password, persistence: .forSession)
                completionHandler(.useCredential, credential)
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
            return
        }

        completionHandler(.performDefaultHandling, nil)
    }
}

/// Small URLSession wrapper shared by all router drivers. It returns every HTTP status
/// to the caller instead of throwing, so drivers can interpret 401/404 themselves.
final class RouterHTTPClient {
    let baseURL: URL
    private let session: URLSession
    private let delegate: RouterSessionDelegate

    init(baseURL: URL, username: String, password: String,
         trustSelfSignedCertificate: Bool, timeout: TimeInterval = 12) {
        self.baseURL = baseURL
        self.delegate = RouterSessionDelegate(host: baseURL.host ?? "", username: username,
                                              password: password, trustSelfSigned: trustSelfSignedCertificate)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.waitsForConnectivity = false
        configuration.httpCookieAcceptPolicy = .always
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    func send(path: String, method: String = "GET", query: [URLQueryItem] = [],
              headers: [String: String] = [:], body: Data? = nil) async throws -> RouterHTTPResponse {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw RouterAPIError.invalidAddress
        }
        components.path = path
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw RouterAPIError.invalidAddress }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json, text/html;q=0.8, */*;q=0.5", forHTTPHeaderField: "Accept")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let body = body {
            request.httpBody = body
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw RouterAPIError.invalidResponse }

        var lowered: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let name = key as? String, let text = value as? String {
                lowered[name.lowercased()] = text
            }
        }
        return RouterHTTPResponse(status: http.statusCode, data: data, headers: lowered)
    }
}
