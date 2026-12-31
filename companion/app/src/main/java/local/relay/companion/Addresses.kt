package local.relay.companion

import java.net.Inet4Address
import java.net.NetworkInterface

/** Where the Mac can reach this phone. It remembers these for when it can't find the phone by itself. */
object Addresses {
    /** On the Wi-Fi, a cable or the phone's own hotspot. */
    fun home(): String? = find { name, address -> !isMobile(name) && !isVpn(name) && address.isSiteLocalAddress }

    /** On Tailscale. Mobile networks use the same range, so it also has to be a VPN. */
    fun tailscale(): String? = find { name, address ->
        val bytes = address.address
        isVpn(name) && bytes[0].toInt() == 100 && bytes[1].toInt() and 0xC0 == 64
    }

    private fun isMobile(name: String) = listOf("rmnet", "ccmni", "v4-").any(name::startsWith)
    private fun isVpn(name: String) = name.startsWith("tun")

    private fun find(matches: (String, Inet4Address) -> Boolean): String? = runCatching {
        NetworkInterface.getNetworkInterfaces().asSequence().filter { it.isUp && !it.isLoopback }
            // Wi-Fi first.
            .sortedBy { if (it.name.startsWith("wlan")) 0 else 1 }
            .flatMap { network -> network.inetAddresses.asSequence().map { network.name to it } }
            .firstOrNull { (name, address) -> address is Inet4Address && matches(name, address) }
            ?.second?.hostAddress
    }.getOrNull()
}
