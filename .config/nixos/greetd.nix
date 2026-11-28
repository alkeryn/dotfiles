{ config, lib, pkgs, ... }:

let
  hyprland = config.programs.hyprland.package;
  session = pkgs.writeShellScript "hyprland-session" ''
    # Blade: render on the panel GPU, not whichever DRM card registered first.
    # AQ uses ':' between devices, so resolve the PCI by-path links first.
    if [[ -z ''${AQ_DRM_DEVICES:-} ]] &&
       amd=$(${pkgs.coreutils}/bin/realpath -eq /dev/dri/by-path/pci-0000:64:00.0-card) &&
       nvidia=$(${pkgs.coreutils}/bin/realpath -eq /dev/dri/by-path/pci-0000:01:00.0-card); then
      export AQ_DRM_DEVICES="$amd:$nvidia"
      # The firmware MUX can route the internal panel directly to NVIDIA.
      for status in /sys/class/drm/"''${nvidia##*/}"-eDP-*/status; do
        if [[ -r $status && $(<"$status") == connected ]]; then
          export AQ_DRM_DEVICES="$nvidia:$amd"
          break
        fi
      done
    fi
    exec ${hyprland}/bin/start-hyprland --path ${hyprland}/bin/Hyprland -- --config "$HOME/.config/hypr/hyprland.lua"
  '';
in {
  services.greetd = {
    enable = true;
    settings = {
      terminal.vt = lib.mkForce 7;
      initial_session = { user = "alkeryn"; command = "${session}"; };
      # An intentional logout must not immediately unlock a new session.
      default_session.command = "${pkgs.greetd}/bin/agreety --cmd ${session}";
    };
  };

  # The NixOS greetd module reserves tty1 even if its TOML selects tty7.
  # Move the getty conflict and leave tty1 available for recovery.
  systemd.services.greetd.unitConfig = {
    After = lib.mkForce [ "systemd-user-sessions.service" "getty@tty7.service" "plymouth-quit-wait.service" ];
    Conflicts = lib.mkForce [ "getty@tty7.service" ];
  };
  systemd.services."autovt@tty7".enable = false;
  systemd.services."autovt@tty1" = {
    enable = lib.mkForce true;
    overrideStrategy = "asDropin"; # keep the normal getty@ template
  };
  systemd.targets.getty.wants = [ "autovt@tty1.service" ];
}
