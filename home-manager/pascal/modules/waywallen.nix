# Waywallen live wallpapers (images, videos, Wallpaper Engine scene and web
# wallpapers) on the Plasma desktop. Packages: nixos/overlays/waywallen-overlay.
#
# - The daemon runs as a user service in Plasma sessions only. Hyprland keeps
#   Noctalia's wallpaper; there the daemon would draw its own layer-shell
#   surface on top.
# - plasma-manager sets the desktop wallpaper plugin to org.waywallen.kde on
#   every login and rebuild, replacing the static Red Flake image. The lock
#   screen keeps the image.
# - Which wallpaper plays is waywallen's own state (~/.local/share/waywallen),
#   chosen in its UI ("Waywallen" in the app menu, or the tray icon).
#
# Wallpaper Engine content: buy Wallpaper Engine on Steam (app 431960), force a
# Proton version in its compatibility settings, install it, then subscribe to
# Workshop items. The bundled open-wallpaper-engine plugin reads them from
# ~/.local/share/Steam/steamapps/workshop/content/431960.
{ lib, pkgs, ... }:
{
  home.packages = [
    pkgs.waywallen
    pkgs.waywallen-kde # share/plasma/wallpapers/org.waywallen.kde
  ];

  systemd.user.services.waywallen = {
    Unit = {
      Description = "Waywallen wallpaper daemon";
      Documentation = [ "https://github.com/waywallen/waywallen" ];
      PartOf = [ "plasma-workspace.target" ];
      After = [ "plasma-workspace.target" ];
    };
    Service = {
      # The UI opens from the tray or the app menu entry; a second `waywallen`
      # only hands over to the running daemon and starts the UI.
      ExecStart = "${lib.getExe pkgs.waywallen} --no-ui";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "plasma-workspace.target" ];
  };

  programs.plasma.workspace = {
    # Only one wallpaper option may be set. The rice sets the image with
    # mkForce (priority 50), so null it with a stronger priority.
    wallpaper = lib.mkOverride 40 null;
    wallpaperCustomPlugin.plugin = "org.waywallen.kde";
  };
}
