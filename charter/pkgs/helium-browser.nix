{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  patchelf,
  bintools,
  addDriverRunpath,
  adwaita-icon-theme,
  gsettings-desktop-schemas,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  fontconfig,
  freetype,
  gcc-unwrapped,
  gdk-pixbuf,
  glib,
  gtk3,
  gtk4,
  libdrm,
  libglvnd,
  libkrb5,
  libx11,
  libxcb,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxkbcommon,
  libxrandr,
  libxrender,
  libxscrnsaver,
  libxshmfence,
  libxtst,
  libgbm,
  libpulseaudio,
  libva,
  nspr,
  nss,
  pango,
  pipewire,
  systemd,
  vulkan-loader,
  wayland,
  coreutils,
  xdg-utils,
}:
let
  sources = {
    x86_64-linux = {
      arch = "x86_64";
      hash = "sha256-LVuh4DxNoGHemt8rcUuWerVbewF7N82TCA/bl8ADiIY=";
    };
    aarch64-linux = {
      arch = "arm64";
      hash = "sha256-bNfoVY3piOeFFTgjldmQBmtlG9MuyZcE/U/pQTtS6MM=";
    };
  };
  source = sources.${stdenvNoCC.hostPlatform.system};

  deps = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    fontconfig
    freetype
    gcc-unwrapped.lib
    gdk-pixbuf
    glib
    gtk3
    gtk4
    libdrm
    libglvnd
    libkrb5
    libx11
    libxcb
    libxcomposite
    libxcursor
    libxdamage
    libxext
    libxfixes
    libxi
    libxkbcommon
    libxrandr
    libxrender
    libxscrnsaver
    libxshmfence
    libxtst
    libgbm
    libpulseaudio
    libva
    nspr
    nss
    pango
    pipewire
    systemd
    vulkan-loader
    wayland
  ];
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "helium-browser";
  version = "0.22.5.1";

  src = fetchurl {
    url = "https://github.com/imputnet/helium-linux/releases/download/${finalAttrs.version}/helium-${finalAttrs.version}-${source.arch}_linux.tar.xz";
    inherit (source) hash;
  };

  strictDeps = false;

  nativeBuildInputs = [
    makeWrapper
    patchelf
  ];

  buildInputs = [
    adwaita-icon-theme
    glib
    gtk3
    gtk4
    gsettings-desktop-schemas
  ];

  rpath = lib.makeLibraryPath deps + ":" + lib.makeSearchPathOutput "lib" "lib64" deps;

  installPhase = ''
    runHook preInstall

    dir=$out/opt/helium
    mkdir -p $dir $out/bin $out/share/applications $out/share/icons/hicolor/256x256/apps
    cp -a . $dir

    rm $dir/libvulkan.so.1
    ln -s ${lib.getLib vulkan-loader}/lib/libvulkan.so.1 $dir/libvulkan.so.1

    for elf in $dir/helium $dir/helium_crashpad_handler $dir/chromedriver; do
      patchelf --set-interpreter ${bintools.dynamicLinker} --set-rpath "$rpath:$dir" $elf
    done

    install -Dm755 ${./helium-browser-launcher.sh} $dir/helium-browser-launcher
    patchShebangs $dir/helium-browser-launcher

    makeWrapper $dir/helium-browser-launcher $out/bin/helium-browser \
      --prefix LD_LIBRARY_PATH : "$rpath" \
      --prefix PATH : ${lib.makeBinPath [ coreutils ]} \
      --suffix PATH : ${lib.makeBinPath [ xdg-utils ]} \
      --prefix XDG_DATA_DIRS : "$XDG_ICON_DIRS:$GSETTINGS_SCHEMAS_PATH:${addDriverRunpath.driverLink}/share" \
      --set CHROME_WRAPPER helium-browser \
      --set CHROME_VERSION_EXTRA nix \
      --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}"

    sed -e "s|^Exec=helium|Exec=$out/bin/helium-browser|" -e 's|^Icon=helium$|Icon=helium-browser|' \
      -e 's|^Name=Helium$|Name=Helium Browser|' \
      helium.desktop > $out/share/applications/helium.desktop
    cp product_logo_256.png $out/share/icons/hicolor/256x256/apps/helium-browser.png

    runHook postInstall
  '';

  meta = {
    description = "Chromium-based browser by imput, from its Linux release tarball";
    homepage = "https://github.com/imputnet/helium-linux";
    license = lib.licenses.gpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources;
    mainProgram = "helium-browser";
  };
})
