# waywallen-overlay
# Waywallen live wallpaper daemon, its Plasma 6 wallpaper plugin and the
# open-wallpaper-engine plugin (Wallpaper Engine scene and web wallpapers).
# https://github.com/waywallen
#
# - waywallen      daemon, UI, CLI and renderers, repacked from the upstream
#                  AppImage with the open-wallpaper-engine plugin bundled.
#                  Upstream builds with Lito, which fetches its own
#                  dependencies, so a source build is not practical.
# - waywallen-kde  the org.waywallen.kde Plasma wallpaper kpackage, built from
#                  waywallen-display against the system Qt.
#
# Opt-in per host: includeWallpaperEngine in flake.nix (wallpaperEngineOverlays).
# Used by home-manager/pascal/modules/waywallen.nix (Stellaris).
final: _prev: {
  waywallen = final.callPackage ./waywallen.nix { };
  waywallen-kde = final.callPackage ./waywallen-kde.nix { };
}
