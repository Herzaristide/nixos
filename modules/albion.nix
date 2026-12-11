# Albion Online — client Linux natif, hors Steam (bernanos ; depuis le
# 2026-12-04, Steam retiré le même jour).
#
# La version Steam impose un compte lié à Steam, et un compte Albion
# existant ne peut pas être lié après coup : ici le lanceur officiel demande
# e-mail et mot de passe.
#
# Le lanceur se met à jour lui-même (lanceur Qt + client Unity, ~7,5 Go), il
# ne peut donc pas vivre dans le store : il est installé dans
# ~/.local/share/albion-online et tourne dans un FHS minimal qui fournit les
# bibliothèques système qu'il ne livre pas. Première installation :
# télécharger l'installateur Linux sur https://albiononline.com/download puis
# `albion-online --install <fichier>`, et choisir ce dossier comme cible.
#
# Sur la carte NVIDIA via `nvidia-offload` quand la commande existe (PRIME
# offload) ; sinon sur le GPU par défaut. Sans gamescope (retiré le
# 2026-12-10) : en fenêtré, le client Unity déclare une taille fixe
# (WM_NORMAL_HINTS min = max), qu'Hyprland refuse de mettre en tiling ; une
# libX11 retouchée (ci-dessous) retire ces limites pour le seul client.
{ pkgs, ... }:

let
  # Le client Unity charge libX11.so.6 par dlopen et appelle
  # XSetWMNormalHints avec PMinSize = PMaxSize. On retire ces deux drapeaux
  # quand le processus est le client (game_x64/Albion-Online), pas le lanceur
  # Qt : Hyprland voit une fenêtre redimensionnable et la range en tiling, et
  # Unity suit la taille réelle que lui impose le gestionnaire de fenêtres.
  # Chargée par LD_LIBRARY_PATH, prioritaire sur /usr/lib du FHS.
  libx11Resizable = pkgs.libx11.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/SetNrmHint.c --replace-fail \
        'PResizeInc|PAspect|PBaseSize|PWinGravity));' \
        'PResizeInc|PAspect|PBaseSize|PWinGravity));
          {
            extern char *program_invocation_name;
            if (program_invocation_name &&
                strstr(program_invocation_name, "game_x64/Albion-Online"))
              data.flags &= ~(PMinSize | PMaxSize);
          }'
    '';
  });

  fhs = pkgs.buildFHSEnv {
    name = "albion-online-fhs";
    targetPkgs =
      p: with p; [
        # Lanceur Qt 6 (QtWebEngine) : le reste de Qt est livré avec lui.
        stdenv.cc.cc.lib
        zlib
        expat
        fontconfig
        freetype
        dbus
        e2fsprogs # libcom_err.so.2
        libgpg-error
        alsa-lib
        sqlite # NSS livré avec le lanceur (libsoftokn3) : base de certificats
        libdrm
        libxshmfence
        libx11
        libxcb
        libxkbcommon
        # Client Unity : bibliothèques chargées par dlopen.
        libGL
        libgbm
        vulkan-loader
        libpulseaudio
        systemd # libudev
        wayland
        libxcursor
        libxrandr
        libxi
        libxext
        libxinerama
        libxscrnsaver
      ];
    runScript = pkgs.writeShellScript "albion-exec" ''
      export LD_LIBRARY_PATH="${libx11Resizable}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      exec "$@"
    '';
  };

  albion = pkgs.writeShellScriptBin "albion-online" ''
    dir="''${XDG_DATA_HOME:-$HOME/.local/share}/albion-online"

    if [ "$1" = "--install" ]; then
      if [ ! -f "$2" ]; then
        echo "usage : albion-online --install <installateur Linux d'albiononline.com>" >&2
        exit 2
      fi
      mkdir -p "$dir"
      echo "Dossier d'installation à choisir : $dir"
      exec ${fhs}/bin/albion-online-fhs sh "$2"
    fi

    if [ ! -x "$dir/Albion-Online" ]; then
      msg="Albion n'est pas installé dans $dir. Télécharger l'installateur Linux sur https://albiononline.com/download puis lancer : albion-online --install <fichier>"
      echo "$msg" >&2
      ${pkgs.libnotify}/bin/notify-send "Albion Online" "$msg" 2>/dev/null || true
      exit 1
    fi

    # Le FHS remonte un /etc à lui : lancé depuis /etc/nixos (ou tout dossier
    # absent du FHS), bwrap échoue sur le chdir.
    cd "$dir"
    offload=()
    command -v nvidia-offload >/dev/null && offload=(nvidia-offload)

    # Toujours en fenêtré, à ALBION_RES (1600x900 par défaut, en pixels
    # physiques : XWayland a force_zero_scaling). En plein écran (que le jeu
    # remet de lui-même), il se croit en 1920×1080 à 0,0 alors qu'Hyprland le
    # range dans sa case : souris décalée ou ignorée.
    # Le lanceur choisit +fullscreen / +windowed d'après le `DisplayMode` du
    # profil graphique actif (0 plein écran, 1 fenêtré), pas d'après les
    # préférences Unity ; et il rejette une résolution absente des modes
    # qu'annonce XWayland (xrandr) en repassant en 1920×1080 plein écran.
    # Le lanceur prend la taille dans les préférences Unity.
    client="''${XDG_CONFIG_HOME:-$HOME/.config}/unity3d/Sandbox Interactive GmbH/Albion Online Client"
    res="''${ALBION_RES:-1600x900}"
    for profile in "$client"/Profiles/*.profile; do
      [ -f "$profile" ] &&
        ${pkgs.gnused}/bin/sed -E -i 's|("DisplayMode": *)[0-9]+|\11|' "$profile"
    done
    if [ -f "$client/prefs" ]; then
      ${pkgs.gnused}/bin/sed -E -i \
        -e 's|(name="Screenmanager Fullscreen mode" type="int">)[0-9]+|\13|' \
        -e 's|(name="Screenmanager Resolution Use Native" type="int">)[0-9]+|\10|' \
        -e "s|(name=\"Screenmanager Resolution Width\" type=\"int\">)[0-9]+|\1''${res%x*}|" \
        -e "s|(name=\"Screenmanager Resolution Height\" type=\"int\">)[0-9]+|\1''${res#*x}|" \
        "$client/prefs"
    fi

    exec "''${offload[@]}" ${fhs}/bin/albion-online-fhs "$dir/Albion-Online" "$@"
  '';
in
{
  environment.systemPackages = [
    albion
    (pkgs.makeDesktopItem {
      name = "albion-online";
      desktopName = "Albion Online";
      exec = "albion-online";
      icon = "applications-games";
      categories = [ "Game" ];
    })
  ];

  environment.persistence."/keep".users.aristide.directories = [
    ".local/share/albion-online" # le jeu (~7,5 Go)
    ".local/share/Sandbox Interactive GmbH" # lanceur : session, réglages
    ".config/Sandbox Interactive GmbH"
    # Réglages Unity du client, dont le mode d'affichage : « Screenmanager
    # Fullscreen mode » = 3 (fenêtré). En plein écran sans bordure (1), le jeu
    # se croit en 1920×1080 à 0,0 alors qu'Hyprland le garde dans sa case :
    # clics et souris décalés.
    ".config/unity3d"
  ];
}
