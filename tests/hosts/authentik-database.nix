# a dump of authentik's database with every migration applied; a host's own is long past them, and an emulated guest applies them for half an hour
{
  # keep-sorted start
  authentikComponents,
  hostPkgs,
  postgresql,
  # keep-sorted end
}:
hostPkgs.runCommand "host-vm-check-authentik-database.sql" {
  nativeBuildInputs = [postgresql];

  env = {
    AUTHENTIK_POSTGRESQL__HOST = "/build";
    AUTHENTIK_POSTGRESQL__USER = "authentik";
    AUTHENTIK_POSTGRESQL__NAME = "authentik";

    AUTHENTIK_SECRET_KEY = "host-vm-check";
  };
} ''
  initdb --pgdata=database --username=authentik --auth=trust --encoding=UTF8 --no-locale
  pg_ctl --pgdata=database --options="-c listen_addresses= -c unix_socket_directories=/build" --wait start
  createdb --host=/build --username=authentik authentik

  # `migrate.py` reads the source schemas from the working directory
  ln --symbolic ${authentikComponents.staticWorkdirDeps}/authentik
  ${authentikComponents.migrate}/bin/migrate.py

  pg_dump --host=/build --username=authentik --no-owner --file=$out authentik

  pg_ctl --pgdata=database --wait stop
''
