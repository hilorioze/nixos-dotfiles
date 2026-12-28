{pkgs, ...}: let
  python3PackagesWithMcp1 = pkgs.python3Packages.overrideScope (python-final: _python-prev: {mcp = python-final.mcp_1;});
in
  {
    # keep-sorted start
    a2s = pkgs.callPackage ./a2s {};
    atomic-file = pkgs.python3Packages.callPackage ./atomic-file {};
    blender-openskp = pkgs.callPackage ./blender-openskp {};
    bluetooth-volume-snap = pkgs.callPackage ./bluetooth-volume-snap {};
    blutter = pkgs.callPackage ./blutter {};
    bspguy = pkgs.callPackage ./bspguy {};
    claude-account-profile = pkgs.python3Packages.callPackage ./claude-account-profile {};
    claude-code-checkout-claims = pkgs.callPackage ./claude-code-checkout-claims {};
    claude-code-gateway = pkgs.callPackage ./claude-code-gateway {};
    claude-code-quota-wrap-up = pkgs.callPackage ./claude-code-quota-wrap-up {};
    claude-code-rate-limits = pkgs.python3Packages.callPackage ./claude-code-rate-limits {};
    claude-code-status = pkgs.python3Packages.callPackage ./claude-code-status {};
    claude-code-status-line = pkgs.callPackage ./claude-code-status-line {};
    claude-code-with-node = pkgs.callPackage ./claude-code-with-node {};
    claude-code-worktree-cleanup = pkgs.callPackage ./claude-code-worktree-cleanup {};
    claude-desktop = pkgs.callPackage ./claude-desktop {};
    claude-history = pkgs.callPackage ./claude-history {};
    cliproxyapi-accounts = pkgs.python3Packages.callPackage ./cliproxyapi-accounts {};
    cliproxyapi-cooldown-reset = pkgs.callPackage ./cliproxyapi-cooldown-reset {};
    cliproxyapi-format = pkgs.python3Packages.callPackage ./cliproxyapi-format {};
    cliproxyapi-quotas = pkgs.callPackage ./cliproxyapi-quotas {};
    cliproxyapi-warmup = pkgs.callPackage ./cliproxyapi-warmup {};
    cs16-client = pkgs.callPackage ./cs16-client {};
    csldr = pkgs.callPackage ./csldr {};
    deadlocked = pkgs.callPackage ./deadlocked {};
    deadlocked-relay = pkgs.callPackage ./deadlocked-relay {};
    debian-signed-boot = pkgs.callPackage ./debian-signed-boot {};
    deploy-rs-guard = pkgs.callPackage ./deploy-rs-guard {};
    dynamic-telegram-bot-api-mcp = pkgs.callPackage ./dynamic-telegram-bot-api-mcp {};
    fli = python3PackagesWithMcp1.callPackage ./fli {}; # nixpkgs' fastmcp 3 requires mcp 1 until https://github.com/NixOS/nixpkgs/pull/563493 brings fastmcp 4
    ghidra-mcp = pkgs.python3Packages.callPackage ./ghidra-mcp {};
    ghidra-mcp-plugin = pkgs.callPackage ./ghidra-mcp-plugin {};
    half-life-asset-manager = pkgs.callPackage ./half-life-asset-manager {};
    hermes-cliproxyapi-quotas = pkgs.callPackage ./hermes-cliproxyapi-quotas {};
    hermes-open-topic = pkgs.callPackage ./hermes-open-topic {};
    host-vm-check = pkgs.callPackage ./host-vm-check {};
    k1tty-tools = pkgs.callPackage ./k1tty-tools {};
    mcp-for-blender = python3PackagesWithMcp1.callPackage ./mcp-for-blender {}; # imports `mcp.server.fastmcp`, which mcp 2 removed
    mcp-server-airbnb = pkgs.callPackage ./mcp-server-airbnb {};
    mcpproxy = pkgs.callPackage ./mcpproxy {};
    openskp = pkgs.python3Packages.callPackage ./openskp {};
    patchright-core = pkgs.callPackage ./patchright-core {};
    playwright-mcp-with-extension-token = pkgs.callPackage ./playwright-mcp-with-extension-token {};
    quickshare = pkgs.callPackage ./quickshare {};
    steam-broker = pkgs.callPackage ./steam-broker {};
    tailnet-wake = pkgs.python3Packages.callPackage ./tailnet-wake {};
    tapo-recordings = pkgs.callPackage ./tapo-recordings {};
    telegram-bot-api = pkgs.callPackage ./telegram-bot-api {};
    thermalmonitor = pkgs.callPackage ./thermalmonitor {};
    ublue-kernel = pkgs.callPackage ./ublue-kernel {};
    vicelauncher = pkgs.callPackage ./vicelauncher {};
    xash3d-fwgs = pkgs.callPackage ./xash3d-fwgs {};
    yaas = pkgs.callPackage ./yaas {inherit (pkgs.unstablePkgs) flutter347;}; # 26.11's `buildFlutterApplication` takes `extraWrapProgramArgs` only as a string
    # keep-sorted end
  }
  // builtins.mapAttrs (name: _: pkgs.callPackage ./chromium-extensions {inherit name;}) (builtins.fromJSON (builtins.readFile ./chromium-extensions/sources.json))
