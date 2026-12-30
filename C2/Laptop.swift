import Foundation
import Observation
import QuickLook
import Security
import UIKit

/** What the code on the laptop's screen says: c2://pair?u=<address>&c=<one-time code> */
struct Offer: Equatable {
    let base: URL, code: String
    init?(_ url: URL) {
        guard url.scheme == "c2", url.host() == "pair", let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let u = items.first(where: { $0.name == "u" })?.value, let code = items.first(where: { $0.name == "c" })?.value, !code.isEmpty,
              let base = URL(string: u), Offer.trusted(base) else { return nil }
        self.base = base
        self.code = code
    }
    /** Only an address on a private Tailscale network */
    static func trusted(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased(), ["http", "https"].contains(url.scheme), url.user() == nil else { return false }
        #if targetEnvironment(simulator)
        if host == "127.0.0.1" { return true }
        #endif
        return host.hasSuffix(".ts.net")
    }
}

/** The one laptop this phone is paired with. The key is C2's own, made when pairing, and stays in this phone's keychain. */
struct Pass: Codable, Hashable { let base: URL, key: String }

@MainActor @Observable final class Laptop {
    enum Showing { case opening, screens, away }
    private(set) var pass: Pass? = Keychain.read()
    var showing = Showing.opening
    var offered: Offer?
    var problem: String?
    var pairing = false
    var retry = 0
    /** A file being looked at */
    var file: URL?

    func pair(_ offer: Offer) async {
        problem = nil
        pairing = true
        defer { pairing = false }
        var r = URLRequest(url: offer.base.appending(path: "pair"), timeoutInterval: 15)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-c2")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try? JSONEncoder().encode(["code": offer.code, "name": UIDevice.current.name])
        struct Answer: Decodable { var key: String?; var error: String? }
        guard let (data, _) = try? await Laptop.web.data(for: r) else { problem = "Your laptop didn't answer. Check Tailscale is on, on both."; return }
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        guard let key = answer?.key else { problem = answer?.error ?? "That didn't work. Show a new code on your laptop."; return }
        let new = Pass(base: offer.base, key: key)
        guard Keychain.write(new) else { problem = "This phone couldn't save the connection. Try again."; return }
        showing = .opening
        pass = new
    }
    func forget(_ why: String? = nil) {
        Keychain.clear()
        pass = nil
        showing = .opening
        problem = why
    }
    func open(file path: String) async {
        guard let pass, path.hasPrefix("/file/"), let url = URL(string: path, relativeTo: pass.base) else { return }
        var r = URLRequest(url: url)
        r.setValue("c2=\(pass.key)", forHTTPHeaderField: "cookie")
        guard let (from, answer) = try? await Laptop.web.download(for: r), (answer as? HTTPURLResponse)?.statusCode == 200 else { return }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let to = folder.appending(path: url.lastPathComponent)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if (try? FileManager.default.moveItem(at: from, to: to)) != nil { file = to }
    }
    /** Keeps nothing on the phone, and never follows the laptop to another address */
    private static let web: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        return URLSession(configuration: c, delegate: Stay(), delegateQueue: nil)
    }()
}
private final class Stay: NSObject, URLSessionTaskDelegate {
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
}

enum Keychain {
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "c2", kSecAttrAccount: "laptop"]
    static func read() -> Pass? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(Pass.self, from: data)
    }
    static func write(_ pass: Pass) -> Bool {
        clear()
        guard let data = try? JSONEncoder().encode(pass) else { return false }
        return SecItemAdd(item.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
    static func clear() { SecItemDelete(item as CFDictionary) }
}
