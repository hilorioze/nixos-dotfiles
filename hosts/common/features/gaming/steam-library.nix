{
  users.groups.steam-library = {};

  systemd.tmpfiles.rules = [
    "d /var/lib/steam-library 2770 root steam-library -"
    "A+ /var/lib/steam-library - - - - default:group:steam-library:rwx" # new game files inherit group access, so either user's steam can update them
  ];
}
