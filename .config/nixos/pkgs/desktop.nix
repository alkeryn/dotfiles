# Desktop applications shared by the X11 and Wayland sessions.
{ pkgs, ... }:
{
  imports = [
    ./xorg/apps.nix
    ./xorg/fonts.nix
    ./xorg/games.nix
    ./xorg/utils.nix
    ./xorg/media.nix
    ./xorg/themes.nix
  ];
  environment.systemPackages = with pkgs; [ alacritty feh imv libsForQt5.qtstyleplugins lxappearance rofi ];
  environment.variables.TERMINAL = "alacritty";
}
