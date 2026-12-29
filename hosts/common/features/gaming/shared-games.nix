{
  users.groups.games = {};

  systemd.tmpfiles.rules = [
    "d /var/lib/games 2770 root games -"
    "A+ /var/lib/games - - - - default:group:games:rwx" # new game files inherit group access, so either user's launcher can update them

    # keep-sorted start
    "d /var/lib/games/SteamLibrary 2770 root games -"
    "d /var/lib/games/SteamLibrary/steamapps 2770 root games -"
    # keep-sorted end
  ];
}
