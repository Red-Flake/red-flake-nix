# Waywallen, repacked from the upstream AppImage, so no FHS env is needed. The
# daemon finds the UI, the renderers and the bundled plugins next to its own
# executable (<exe>/../share/waywallen/plugins), so the AppImage layout is kept.
#
# Patching: the waywallen C++ binaries (lld-linked, already patched upstream)
# crash in ld.so after patchelf 0.15 (the stdenv default) rewrites them, so
# they only get a new interpreter, set with patchelfUnstable (0.19). They keep
# their $ORIGIN/../lib RUNPATH, and $out/lib gets symlinks to the system
# libraries they link or dlopen(). The open-wallpaper-engine binaries survive
# autoPatchelf and get it, limited to their own directory.
{ lib
, stdenv
, fetchurl
, appimageTools
, autoPatchelfHook
, patchelfUnstable
, unzip
  # Linked by the waywallen binaries or dlopen()ed by them
, fontconfig
, freetype
, harfbuzz
, libdrm
, libGL
, libgbm
, libpulseaudio
, libva
, libx11
, libxcb
, libxcursor
, libxext
, libxi
, libxkbcommon
, libxrender
, openal
, vulkan-loader
, wayland
, webkitgtk_4_1
, zlib
  # Linked by CEF (open-wallpaper-engine web renderer)
, alsa-lib
, at-spi2-core
, cairo
, cups
, dbus
, glib
, libxcomposite
, libxdamage
, libxfixes
, libxrandr
, nspr
, nss
, pango
, systemd
}:
let
  version = "0.7.0";

  appimage = appimageTools.extract {
    pname = "waywallen";
    inherit version;
    src = fetchurl {
      url = "https://github.com/waywallen/waywallen/releases/download/v${version}/waywallen-${version}-x86_64.AppImage";
      hash = "sha256-TYEk9PnRetjG6yxz/9v97x30r58XGIzjvFMvXpejUdQ=";
    };
  };

  # Scene renderer and CEF web renderer for Wallpaper Engine wallpapers.
  # Bump here, not from the plugin update prompt in the UI: an in-app update is
  # installed unpatched to ~/.local/share/waywallen/plugins, wins over this copy
  # (newer version) and can't run on NixOS.
  oweVersion = "0.4.2";
  owe = fetchurl {
    url = "https://github.com/waywallen/open-wallpaper-engine/releases/download/v${oweVersion}/open-wallpaper-engine-${oweVersion}-linux-x86_64.zip";
    hash = "sha256-nDkkaeACkS1i282WprBkAfHOYCgEHEdnNx7tlOiY4ic=";
  };

  # Symlinked into $out/lib. Bundled libraries with the same soname win, except
  # the ones removed in installPhase.
  systemLibs = map lib.getLib [
    stdenv.cc.cc # libstdc++
    stdenv.cc.cc.libgcc # libgcc_s
    fontconfig
    freetype
    harfbuzz
    libdrm
    libGL
    libgbm
    libpulseaudio
    libva
    libx11
    libxcb
    libxcursor
    libxext
    libxi
    libxkbcommon
    libxrender
    openal
    vulkan-loader
    wayland
    # Built-in browser for the Discover page and sign-ins (waywallen-web-helper
    # tries WebKitGTK 6.0, then 4.1). 4.1 is already in the system closure.
    webkitgtk_4_1
    zlib
  ];
in
stdenv.mkDerivation {
  pname = "waywallen";
  inherit version;

  dontUnpack = true;
  dontBuild = true;

  nativeBuildInputs = [ autoPatchelfHook unzip ];

  # For autoPatchelf on the open-wallpaper-engine plugin.
  buildInputs = systemLibs ++ [
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    glib
    libxcomposite
    libxdamage
    libxfixes
    libxrandr
    nspr
    nss
    pango
    systemd
  ];

  # Run by hand in postFixup; the generic fixup steps (autoPatchelf on every
  # ELF, RUNPATH shrinking, stripping) break the waywallen binaries.
  dontAutoPatchelf = true;
  dontPatchELF = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out
    cp -r ${appimage}/usr/{bin,lib,share} $out/
    chmod -R u+w $out
    rm -r $out/lib/pkgconfig

    # Use the system libva (its driver path is /run/opengl-driver), libstdc++
    # (newer than the bundled one, which CEF and Mesa need) and OpenAL (the
    # bundled one wants libjack). The bundled GLib is linked by nothing and
    # would clash with the system GObject that CEF loads.
    rm $out/lib/{libva.so.2,libva-drm.so.2,libstdc++.so.6,libopenal.so.1}
    rm $out/lib/{libglib-2.0.so.0,libpcre2-8.so.0,libffi.so.8}

    for dir in ${lib.concatMapStringsSep " " (p: "${p}/lib") systemLibs}; do
      for so in "$dir"/*.so.*; do
        [ -e "$so" ] || continue
        name=''${so##*/}
        [ -e "$out/lib/$name" ] || ln -s "$so" "$out/lib/$name"
      done
    done

    plugin=$out/share/waywallen/plugins/org.waywallen.open-wallpaper-engine
    mkdir -p $plugin
    unzip -q ${owe} -d $plugin
    # The setuid sandbox helper can't be setuid in the store.
    rm $plugin/bin/weweb/chrome-sandbox

    runHook postInstall
  '';

  postFixup = ''
    interpreter=$(cat $NIX_CC/nix-support/dynamic-linker)
    for f in $out/bin/* $out/share/waywallen/plugins/*/helpers/*; do
      if isELF "$f"; then
        ${lib.getExe patchelfUnstable} --set-interpreter "$interpreter" "$f"
      fi
    done

    # Upstream finds libwaywallen-bridge and FFmpeg through the AppImage's
    # LD_LIBRARY_PATH; point the plugin at $out/lib instead.
    addAutoPatchelfSearchPath $out/lib
    autoPatchelf $out/share/waywallen/plugins/org.waywallen.open-wallpaper-engine
  '';

  meta = {
    description = "Dynamic wallpaper manager for Linux (Wallpaper Engine scene, web, video and image wallpapers)";
    homepage = "https://github.com/waywallen/waywallen";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "waywallen";
  };
}
