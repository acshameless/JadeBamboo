import Darwin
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

/// Discovers local-network OpenAI/Whisper-compatible ASR servers over Bonjour (`_whisper._tcp.`)
/// and validates resolved numeric RFC1918 private LAN / loopback IP addresses so laptops can safely
/// offload ASR to a home/office GPU workstation without SSRF or `.local` hostname mismatch.
public final class LANASRDiscoveryService: NSObject, NetServiceBrowserDelegate, NetServiceDelegate, @unchecked Sendable {
    public static let shared = LANASRDiscoveryService()

    public var onNodesUpdated: (([DiscoveredLANNode]) -> Void)?

    private let browser = NetServiceBrowser()
    private var resolvingServices: [NetService] = []
    private var nodesByID: [String: DiscoveredLANNode] = [:]
    private var observers: [UUID: ([DiscoveredLANNode]) -> Void] = [:]

    public override init() {
        super.init()
        browser.delegate = self
    }

    @discardableResult
    public func addObserver(_ handler: @escaping ([DiscoveredLANNode]) -> Void) -> UUID {
        let id = UUID()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.observers[id] = handler
            let list = self.nodesByID.values.sorted { $0.name < $1.name }
            if !list.isEmpty {
                handler(list)
            }
        }
        return id
    }

    public func removeObserver(_ id: UUID) {
        DispatchQueue.main.async { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }

    public func startScanning() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.nodesByID.removeAll()
            for svc in self.resolvingServices {
                svc.stop()
                svc.delegate = nil
            }
            self.resolvingServices.removeAll()
            self.browser.stop()
            self.browser.searchForServices(ofType: "_whisper._tcp.", inDomain: "local.")
        }
    }

    public func stopScanning() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.browser.stop()
            for svc in self.resolvingServices {
                svc.stop()
                svc.delegate = nil
            }
            self.resolvingServices.removeAll()
        }
    }

    /// Returns `true` strictly for loopback (`localhost`, `127.0.0.1`, `::1`),
    /// and valid RFC1918 private LAN IPv4 addresses (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`).
    /// Rejects non-IP hostnames like `10.1.1.1.evil.com`, octal leading-zero forms, and cloud link-local `169.254.0.0/16`.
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
            guard !part.isEmpty,
                  part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  (part.count == 1 || !part.hasPrefix("0")),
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

    /// Returns `true` if the host is a cloud metadata / link-local SSRF target (`169.254.0.0/16` or `fe80::/10` / `metadata.google.internal`).
    public static func isBlockedLinkLocalOrMetadataHost(_ rawHost: String) -> Bool {
        let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host == "metadata.google.internal" || host == "metadata" {
            return true
        }
        if host.hasPrefix("169.254.") || host.hasPrefix("fe80:") || host.hasPrefix("[fe80:") {
            return true
        }
        return false
    }

    private static func resolveValidatedIPv4(from addresses: [Data]?) -> String? {
        guard let addresses else { return nil }
        for addrData in addresses {
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result: Int32 = addrData.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return -1 }
                let sockaddrPtr = base.assumingMemoryBound(to: sockaddr.self)
                guard sockaddrPtr.pointee.sa_family == sa_family_t(AF_INET) else { return -1 }
                return getnameinfo(
                    sockaddrPtr,
                    socklen_t(addrData.count),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
            }
            if result == 0 {
                let ip = String(cString: hostname)
                if isPrivateOrLoopbackHost(ip) {
                    return ip
                }
            }
        }
        return nil
    }

    private func notifyListeners() {
        let list = nodesByID.values.sorted { $0.name < $1.name }
        onNodesUpdated?(list)
        for handler in observers.values {
            handler(list)
        }
    }

    public func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        service.delegate = self
        resolvingServices.append(service)
        service.resolve(withTimeout: 4.0)
    }

    public func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        service.delegate = nil
        resolvingServices.removeAll { $0 == service || $0.name == service.name }
        nodesByID = nodesByID.filter { $0.value.name != service.name }
        notifyListeners()
    }

    public func netServiceDidResolveAddress(_ sender: NetService) {
        defer {
            sender.delegate = nil
            resolvingServices.removeAll { $0 == sender }
        }
        guard sender.port > 0,
              let resolvedIP = Self.resolveValidatedIPv4(from: sender.addresses) else {
            AppLogger.asr.warning("Rejected Bonjour LAN node '\(sender.name, privacy: .private)' (no validated RFC1918 IPv4 address)")
            return
        }
        let node = DiscoveredLANNode(
            id: "\(resolvedIP):\(sender.port)",
            name: sender.name,
            host: resolvedIP,
            port: sender.port
        )
        nodesByID[node.id] = node
        notifyListeners()
    }

    public func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        sender.delegate = nil
        resolvingServices.removeAll { $0 == sender }
        AppLogger.asr.debug("Bonjour resolve failed for '\(sender.name, privacy: .private)': \(errorDict, privacy: .public)")
    }
}
