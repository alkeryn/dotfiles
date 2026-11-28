{ config, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [
      ethtool
      exfat
      exiftool
      file
      gnupg
      hdparm
      jq
      killall
      libressl # for openssl
      mkvtoolnix
      openvpn
      pciutils
      pv
      ripgrep
      screen
      speedtest-cli
      sshfs-fuse
      tree
      unrar
      usbutils
      wget
      yt-dlp
    ];
}
