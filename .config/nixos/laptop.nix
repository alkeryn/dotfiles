{ config, pkgs, ... }:

let
  nvidia-offload = pkgs.writeShellScriptBin "prime" ''
    export __NV_PRIME_RENDER_OFFLOAD=1
    export __NV_PRIME_RENDER_OFFLOAD_PROVIDER=NVIDIA-G0
    export __GLX_VENDOR_LIBRARY_NAME=nvidia
    export __VK_LAYER_NV_optimus=NVIDIA_only
    exec "$@"
  '';
in
{
  imports =
    [
      ./hardware-configuration.nix
      ./ath11k.nix
    ]
    ++
    [
      ./configuration.nix
      ./pkgs/list
      ./pkgs/desktop.nix
      ./hyprland.nix
      ./greetd.nix
    ];

    environment.systemPackages = with pkgs; [
      networkmanagerapplet
      nvidia-offload
      brightnessctl
      cliphist
      grim
      hypridle
      hyprlock
      hyprpaper
      jq
      mpdris2
      playerctl
      quickshell
      signal-desktop
      slurp
      ueberzugpp
      wl-clipboard
      xrdb
    ];

    # linux/root/nixos has mountpoint=/ (not legacy); mount.zfs needs zfsutil in the initrd.
    fileSystems."/".options = [ "zfsutil" ];

    boot.extraModprobeConfig = "options kvm_amd nested=1";

    # boot.kernelParams = [ "amdgpu.backlight=0" ]; # fix backlight
    services.tlp.enable = true;
    hardware.bluetooth.enable = true;

    # hypridle is started by the Lua config; hyprlock still authenticates via PAM.
    security.pam.services.hyprlock = {};
    # Quickshell's backlight scroll control writes sysfs as a member of video.
    services.udev.packages = [ pkgs.brightnessctl ];
    hardware.graphics.enable = true;
    # hardware.nvidia.package = (config.boot.kernelPackages.nvidiaPackages.stable.overrideAttrs {
    #   src = pkgs.fetchurl {
    #     url = "https://download.nvidia.com/XFree86/Linux-x86_64/525.147.05/NVIDIA-Linux-x86_64-525.147.05.run";
    #     sha256 = "1wgyyd53s1ivxccyazpyprlk72km0zd8cyad0kii4zjwakm86la3";
    #   };
    # });

    hardware.openrazer.enable = true;
    hardware.openrazer.users = [ "alkeryn" ];

    # Bring up the 680M's KMS node before greetd starts probing the hybrid GPUs.
    boot.initrd.kernelModules = [ "amdgpu" ];
    services.xserver.videoDrivers = [ "nvidia" ];
    hardware.nvidia.powerManagement.enable = true;
    hardware.nvidia.powerManagement.finegrained = true;

    hardware.nvidia.open = false;
    hardware.nvidia.prime = {
      offload.enable = true;

      # Bus ID of the Amd GPU. You can find it using lspci, either under 3D or VGA
      amdgpuBusId = "PCI:100:0:0";

      # Bus ID of the NVIDIA GPU. You can find it using lspci, either under 3D or VGA
      nvidiaBusId = "PCI:1:0:0";
    };
    hardware.nvidia.modesetting.enable = true;

    networking = {
      hostName = "Blade";
      hostId="8425e349";
      networkmanager.enable = true;
    };

    services.openssh = {
      enable = true;
      listenAddresses = [ { addr = "100.74.54.104"; } ];
      settings = {
        PasswordAuthentication = false;
        PermitRootLogin = "no";
      };
    };
    systemd.services.sshd.after = ["network-online.target"];

    hardware.logitech.wireless.enable = true;
    hardware.logitech.wireless.enableGraphical = true; # for solaar to be included

    users.users.alkeryn.extraGroups = [ "networkmanager" "video" ];
}
