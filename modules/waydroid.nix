# Waydroid : Android (LineageOS) dans un conteneur LXC qui partage le noyau.
# Remis le 2026-12-03 à côté de l'émulateur Android de Google, pour les jeux
# que l'émulateur ne fait pas tourner (anti-triche qui le détecte, p. ex.
# FairGuard). L'émulateur a été retiré le 2026-12-04 : Waydroid reste seul.
#
# Rendu par Mesa uniquement : le pilote propriétaire NVIDIA n'a pas de
# version Android, donc Waydroid dessine sur l'iGPU Intel. La configuration
# vit hors du dépôt, dans /var/lib/waydroid (sous `/`, non effacé par
# l'impermanence) : `waydroid_base.prop` y fixe `gralloc.gbm.device=
# /dev/dri/renderD128` (Intel) et `ro.hardware.vulkan=intel`.
#
# Usage : `waydroid session start` puis `waydroid show-full-ui`, ou une appli
# depuis le lanceur ; `sudo waydroid init` seulement si /var/lib/waydroid a
# disparu.
{ pkgs, ... }:

{
  virtualisation.waydroid = {
    enable = true;
    # waydroid-net.sh en nftables : la variante iptables appelle
    # iptables-legacy, dont le module `ip_tables` n'existe plus dans le noyau
    # 6.18 (« Table does not exist »). Le module ne la choisit d'office que
    # sous `networking.nftables.enable`, pas avec iptables-nft comme ici.
    package = pkgs.waydroid-nftables;
  };

  # Sans ça, Android n'a pas de réseau : le pare-feu NixOS rejette sur
  # waydroid0 les requêtes DHCP (UDP 67) et DNS (53) que le conteneur envoie
  # au dnsmasq de waydroid-net.sh, donc pas d'adresse IP ni de résolution.
  # Seuls ces deux services sont ouverts, pas toute l'interface.
  networking.firewall.interfaces.waydroid0 = {
    allowedUDPPorts = [
      53
      67
    ];
    allowedTCPPorts = [ 53 ];
  };

  # waydroid-helper : installe les extensions de l'image, dont la traduction
  # ARM (libhoudini sur Intel, sinon libndk) — sans elle l'image x86_64
  # n'annonce que `x86_64,x86` et le Play Store refuse les jeux arm64
  # (« not compatible »). Pas de module NixOS : on câble à la main son
  # service D-Bus système (id.waydro.Mount, activé à la demande), son
  # action polkit (lue depuis systemPackages) et `waydroid-mount`.
  environment.systemPackages = [ pkgs.waydroid-helper ];
  # waydroid-helper installe ses extensions par `pkexec waydroid-cli …`, et
  # nixpkgs ne crée plus le pkexec setuid par défaut (« pkexec must be
  # setuid root »). Le prix : un binaire setuid de plus, sous polkit — qui
  # demande le mot de passe (pas de reconnaissance faciale, cf. head.nix).
  security.polkit.enablePkexecWrapper = true;
  services.dbus.packages = [ pkgs.waydroid-helper ];
  systemd.packages = [ pkgs.waydroid-helper ];
  systemd.services.waydroid-mount.wantedBy = [ "multi-user.target" ];

  # Le /data d'Android (applis installées, compte Google, propriétés
  # `persist.*`) vit dans le home, effacé à chaque démarrage sans ça. Dont
  # `persist.waydroid.fake_touch = *` (posé le 2026-12-04 par
  # `waydroid prop set`) : les clics souris arrivent aux applis comme des
  # appuis tactiles — certains jeux ignorent les événements souris.
  environment.persistence."/keep".users.aristide.directories = [
    ".local/share/waydroid"
  ];
}
