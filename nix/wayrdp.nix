# wayrdp — RDP server sdílející běžící wlroots/Hyprland session.
# https://github.com/danilofalcao/wayrdp (MIT). V nixpkgs není, proto vlastní derivace.
#
# Instalace: `just install-wayrdp` (callPackage přes registry nixpkgs, stejný jako
# zbytek profilu). Podrobnosti v CLAUDE.md, sekce Vzdálená plocha (RDP).
{
  lib,
  stdenv,
  fetchFromGitHub,
  pkg-config,
  wayland-scanner,
  makeWrapper,
  wayland,
  wayland-protocols,
  wlr-protocols,
  libxkbcommon,
  freerdp,
  pipewire,
  openssl,
}:

stdenv.mkDerivation {
  pname = "wayrdp";
  version = "0.1.2-unstable-2026-09-17";

  # Upstream nemá tagy. upstream.patch z jeho PKGBUILD patří ke staršímu commitu,
  # v tomhle už je zapracovaný.
  src = fetchFromGitHub {
    owner = "danilofalcao";
    repo = "wayrdp";
    rev = "4e04701c232a7366b32f1aa8fa976cd2bdfa8875";
    hash = "sha256-14xNBJnR3wAs/oH1/ODVFjzm4mEh81VWUU9GTW0KAdU=";
  };

  # wayrdp chce čisté TLS a hesla ověřuje sám, NLA vypíná přes FreeRDP_NlaSecurity.
  # FreeRDP 3.x má ale v serverových defaultech i ExtSecurity = TRUE a protokol vybírá
  # v pořadí RDSTLS → HYBRID_EX → HYBRID → TLS. Klient, který nabídne HYBRID_EX
  # (xfreerdp i mstsc ve výchozím stavu), proto skončí na NLA, a ta bez SAM databáze
  # (a v nixovém OpenSSL bez MD4) selže: "Could not find user in SAM database".
  # Naměřeno na FreeRDP 3.33.1: bez patche projde jen klient s /sec:tls.
  postPatch = ''
    substituteInPlace src/rdp.c \
      --replace-fail \
        '!freerdp_settings_set_bool(settings, FreeRDP_NlaSecurity, FALSE) ||' \
        '!freerdp_settings_set_bool(settings, FreeRDP_NlaSecurity, FALSE) ||
        !freerdp_settings_set_bool(settings, FreeRDP_ExtSecurity, FALSE) ||'
  '';

  nativeBuildInputs = [
    pkg-config
    wayland-scanner
    makeWrapper
  ];

  buildInputs = [
    wayland
    libxkbcommon
    freerdp
    pipewire
    openssl
  ];

  # Makefile má natvrdo archovské cesty k protokolům.
  makeFlags = [
    "STAGING=${wayland-protocols}/share/wayland-protocols/staging"
    "WLR=${wlr-protocols}/share/wlr-protocols/unstable"
  ];

  # Upstream Makefile install target nemá.
  installPhase = ''
    runHook preInstall
    install -Dm755 build/wayrdp build/wayrdp-probe -t $out/bin
    runHook postInstall
  '';

  # --unset LD_LIBRARY_PATH: start-hyprland-nix exportuje /usr/lib/x86_64-linux-gnu,
  # kde leží systémový libfreerdp3/libwinpr3 jiné verze — loader by ho vzal dřív
  # než RUNPATH a nixová binárka by si natáhla cizí FreeRDP. Stejná past jako
  # u keepassxc; tady ji řeší wrapper, takže shim v ~/.local/bin netřeba.
  # openssl na PATH: první start generuje self-signed TLS certifikát voláním `openssl`.
  postFixup = ''
    for p in wayrdp wayrdp-probe; do
      wrapProgram $out/bin/$p \
        --unset LD_LIBRARY_PATH \
        --prefix PATH : ${lib.makeBinPath [ openssl ]}
    done
  '';

  meta = {
    description = "Native RDP server for wlroots-based Wayland compositors";
    homepage = "https://github.com/danilofalcao/wayrdp";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "wayrdp";
  };
}
