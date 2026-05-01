// =============================================================================
// glowieStopper — Network Stack Initialization
// =============================================================================
// Ties together the NIC driver, ethernet framing, ARP, IPv4, ICMP, and UDP.
// Called once during kernel boot after PCI enumeration is complete.
// =============================================================================

module kernel.net.net;

import kernel.drivers.rtl8139;
import kernel.drivers.serial;
import kernel.net.ethernet;
import kernel.net.ipv4;
import kernel.net.tcp;

pub fn init() -> bool {
    serial.println("  Initializing network stack...");

    if !rtl8139.init() {
        serial.println("    No NIC — networking disabled");
        return false;
    }

    // Wire NIC → ethernet layer.
    rtl8139.set_rx_callback(ethernet.on_frame_received);

    // Default IPv4 address: 10.0.2.15 (QEMU user-mode default).
    // Real deployments will replace this via DHCP or static config.
    ipv4.set_address(0x0A00020F, 0xFFFFFF00, 0x0A000202);

    serial.println("    IPv4: 10.0.2.15/24 gw 10.0.2.2");
    serial.println("    ICMP echo + UDP bindings ready");
    tcp.init();
    return true;
}
