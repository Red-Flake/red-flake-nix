# Waywallen live wallpapers (incl. Wallpaper Engine) on Pascal's Plasma desktop.
# Set enable = false to go back to the static wallpaper image.
_: {
  home-manager.users.pascal = {
    imports = [ ../../../home-manager/pascal/modules/waywallen.nix ];
    custom.waywallen.enable = true;
  };
}
