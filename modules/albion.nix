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
# offload) ; sinon sur le GPU par défaut. Le tout dans gamescope (remis le
# 2026-12-04) : en fenêtré, le client Unity fixe sa taille (min = max),
# qu'Hyprland 0.57 refuse de mettre en tiling, règle de fenêtre ou
# dispatcher compris ; la fenêtre de gamescope, elle, se redimensionne.
{ pkgs, ... }:

let
  # gamescope 3.17 n'applique `-S fill` qu'entre la fenêtre du jeu et l'écran
  # imbriqué ; de l'écran imbriqué à sa fenêtre Wayland, c'est toujours `fit`
  # (bandes noires). Le patch fait couvrir la fenêtre en mode fill, et rogne
  # aussi les bords gauche/haut dans le backend Wayland (seuls droite/bas
  # l'étaient).
  gamescope = pkgs.gamescope.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../pkgs/gamescope-fill-crop.patch ];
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
    runScript = pkgs.writeShellScript "albion-exec" ''exec "$@"'';
  };

  # Enfant direct de gamescope. Le script `Albion-Online` du jeu lance le
  # lanceur Qt en arrière-plan (`… &`) et rend la main aussitôt ; gamescope,
  # qui s'arrête dès que son enfant quitte, emportait le lanceur avec lui.
  # On attend donc tant qu'un processus dont l'exécutable est dans le dossier
  # du jeu tourne (lanceur, client Unity, relance après mise à jour).
  albionUnderGamescope = pkgs.writeShellScript "albion-gamescope-child" ''
    dir="$1"
    shift
    ${fhs}/bin/albion-online-fhs "$dir/Albion-Online" "$@"
    # Trois relevés vides de suite (~6 s) avant de conclure : le lanceur se
    # ferme dans la même dizaine de millisecondes où il démarre le client, et
    # un seul relevé tombait entre les deux (client tué par gamescope).
    misses=0
    while [ "$misses" -lt 3 ]; do
      found=0
      for p in /proc/[0-9]*; do
        case "$(readlink "$p/exe" 2>/dev/null)" in
          "$dir"/*)
            found=1
            break
            ;;
        esac
      done
      if [ "$found" = 1 ]; then misses=0; else misses=$((misses + 1)); fi
      sleep 2
    done
  '';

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

    # Sans gamescope (ALBION_GAMESCOPE=0) : fenêtre X11 à taille fixe, que
    # Hyprland laisse flottante.
    if [ "''${ALBION_GAMESCOPE:-1}" = 0 ]; then
      exec "''${offload[@]}" ${fhs}/bin/albion-online-fhs "$dir/Albion-Online" "$@"
    fi

    # gamescope imbriqué : le jeu tourne dans son propre XWayland à
    # ALBION_RES (1920x1080 par défaut, la définition des écrans de bernanos),
    # gamescope le met à l'échelle dans une fenêtre Wayland redimensionnable,
    # donc rangée en tiling comme les autres. Lancé lui-même sous
    # nvidia-offload pour composer sur le même GPU que le jeu.
    # Mise à l'échelle (ALBION_SCALER) : `fill` (défaut) remplit la fenêtre et
    # rogne ce qui dépasse, centré — panneau ouvert, la fenêtre rétrécit et
    # les bords gauche/droit de l'image sont coupés au lieu de bandes noires ;
    # `fit` montre toute l'image avec bandes noires.
    res="''${ALBION_RES:-1920x1080}"
    w="''${res%x*}" h="''${res#*x}"
    exec "''${offload[@]}" ${gamescope}/bin/gamescope \
      -w "$w" -h "$h" -W "$w" -H "$h" -S "''${ALBION_SCALER:-fill}" -- \
      ${albionUnderGamescope} "$dir" "$@"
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
