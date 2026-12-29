import Darwin
import Foundation
import Network

/// The network that the phone is in, for a frame whose name nobody answers to: names in .local are asked of everybody at once, and such a
/// question gets lost easily, or a router keeps it back. A number needs none of that.
struct HomeNetwork: Sendable {
    /// What came of knocking at one address.
    enum Knock: Sendable {
        case open
        /// Somebody is there, and does not take it.
        case closed
        case silent
    }

    /// Where a frame could be, the nearest first; none without Wi-Fi.
    var addresses: @Sendable () -> [FrameAddress]
    /// Opens a connection, sends nothing, and closes it. For so long at most.
    var knock: @Sendable (FrameAddress, Duration) async -> Knock

    static let none = HomeNetwork(addresses: { [] }, knock: { _, _ in .silent })
    static let wifi = HomeNetwork(addresses: { own().map { addresses($0.number, $0.mask) } ?? [] }, knock: { await knock($0, $1) })

    // MARK: Which addresses

    /// More are not looked through: 1024 with the network's own two, as many as a mask of 22 bits leaves.
    static let most: UInt32 = 1024

    /// All others in the network of this number, the nearest first: a router mostly gives them out one after the other. Of a larger network
    /// only the part around it.
    static func addresses(_ own: UInt32, _ mask: UInt32) -> [FrameAddress] {
        guard isPrivate(own), mask != 0, ~mask & (~mask &+ 1) == 0 else { return [] }
        let first = own & mask, last = first | ~mask
        // The network's own number and the one that means everybody. Two or fewer hold nobody else.
        guard last - first >= 3 else { return [] }
        let part = max(mask, ~(most - 1)), from = max(first + 1, own & part), to = min(last - 1, own | ~part)
        return (from...to).filter { $0 != own }
            .sorted { distance($0, own) < distance($1, own) }
            .map { FrameAddress(host: text($0)) }
    }

    private static func distance(_ one: UInt32, _ other: UInt32) -> UInt32 { one > other ? (one - other) * 2 : (other - one) * 2 + 1 }

    /// The ranges of RFC 1918, for which Info.plist allows plain http.
    static func isPrivate(_ number: UInt32) -> Bool {
        number >> 24 == 10 || number >> 20 == 0xAC1 || number >> 16 == 0xC0A8
    }

    static func text(_ number: UInt32) -> String {
        [24, 16, 8, 0].map { String(number >> UInt32($0) & 255) }.joined(separator: ".")
    }

    /// The phone's own number in its Wi-Fi, and the mask. Not mobile data ("pdp_ip"), and no VPN ("utun", "ipsec"): only "en" are its own.
    private static func own() -> (number: UInt32, mask: UInt32)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let list else { return nil }
        defer { freeifaddrs(list) }
        var found: [(name: String, number: UInt32, mask: UInt32)] = []
        for one in sequence(first: list, next: { $0.pointee.ifa_next }) {
            let flags = Int32(bitPattern: one.pointee.ifa_flags), name = String(cString: one.pointee.ifa_name)
            guard name.hasPrefix("en"), flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  let address = one.pointee.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
                  let mask = one.pointee.ifa_netmask else { continue }
            // By the address alone: the mask may come without a family.
            let own = number(bytes(address))
            if isPrivate(own) { found.append((name: name, number: own, mask: number(bytes(mask)))) }
        }
        // "en0" is the Wi-Fi.
        return found.min { $0.name < $1.name }.map { (number: $0.number, mask: $0.mask) }
    }

    private static func bytes(_ address: UnsafeMutablePointer<sockaddr>) -> [UInt8] {
        Array(UnsafeRawBufferPointer(start: address, count: Int(address.pointee.sa_len)))
    }

    /// Of a sockaddr_in: the four bytes after length, family and port. A mask may be cut off where only zeros follow.
    static func number(_ bytes: [UInt8]) -> UInt32 {
        (4..<8).reduce(0) { $0 << 8 | ($1 < bytes.count ? UInt32(bytes[$1]) : 0) }
    }

    // MARK: Is somebody there

    private static let queue = DispatchQueue(label: "HomeNetwork")

    private static func knock(_ address: FrameAddress, _ limit: Duration) async -> Knock {
        guard let number = UInt16(exactly: address.port), let port = NWEndpoint.Port(rawValue: number) else { return .silent }
        let way = NWParameters.tcp
        way.prohibitedInterfaceTypes = [.cellular]
        let connection = NWConnection(host: NWEndpoint.Host(address.host), port: port, using: way)
        defer { connection.cancel() }
        let time = Double(limit.components.seconds) + Double(limit.components.attoseconds) / 1e18
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (turn: CheckedContinuation<Knock, Never>) in
                let answer = Once(turn)
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready: answer.say(.open)
                    // iOS would wait here until something changes. Nobody else does.
                    case .waiting(let error), .failed(let error): answer.say(error == .posix(.ECONNREFUSED) ? .closed : .silent)
                    case .cancelled: answer.say(.silent)
                    default: break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + time) { answer.say(.silent) }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    /// Only the first word counts.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var turn: CheckedContinuation<Knock, Never>?

        init(_ turn: CheckedContinuation<Knock, Never>) { self.turn = turn }

        func say(_ knock: Knock) {
            lock.lock()
            let turn = self.turn
            self.turn = nil
            lock.unlock()
            turn?.resume(returning: knock)
        }
    }
}

/// Knocks at every address, some at a time, and once more where nobody said anything: the frame may take half a second, and what it says
/// may get lost.
@MainActor
final class NetworkScan {
    nonisolated static let width = 96
    /// How long each is waited for, in the first round and in the second. On a link with round trips of half a second the first one is
    /// enough to look for the address and to connect. The second one also when iOS has to ask twice: it does so after a second.
    /// 510 addresses are six times `width`: 17.4 s at most.
    nonisolated static let limits: [Duration] = [.milliseconds(1200), .milliseconds(1700)]

    /// Both rounds are over.
    private(set) var isOver = false
    private var open: [FrameAddress] = []
    private var work: Task<Void, Never>?

    init(_ addresses: [FrameAddress], _ network: HomeNetwork) {
        let knock = network.knock
        work = Task { [weak self] in
            var rest = addresses
            for limit in NetworkScan.limits where !rest.isEmpty {
                rest = await NetworkScan.round(rest, limit, knock) { [weak self] address in await self?.isOpen(address) }
                if Task.isCancelled { return }
            }
            self?.isOver = true
        }
    }

    /// Those where something has taken the connection since the last call. Whether it is a frame nobody knows yet.
    func takeOpen() -> [FrameAddress] {
        defer { open = [] }
        return open
    }

    func stop() {
        work?.cancel()
        open = []
    }

    private func isOpen(_ address: FrameAddress) { open.append(address) }

    /// Returns those that said nothing, in their order.
    private nonisolated static func round(_ addresses: [FrameAddress], _ limit: Duration,
                                          _ knock: @escaping @Sendable (FrameAddress, Duration) async -> HomeNetwork.Knock,
                                          _ found: @escaping @Sendable (FrameAddress) async -> Void) async -> [FrameAddress] {
        await withTaskGroup(of: (at: Int, knock: HomeNetwork.Knock).self) { group in
            var next = 0, silent: [Int] = []
            while next < min(width, addresses.count) {
                let at = next, address = addresses[at]
                group.addTask { (at: at, knock: await knock(address, limit)) }
                next += 1
            }
            while let answer = await group.next() {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                switch answer.knock {
                case .open: await found(addresses[answer.at])
                case .closed: break
                case .silent: silent.append(answer.at)
                }
                if next < addresses.count {
                    let at = next, address = addresses[at]
                    group.addTask { (at: at, knock: await knock(address, limit)) }
                    next += 1
                }
            }
            return silent.sorted().map { addresses[$0] }
        }
    }
}
