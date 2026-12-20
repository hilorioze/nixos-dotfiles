{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: let
  modelShard = "${config.services.llama-cpp.modelId}-00001-of-00002.gguf";
in {
  services.llama-cpp = {
    enable = true;

    modelId = "Qwen4-35B-A3B-abliterated-UD-IQ4_XS";

    package = pkgs.unstablePkgs.pkgsCuda.llama-cpp; # qwen4 needs llama.cpp b12971 or later; the cuda variant comes from cache.nixos-cuda.org

    settings = {
      port = 8081; # `llama-cpp-proxy.socket` takes the default port

      cors-origins = "localhost"; # keep remote websites from managing local models

      # router mode adds load and unload buttons to the web ui
      models-preset = (pkgs.formats.ini {}).generate "llama-cpp-models.ini" {
        ${config.services.llama-cpp.modelId}.model = "/var/lib/llama-cpp/${modelShard}"; # the second shard next to it holds the per-layer embeddings
      };

      sleep-idle-seconds = 300; # release the model even with the web ui open

      ctx-size = 65536; # 128k moves more experts to ram: ~26 instead of ~36 tokens/s at 64k deep on hilonix

      fit-target = 768; # the default 1024 MiB vram margin moves more experts to ram: ~33 instead of ~42 tokens/s on hilonix

      flash-attn = "on";

      # the halved kv cache leaves vram for more experts: ~46 instead of ~44 tokens/s, ~930 instead of ~730 prompt tokens/s on hilonix
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";

      ubatch-size = 1024; # ~1170 instead of ~930 prompt tokens/s on hilonix, ~730 instead of ~510 on lelonix; 2048 takes vram from the experts and drops generation to ~41 tokens/s on hilonix
    };
  };

  systemd = {
    sockets.llama-cpp-proxy = {
      wantedBy = ["sockets.target"];

      listenStreams = ["127.0.0.1:8080"];
    };

    services = {
      llama-cpp-proxy = {
        after = ["llama-cpp.service"];
        requires = ["llama-cpp.service"];

        serviceConfig = {
          DynamicUser = true;

          ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd --exit-idle-time=${toString config.services.llama-cpp.settings.sleep-idle-seconds}s 127.0.0.1:${toString config.services.llama-cpp.settings.port}";
        };
      };

      llama-cpp = {
        wantedBy = lib.mkForce []; # started on the first connection to `llama-cpp-proxy.socket`

        unitConfig.StopWhenUnneeded = true; # stop the router once the proxy exits

        serviceConfig = {
          # generate only on cpu time the desktop leaves free
          CPUSchedulingPolicy = "batch";
          Nice = 19;

          ExecStartPre = lib.getExe (pkgs.writeShellApplication {
            name = "llama-cpp-fetch-model";

            runtimeInputs = with pkgs; [
              # keep-sorted start
              coreutils
              curl
              # keep-sorted end
            ];

            excludeShellChecks = (import ../../../../shared.nix).ignoredShellcheckRules;

            text = ''
              fetch_shard() {
                local name=$1 hash=$2

                # a shard gets its final name only after its hash matched
                if [[ -e $name ]]; then
                  return
                fi

                # pinned to a commit: the repository replaces files under the same names
                curl --location --fail --continue-at - --output $name.part https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-UD-GGUF/resolve/f0341d188c5a9b7b1189705216afc071a94646c7/UD-IQ4_XS/$name

                sha256sum --check --strict <<<"$hash  $name.part"

                # a crash must not leave a partly written shard under its final name
                sync $name.part
                mv $name.part $name
                sync .
              }

              fetch_shard ${modelShard} 7cfc30e5159a67346061c2084cf4e65f068b2b0ad17c12f255903767acdf317f
              fetch_shard ${config.services.llama-cpp.modelId}-00002-of-00002.gguf 419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4
            '';
          });

          # the proxy connects only once the router is listening
          ExecStartPost = lib.getExe (pkgs.writeShellApplication {
            name = "llama-cpp-wait-ready";

            runtimeInputs = [pkgs.curl];

            text = ''
              until curl --silent --fail --output /dev/null http://127.0.0.1:${toString config.services.llama-cpp.settings.port}/health; do
                sleep 1
              done
            '';
          });

          TimeoutStartSec = "infinity"; # the first start downloads 32 GB
        };
      };
    };
  };
}
