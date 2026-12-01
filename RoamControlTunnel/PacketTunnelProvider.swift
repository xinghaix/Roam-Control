import Foundation
import NetworkExtension
import os

/// Local-only IPv4 packet reflector for on-device developer remote-pairing traffic.
/// Routes only 10.7.0.1/32 into the virtual interface and reflects packets back to
/// this iPhone by swapping IPv4 source and destination addresses; no traffic leaves
/// the device.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    static let defaultLocalAddress = "10.7.0.2/30"
    static let peerAddress = "10.7.0.1"
    static let peerSubnetMask = "255.255.255.255"
    /// Must NOT equal `peerAddress` ("10.7.0.1") or loopback ("127.0.0.1"): iOS
    /// `nesessionmanager` pins a host bypass route for `tunnelRemoteAddress` over the
    /// physical interface (`en0` / `pdp_ip0`). Using RFC 5737 TEST-NET-1 `192.0.2.1`
    /// ensures neither `10.7.0.1/32` nor `lo0` is ever hijacked outside `utun`.
    static let tunnelRemoteAddress = "192.0.2.1"

    private let runningState = OSAllocatedUnfairLock(initialState: false)

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        let providerConfiguration = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
        let configuredAddress = (options?["localAddress"] as? String)
            ?? (providerConfiguration?["localAddress"] as? String)
            ?? Self.defaultLocalAddress

        guard let (address, subnetMask) = Self.parseLocalAddress(configuredAddress) else {
            completionHandler(NSError(
                domain: "RoamControlTunnelConfiguration",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "Invalid local tunnel IPv4 CIDR address: \(configuredAddress)"
                ]
            ))
            return
        }

        let ipv4Settings = NEIPv4Settings(addresses: [address], subnetMasks: [subnetMask])
        ipv4Settings.includedRoutes = [
            NEIPv4Route(destinationAddress: Self.peerAddress, subnetMask: Self.peerSubnetMask)
        ]

        let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: Self.tunnelRemoteAddress)
        networkSettings.ipv4Settings = ipv4Settings
        networkSettings.mtu = 1500

        setTunnelNetworkSettings(networkSettings) { [weak self] error in
            if let error {
                completionHandler(error)
                return
            }
            guard let self else {
                completionHandler(nil)
                return
            }
            self.runningState.withLock { $0 = true }
            self.reflectPackets()
            completionHandler(nil)
        }
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        runningState.withLock { $0 = false }
        completionHandler()
    }

    private func reflectPackets() {
        packetFlow.readPackets { [weak self] packets, protocols in
            guard let self else { return }
            let isRunning = self.runningState.withLock { $0 }
            guard isRunning else { return }

            var reflectedPackets: [Data] = []
            var reflectedProtocols: [NSNumber] = []
            reflectedPackets.reserveCapacity(packets.count)
            reflectedProtocols.reserveCapacity(packets.count)

            for index in packets.indices
            where protocols.indices.contains(index) && protocols[index].int32Value == AF_INET {
                guard let reflected = Self.reflectIPv4Packet(packets[index]) else { continue }
                reflectedPackets.append(reflected)
                reflectedProtocols.append(protocols[index])
            }

            if !reflectedPackets.isEmpty {
                self.packetFlow.writePackets(reflectedPackets, withProtocols: reflectedProtocols)
            }
            self.reflectPackets()
        }
    }

    /// Swaps the 4-byte IPv4 source and destination addresses in-place.
    /// IPv4 header and TCP/UDP pseudo-header checksums are invariant under
    /// swapping src and dst words because 16-bit one's-complement addition commutes.
    static func reflectIPv4Packet(_ packet: Data) -> Data? {
        guard packet.count >= 20 else { return nil }
        let firstByte = packet[packet.startIndex]
        let version = firstByte >> 4
        let headerLength = Int(firstByte & 0x0F) * 4
        guard version == 4, headerLength >= 20, headerLength <= packet.count else { return nil }

        let dstFirstOctet = packet[packet.startIndex + 16]
        // Ignore multicast (224.0.0.0/4) and limited broadcast (255.255.255.255) noise.
        guard dstFirstOctet < 224 else { return nil }

        var modified = packet
        modified.withUnsafeMutableBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            let bytes = base.assumingMemoryBound(to: UInt8.self)
            for offset in 0..<4 {
                let sourceByte = bytes[12 + offset]
                bytes[12 + offset] = bytes[16 + offset]
                bytes[16 + offset] = sourceByte
            }
        }
        return modified
    }

    static func parseLocalAddress(_ rawValue: String) -> (address: String, subnetMask: String)? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let prefix = Int(parts[1]), (1...32).contains(prefix) else {
            return nil
        }

        let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        let numbers = octets.compactMap { Int($0) }
        guard
            numbers.count == 4,
            numbers.allSatisfy({ (0...255).contains($0) }),
            (1...223).contains(numbers[0]),
            numbers[0] != 127,
            numbers != [10, 7, 0, 1]
        else { return nil }

        let addressValue = numbers.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let maskValue: UInt32 = prefix == 32 ? UInt32.max : (UInt32.max << (32 - prefix))
        if prefix < 31 {
            let hostBits = addressValue & ~maskValue
            if hostBits == 0 || hostBits == ~maskValue {
                return nil
            }
        }

        let normalizedIP = numbers.map(String.init).joined(separator: ".")
        let subnetMask = [24, 16, 8, 0]
            .map { String((maskValue >> $0) & 0xFF) }
            .joined(separator: ".")
        return (normalizedIP, subnetMask)
    }
}
