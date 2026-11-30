#!/usr/bin/env python3
"""Offline unit tests for built-in PacketTunnel CIDR validation, IPv4 reflection, and proxy plugins."""

from pathlib import Path
import json
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

# 1. Verify ProxyPlugins (Plan A) files and syntax.
surge = (ROOT / "ProxyPlugins/Surge/RoamControl-Tunnel.sgmodule").read_text()
assert "tun-included-routes = %INSERT% 10.7.0.1/32" in surge
assert "10.7.0.1 = reflect" in surge
assert "ipv6-vif = disabled" in surge
assert "CORE_VERSION>=6010000" in surge

loon = (ROOT / "ProxyPlugins/Loon/RoamControl-Tunnel.lpx").read_text()
assert "include-tun = 10.7.0.1/32" in loon
assert "10.7.0.1 = reflect" in loon
assert "ipv6-vif = off" in loon
assert "loon_version=3.5.3(1007)" in loon

singbox = json.loads((ROOT / "ProxyPlugins/sing-box/roamcontrol-tun-inbound.json").read_text())
tun_inbounds = [item for item in singbox.get("inbounds", []) if item.get("type") == "tun"]
assert len(tun_inbounds) == 1
assert tun_inbounds[0]["loopback_address"] == ["10.7.0.1"]

# 2. Compile and test PacketTunnelProvider.parseLocalAddress, reflectIPv4Packet, and BuiltInTunnelAddressValidator.
provider_src = (ROOT / "RoamControlTunnel/PacketTunnelProvider.swift").read_text()
manager_src = (ROOT / "RoamControl/Services/Tunnel/BuiltInTunnelManager.swift").read_text()
validator_src = manager_src[
    manager_src.index("enum BuiltInTunnelAddressValidator") : manager_src.index("@MainActor")
]

# Strip NetworkExtension dependency for offline macOS swiftc execution by keeping only the pure static helpers.
def extract_func(source: str, marker: str) -> str:
    start = source.index(marker)
    opening = source.index("{", start)
    depth = 0
    for index in range(opening, len(source)):
        depth += (source[index] == "{") - (source[index] == "}")
        if depth == 0:
            return source[start : index + 1]
    raise AssertionError(f"Could not find {marker}")

reflect_fn = extract_func(provider_src, "    static func reflectIPv4Packet(")
parse_fn = extract_func(provider_src, "    static func parseLocalAddress(")

harness = f"""
import Foundation

enum TunnelProviderHelpers {{
{reflect_fn}

{parse_fn}
}}

{validator_src}

func ipv4HeaderChecksum(_ header: [UInt8]) -> UInt16 {{
    var sum: UInt32 = 0
    var i = 0
    while i + 1 < header.count {{
        let word = (UInt32(header[i]) << 8) | UInt32(header[i + 1])
        sum += word
        i += 2
    }}
    while (sum >> 16) != 0 {{
        sum = (sum & 0xFFFF) + (sum >> 16)
    }}
    return ~UInt16(sum & 0xFFFF)
}}

@main
struct BuiltInTunnelTests {{
    static func main() {{
        // Valid addresses
        let p30 = TunnelProviderHelpers.parseLocalAddress("10.7.0.2/30")
        precondition(p30?.address == "10.7.0.2" && p30?.subnetMask == "255.255.255.252")
        let p32 = TunnelProviderHelpers.parseLocalAddress("10.7.1.1/32")
        precondition(p32?.address == "10.7.1.1" && p32?.subnetMask == "255.255.255.255")
        let p31 = TunnelProviderHelpers.parseLocalAddress("10.7.0.3/31")
        precondition(p31?.address == "10.7.0.3" && p31?.subnetMask == "255.255.255.254")
        let p24 = TunnelProviderHelpers.parseLocalAddress(" 10.7.0.5/24 ")
        precondition(p24?.address == "10.7.0.5" && p24?.subnetMask == "255.255.255.0")

        // Validator consistency
        precondition(BuiltInTunnelAddressValidator.normalizedCIDR(" 10.7.0.2/30 ") == "10.7.0.2/30")
        precondition(BuiltInTunnelAddressValidator.normalizedCIDR("10.7.1.1/32") == "10.7.1.1/32")

        // Rejected addresses
        for invalid in [
            "10.7.0.1/32",      // peer address itself
            "10.7.0.1/30",      // peer address itself
            "10.7.0.0/30",      // network address
            "10.7.0.3/30",      // broadcast address
            "127.0.0.1/8",      // loopback
            "224.0.0.1/24",     // multicast
            "0.0.0.1/24",       // unspecified
            "10.7.0.2",         // missing prefix
            "10.7.0.2/0",       // invalid prefix
            "10.7.0.2/33",      // invalid prefix
            "10.7.0.256/30",    // octet out of range
            "not-an-ip/30",
        ] {{
            precondition(TunnelProviderHelpers.parseLocalAddress(invalid) == nil, "Provider should reject \\(invalid)")
            precondition(BuiltInTunnelAddressValidator.parseLocalAddress(invalid) == nil, "Validator should reject \\(invalid)")
        }}

        // Build valid 20-byte IPv4 header + 4-byte payload: 10.7.0.2 -> 10.7.0.1
        var header: [UInt8] = [
            0x45, 0x00, 0x00, 0x18, // v4, IHL=5 (20 bytes), total length=24
            0x12, 0x34, 0x40, 0x00, // ID, DF
            0x40, 0x06, 0x00, 0x00, // TTL=64, TCP=6, checksum placeholder
            10, 7, 0, 2,            // src: 10.7.0.2
            10, 7, 0, 1,            // dst: 10.7.0.1
        ]
        let csum = ipv4HeaderChecksum(header)
        header[10] = UInt8((csum >> 8) & 0xFF)
        header[11] = UInt8(csum & 0xFF)
        precondition(ipv4HeaderChecksum(header) == 0, "Original IPv4 header checksum must verify to 0")

        let payload: [UInt8] = [0xDE, 0xAD, 0xBE, 0xEF]
        let packet = Data(header + payload)

        guard let reflected = TunnelProviderHelpers.reflectIPv4Packet(packet) else {{
            preconditionFailure("Valid IPv4 packet must reflect")
        }}
        precondition(Array(reflected[12..<16]) == [10, 7, 0, 1], "Reflected src must be 10.7.0.1")
        precondition(Array(reflected[16..<20]) == [10, 7, 0, 2], "Reflected dst must be 10.7.0.2")
        precondition(Array(reflected[20..<24]) == payload, "Payload must remain untouched")
        precondition(ipv4HeaderChecksum(Array(reflected[0..<20])) == 0, "Reflected IPv4 checksum must stay valid")

        guard let reflectedTwice = TunnelProviderHelpers.reflectIPv4Packet(reflected) else {{
            preconditionFailure("Second reflection must succeed")
        }}
        precondition(reflectedTwice == packet, "Double reflection must restore original packet")

        // Reject malformed / non-IPv4 packets
        precondition(TunnelProviderHelpers.reflectIPv4Packet(Data([0x45, 0x00])) == nil, "Truncated packet rejected")
        var ipv6Packet = Data(repeating: 0, count: 40)
        ipv6Packet[0] = 0x60
        precondition(TunnelProviderHelpers.reflectIPv4Packet(ipv6Packet) == nil, "IPv6 packet rejected")
        var badIHL = packet
        badIHL[0] = 0x4F // IHL=15 (60 bytes) > 24 bytes
        precondition(TunnelProviderHelpers.reflectIPv4Packet(badIHL) == nil, "Oversized IHL rejected")

        print("Built-in tunnel CIDR validation, IPv4 packet reflection, and ProxyPlugins checks passed")
    }}
}}
"""

with tempfile.TemporaryDirectory() as temp:
    src = Path(temp) / "main.swift"
    src.write_text(harness)
    binary = Path(temp) / "check"
    subprocess.run(
        [
            "xcrun", "swiftc", "-parse-as-library",
            "-module-cache-path", str(Path(temp) / "cache"),
            str(src), "-o", str(binary),
        ],
        check=True,
    )
    subprocess.run([str(binary)], check=True)
