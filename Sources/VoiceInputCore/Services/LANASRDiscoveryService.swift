import Foundation

public struct DiscoveredLANNode: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let host: String
    public let port: Int

    public var baseURL: String {
        "http://\(host):\(port)/v1"
    }
}

/// Discovers local-network OpenAI/Whisper-compatible ASR servers over Bonjour (`_whisper._tcp.` / `_http._tcp.`)
/// and validates RFC1918 private LAN addresses so laptops can offload ASR to a home/office GPU workstation.
public final class LANASRDiscoveryService: NSObject, NetServiceBrowserDelegate, NetServiceDelegate, @unchecked Sendable {
    public static let shared = LANASRDiscoveryService()

    public var onNodesUpdated: (([DiscoveredLANNode]) -> Void)?

    private let browser = NetServiceBrowser()
    private var resolvingServices: [NetService] = []
    private var nodesByID: [String: DiscoveredLANNode] = [:]

    public override init() {
        super.init()
        browser.delegate = self
    }

    public func startScanning() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.nodesByID.removeAll()
            self.resolvingServices.removeAll()
            self.browser.stop()
            self.browser.searchForServices(ofType: "_whisper._tcp.", inDomain: "local.")
        }
    }

    public func stopScanning() {
        DispatchQueue.main.async { [weak self] in
            self?.browser.stop()
        }
    }

    /// Returns `true` strictly for loopback (`localhost`, `127.0.0.1`, `::1`),
    /// and valid RFC1918 private LAN IPv4 addresses (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`).
    /// Rejects non-IP hostnames like `10.1.1.1.evil.com` (fixes JD4-002 compactMap bypass).
    public static func isPrivateOrLoopbackHost(_ rawHost: String) -> Bool {
        let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]" {
            return true
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        var octets: [Int] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let val = Int(part), (0...255).contains(val) else {
                return false
            }
            octets.append(val)
        }
        if octets[0] == 10 { return true }
        if octets[0] == 127 { return true }
        if octets[0] == 192 && octets[1] == 168 { return true }
        if octets[0] == 172 && (16...31).contains(octets[1]) { return true }
        return false
    }

    public func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        service.delegate = self
        resolvingServices.append(service)
        service.resolve(withTimeout: 4.0)
    }

    public func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        resolvingServices.removeAll { $0 == service || $0.name == service.name }
        nodesByID = nodesByID.filter { $0.value.name != service.name }
        let list = nodesByID.values.sorted { $0.name < $1.name }
        onNodesUpdated?(list)
    }

    public func netServiceDidResolveAddress(_ sender: NetService) {
        guard let host = sender.hostName?.trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              !host.isEmpty, sender.port > 0 else { return }
        let node = DiscoveredLANNode(
            id: "\(host):\(sender.port)",
            name: sender.name,
            host: host,
            port: sender.port
        )
        nodesByID[node.id] = node
        let list = nodesByID.values.sorted { $0.name < $1.name }
        onNodesUpdated?(list)
    }
}
