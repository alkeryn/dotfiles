{ config, lib, pkgs, ... }:

let
  # Pin the package set, not just the upstream version string: the plugin ABI
  # also includes aquamarine, hyprutils, etc. No flake or channel change needed.
  pinned = import (builtins.fetchTarball {
    url = "https://codeload.github.com/NixOS/nixpkgs/tar.gz/2786a2a72088ecf32aea5b3ec52099e6a7cff78f";
    sha256 = "sha256-f/VVvxf5RsQgWVhUtefoca5ktVg0DA2bnkMOcmSnozo=";
  }) { inherit (pkgs.stdenv.hostPlatform) system; config = {}; overlays = []; };

  # Keep GTK typelibs and Python modules private to the preselection renderer.
  python = pkgs.python3.withPackages (ps: [ ps.pygobject3 ps.pycairo ]);
  presel_python = pkgs.runCommand "hypr-presel-python" {
    nativeBuildInputs = [ pkgs.gobject-introspection pkgs.makeWrapper ];
    buildInputs = [ pkgs.gtk3 pkgs.gtk-layer-shell ];
  } ''
    makeWrapper ${python}/bin/python3 $out/bin/python3 --prefix GI_TYPELIB_PATH : "$GI_TYPELIB_PATH"
  '';

  hypr_extras = pinned.hyprlandPlugins.mkHyprlandPlugin {
    pluginName = "hypr_extras";
    version = "0.4.3";
    hyprland = config.programs.hyprland.package;
    src = lib.sourceByRegex ../hypr/plugins/hypr_extras [ "CMakeLists\\.txt" "src(/.*)?" "tests(/.*)?" ];
    nativeBuildInputs = [ pinned.cmake pinned.ninja pinned.python3 ];
    cmakeFlags = [
      "-DCMAKE_CXX_COMPILER=g++"
      # The outer Hyprland binary is a Nix wrapper, not the ELF with the hooks.
      "-DHYPRLAND_BINARY=${config.programs.hyprland.package}/bin/.Hyprland-wrapped"
    ];
    doCheck = true;
    # Allow dlclose/reload with GCC just as with the local Clang build.
    env.NIX_CFLAGS_COMPILE = "-fno-gnu-unique";
    installPhase = ''install -Dm755 hypr_extras.so "$out/lib/hypr_extras.so"'';
    meta.description = "bspwm-style focus, geometry and HDR fixes for the pinned Hyprland";
  };
in {
  programs.hyprland = {
    enable = true;
    package = pinned.hyprland; # 0.57.2, commit 11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947
    portalPackage = pinned.xdg-desktop-portal-hyprland;
  };
  # Native backends for the desktop scripts in ~/bin, on both PCs.
  environment.systemPackages = with pkgs; [ hyprlock mpvpaper wev wf-recorder wl-clipboard ];
  boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ]; # ffscreen
  security.pam.services.hyprlock = {};
  environment.sessionVariables.HYPR_PRESEL_PYTHON = "${presel_python}/bin/python3";
  environment.sessionVariables.HYPR_EXTRAS_PLUGIN = "${hypr_extras}/lib/hypr_extras.so";
}
