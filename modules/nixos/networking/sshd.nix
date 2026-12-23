{
    # Exposed only over trusted interfaces (e.g. tailscale0).
    services.openssh = {
        enable = true;
        openFirewall = false;
    };
}
