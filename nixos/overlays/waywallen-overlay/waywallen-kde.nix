# Plasma 6 wallpaper plugin (org.waywallen.kde) for waywallen, built from
# waywallen-display. Uses the "embed" layout of the upstream release zip: the
# QML display module sits inside the kpackage, so plasmashell needs no extra
# QML import path. Installed to share/plasma/wallpapers, which Plasma finds
# through XDG_DATA_DIRS.
{ lib
, stdenv
, fetchFromGitHub
, cmake
, pkg-config
, gettext
, kdePackages
, libGL
, vulkan-headers
, vulkan-loader
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "waywallen-kde";
  version = "0.4.10";

  src = fetchFromGitHub {
    owner = "waywallen";
    repo = "waywallen-display";
    rev = "v${finalAttrs.version}";
    hash = "sha256-dd6mn6HZI000NVIyL87jQJrYUt2IdtiTrTzIUa4cOdI=";
  };

  # TasksModel lets windows that demand attention skip its virtual-desktop
  # filter (demandingAttentionSkipsFilters defaults to true and is not exposed
  # to QML). A maximized window on another desktop flashing for attention (e.g.
  # a chat message) then counted as maximized and kept the wallpaper paused on
  # every desktop until it was clicked. Check the desktop by hand instead.
  patches = [ ./attention-desktop-filter.patch ];

  nativeBuildInputs = [ cmake pkg-config gettext ];

  buildInputs = [
    kdePackages.qtbase
    kdePackages.qtdeclarative
    libGL
    vulkan-headers
  ];

  # A QML plugin loaded by plasmashell, not an application.
  dontWrapQtApps = true;

  cmakeFlags = [
    (lib.cmakeBool "WAYWALLEN_DISPLAY_PLUGIN_QML" true)
    (lib.cmakeFeature "WAYWALLEN_DISPLAY_QML_URI" "Waywallen.DisplayEmbed")
  ];

  # Only the kpackage; the C library and headers are linked in statically.
  installPhase = ''
    runHook preInstall
    cmake --install . --component kde_extension --prefix $out/share/plasma/wallpapers
    runHook postInstall
  '';

  # libEGL and libvulkan are dlopen()ed. plasmashell already has libEGL loaded,
  # libvulkan not necessarily, and dlopen() searches the plugin's RUNPATH.
  postFixup = ''
    patchelf --add-rpath ${lib.makeLibraryPath [ libGL vulkan-loader ]} \
      $out/share/plasma/wallpapers/org.waywallen.kde/contents/ui/Plugin/WaywallenDisplayEmbed/*.so
  '';

  meta = {
    description = "Plasma 6 wallpaper plugin that shows waywallen wallpapers";
    homepage = "https://github.com/waywallen/waywallen-display";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
})
