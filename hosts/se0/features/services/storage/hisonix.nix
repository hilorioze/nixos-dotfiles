# the bucket of the latest rescue iso, which `build-iso.yaml` uploads
{
  # keep-sorted start
  config,
  lib,
  # keep-sorted end
  ...
}: {
  sops.secrets = let
    s3Secret.restartUnits = ["garage-setup.service"];
  in {
    # printf 'access-key-id: GK%s\nsecret-access-key: %s\n' $(, openssl rand -hex 12) $(, openssl rand -hex 32)
    "services/hisonix/storage/s3/access-key-id" = s3Secret;
    "services/hisonix/storage/s3/secret-access-key" = s3Secret;
  };

  systemd.services.garage-setup.script = lib.mkAfter ''
    access_key_id=$(<${config.sops.secrets."services/hisonix/storage/s3/access-key-id".path})
    secret_access_key=$(<${config.sops.secrets."services/hisonix/storage/s3/secret-access-key".path})

    garage bucket info hisonix >/dev/null 2>&1 || garage bucket create hisonix
    garage key info $access_key_id >/dev/null 2>&1 || garage key import --yes -n build-iso@nixos-dotfiles $access_key_id $secret_access_key
    garage bucket allow --read --write hisonix --key $access_key_id

    garage bucket website --allow hisonix # lets anyone read the bucket through `s3_web`
  '';
}
