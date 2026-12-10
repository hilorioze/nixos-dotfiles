{config, ...}: {
  sops = {
    secrets = {
      # keep-sorted start
      "credentials/android/signing/keystore" = {};
      "credentials/android/signing/password" = {};
      # keep-sorted end
    };

    templates."apps/gradle/gradle.properties" = {
      content = ''
        hiloriozeKeystore=${config.sops.secrets."credentials/android/signing/keystore".path}
        hiloriozeKeystorePassword=${config.sops.placeholder."credentials/android/signing/password"}
      '';

      path = "${config.home.homeDirectory}/.gradle/gradle.properties";
    };
  };
}
