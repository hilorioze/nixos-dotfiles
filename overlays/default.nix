{inputs}: [
  (final: _prev: import ../packages {pkgs = final;}) # apply local packages first so later overlays can override them

  # keep-sorted start by_regex=inputs\.([\w-]+)
  inputs.cstrike-mod.overlays.default
  inputs.firefox-addons.overlays.default
  inputs.freesmlauncher.overlays.default
  inputs.hilot.overlays.default
  inputs.mud.overlays.default
  inputs.nix-vscode-extensions.overlays.default
  # keep-sorted end

  # must precede the local overlays that extend it
  (final: _prev: {
    unstablePkgs = import inputs.nixpkgs-unstable {
      localSystem = final.stdenv.hostPlatform.system;

      inherit (final) config;
    };

    unstableSmallPkgs = import inputs.nixpkgs-unstable-small {
      localSystem = final.stdenv.hostPlatform.system;

      inherit (final) config;
    };
  })

  # keep-sorted start
  (import ./age-plugin-tpm-p256tagv2)
  (import ./ayugram-desktop-hide-icu-symbols)
  (import ./chiaki-ng-aia-default-trust-store)
  (import ./claude-code-alsa-rpath)
  (import ./cliproxyapi-claude-chat-web-search)
  (import ./cliproxyapi-codex-input-audio)
  (import ./cliproxyapi-response-model-prefix)
  (import ./determinate-nix inputs.determinate-nix)
  (import ./devenv-unstable)
  (import ./gnupg-pcsc-shared-reselect-fix)
  (import ./gpu-screen-recorder-drm-master-fix)
  (import ./gpu-screen-recorder-ui-unused-gpu-fix)
  (import ./headscale-wake-on-lan-grants)
  (import ./hermes-agent inputs.hermes-agent)
  (import ./hermes-agent/source.nix inputs.hermes-agent)
  (import ./konsole-wayland-tab-dnd-fix)
  (import ./kwin-drop-drm-master)
  (import ./kwin-placement-restore-work-area)
  (import ./kwin-wake-screens-after-sleep)
  (import ./memtest86-efi)
  (import ./miniupnpd-delete-range-ownership)
  (import ./niks3-smaller-deletion-batches)
  (import ./niks3-upstream-cache-filter)
  (import ./nix-update-read-write-mode)
  (import ./nix-update-skip-package-environment)
  (import ./nix-update-skip-update)
  (import ./nix-update-unstable)
  (import ./nsncd-overflow-threads)
  (import ./patchright-core-tab-buffer-limits)
  (import ./pear-desktop-sponsorblock-replaced-video)
  (import ./pear-desktop-video-toggle-video-mode)
  (import ./plasma-pa-volume-step-snap)
  (import ./plasma-workspace-media-keys-no-repeat)
  (import ./plasma-workspace-notify-blocked-sleep)
  (import ./plasma-workspace-ungrouped-task-reordering)
  (import ./playwright-mcp-patchright)
  (import ./pytapo-aiofiles)
  (import ./return-youtube-dislikes-data-collection-no-prompt)
  (import ./silent-sddm-double-scale-fix inputs.silent-sddm)
  (import ./sops-install-secrets-decrypt-files-once inputs.sops-nix)
  (import ./spectacle-copy-save)
  (import ./spectacle-ocr-clipboard-fix)
  (import ./spectacle-ocr-save)
  (import ./spectacle-region-select-all)
  (import ./spice-gtk-geosystem-dongle-no-reset)
  (import ./switch-to-configuration-user-units-after-wrappers)
  (import ./tailscale-multiple-wake-macs)
  (import ./traefik-skip-unused-cert-renewal)
  (import ./yubikey-touch-detector-retry-flood-refusal)
  # keep-sorted end
]
