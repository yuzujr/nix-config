{ config, pkgs, ... }:
{
    services.xserver.videoDrivers = [ "nvidia" ];

    hardware.nvidia = {
        open = true;
        package = config.boot.kernelPackages.nvidiaPackages.latest;
        modesetting.enable = true;
        powerManagement.enable = true;
        dynamicBoost.enable = true;
        nvidiaSettings = false;
    };

    # Allow DHCP, DNS, and forwarding across external TUN interfaces (e.g. mihomo) when sharing internet via Wi-Fi hotspot.
    boot.kernel.sysctl."net.ipv4.ip_forward" = 1;
    environment.etc."NetworkManager/dnsmasq-shared.d/mihomo.conf".text = ''
        no-resolv
        server=127.0.0.1#1053
    '';
    networking = {
        firewall.interfaces.wlp3s0 = {
            allowedUDPPorts = [
                53
                67
            ];
            allowedTCPPorts = [ 53 ];
        };
        # Preserve hotspot client source IPs (10.42.0.0/24) into Mihomo's Meta TUN
        # for SRC-IP-CIDR routing, and allow inbound Full-Cone NAT UDP peer packets.
        networkmanager.dispatcherScripts = [
            {
                type = "basic";
                source = pkgs.writeShellScript "hotspot-mihomo-tun" ''
                    iface="''${DEVICE_IP_IFACE:-$1}"
                    action="$2"
                    table="nm-shared-$iface"
                    nft="${pkgs.nftables}/bin/nft"

                    if [ "$action" = "up" ] && "$nft" list table ip "$table" >/dev/null 2>&1; then
                        if ! "$nft" list chain ip "$table" nat_postrouting | ${pkgs.gnugrep}/bin/grep -Fq 'oifname "Meta" accept'; then
                            "$nft" insert rule ip "$table" nat_postrouting oifname "Meta" accept
                        fi
                        if ! "$nft" list chain ip "$table" filter_forward | ${pkgs.gnugrep}/bin/grep -Fq 'iifname "Meta"'; then
                            "$nft" insert rule ip "$table" filter_forward iifname "Meta" oifname "$iface" ip daddr 10.42.0.0/24 accept
                        fi
                    fi
                '';
            }
        ];
    };
}
