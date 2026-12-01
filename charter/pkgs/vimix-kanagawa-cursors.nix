{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "vimix-kanagawa-cursors";
  version = "2.2.0";

  src = fetchFromGitHub {
    owner = "walldmtd";
    repo = "vimix-kanagawa-cursors";
    tag = "v${finalAttrs.version}";
    hash = "sha256-gANVrPJ+3D8xEgyrm1X3wwey4QSl1YObxxNFNB8wvPk=";
  };

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/icons
    cp -a xcursor/. $out/share/icons/
    runHook postInstall
  '';

  meta = {
    description = "XCursor theme using Kanagawa colours, based on Vimix cursors";
    homepage = "https://github.com/walldmtd/vimix-kanagawa-cursors";
    license = lib.licenses.gpl3Plus;
    platforms = lib.platforms.linux;
  };
})
