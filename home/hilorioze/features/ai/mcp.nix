{
  # keep-sorted start
  config,
  lib,
  pkgs,
  # keep-sorted end
  ...
}: {
  programs.mcp = {
    enable = true;

    servers = {
      # keep-sorted start block=yes newline_separated=yes
      airbnb = {
        command = lib.getExe pkgs.mcp-server-airbnb;

        # airbnb's robots.txt disallows the search pages, which the server refuses to fetch by default
        args = ["--ignore-robots-txt"];
      };

      fli.command = lib.getExe pkgs.fli;

      ghidra.command = lib.getExe pkgs.ghidra-mcp;

      kiwi.url = "https://mcp.kiwi.com";

      playwright = {
        command = lib.getExe pkgs.playwright-mcp-with-extension-token;

        args = [
          "--extension"
          "--executable-path=${lib.getExe config.programs.chromium.finalPackage}"

          # nixpkgs' wrapper defaults to `chromium`, which playwright treats as chrome for testing and starts with `--no-sandbox` when the browser isn't running yet; with `--executable-path` set, the channel only decides that flag
          "--browser=chrome"

          # let uploads and `run_code` scripts take any path instead of only the output dir and workspace
          "--allow-unrestricted-file-access"

          # keep snapshots and console logs out of the workspace (defaults to `./.playwright-mcp`)
          "--output-dir=${config.xdg.cacheHome}/playwright-mcp"
        ];

        # prevent nixpkgs' wrapper from forcing isolated mode, which takes precedence over `--extension`;
        # must be the profile that has the extension, since `--extension` opens its connect page with this `--user-data-dir`
        env.PLAYWRIGHT_MCP_USER_DATA_DIR = "${config.xdg.configHome}/chromium";
      };
      # keep-sorted end
    };
  };
}
