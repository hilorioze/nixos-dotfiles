{lib, ...}: {
  users.groups.games = {};

  systemd.tmpfiles.rules =
    lib.concatMap (directory: [
      "d ${directory} 2770 root games -"
      "a+ ${directory} - - - - default:group:games:rwx" # new game files inherit group access, so either user's launcher can update them; not `A+`, which goes through every game file on each boot
    ]) [
      # keep-sorted start
      "/var/lib/games"
      "/var/lib/games/SteamLibrary"
      "/var/lib/games/SteamLibrary/steamapps"
      # keep-sorted end
    ];
}
