{ inputs, pkgs, ... }:
{
    gold-price = pkgs.callPackage ./gold-price { };
    kirby-cursor = pkgs.callPackage ./kirby-cursor {
        ani2xcursor = inputs.ani2xcursor.packages.${pkgs.stdenv.hostPlatform.system}.default;
    };
    wechat = pkgs.callPackage ./wechat { };
}
