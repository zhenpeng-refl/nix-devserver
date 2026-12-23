{ config, pkgs, lib, ... }:

{
  home.username = "zhenpeng";
  home.homeDirectory = "/home/zhenpeng";
  home.stateVersion = "25.05";

  # `uv tool install` puts binaries (e.g. keyring, which uv shells out to for
  # Artifact Registry auth) here; fish does not add it on its own.
  home.sessionPath = [ "$HOME/.local/bin" ];

  # Needed on non-NixOS so nix-installed apps integrate properly.
  targets.genericLinux.enable = true;

  home.packages = with pkgs; [
    uv
    gh
    claude-code
    codex
    antigravity-cli
    opencode
    bubblewrap
    herdr
    (writeShellScriptBin "vim" ''exec nvim "$@"'')
  ];

  programs.fish = {
    enable = true;
    shellAliases = {
      glogin = "gcloud auth login --update-adc --quiet";
    };
    # Shells descend from sshd and tailscaled, which the dev-vms oom-guard
    # feature pins at OOM score -1000 so the VM stays reachable. Reset to 0 so
    # earlyoom and the kernel can still kill what the shell starts. Same as
    # /etc/oom-guard-session.sh, which only zsh and sh/bash source.
    shellInit = ''
      if test -w /proc/self/oom_score_adj
          set -l adj (string trim </proc/self/oom_score_adj)
          if string match -q -- '-*' $adj
              echo 0 >/proc/self/oom_score_adj 2>/dev/null
          end
      end
    '';
    interactiveShellInit = ''
      set -g fish_greeting
    '';
  };

  xdg.configFile."herdr/config.toml".text = ''
    onboarding = false

    [theme]
    name = "gruvbox-light"
  '';

  # agy (antigravity-cli) rewrites its own settings.json (approved commands,
  # trusted workspaces, model), so home-manager must not own the file. Merge
  # the keys pinned here into it on every switch and leave the rest to agy.
  # Auto mode needs agy's terminal sandbox; see agyAppArmor below.
  home.activation.agySettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    agy_settings="$HOME/.gemini/antigravity-cli/settings.json"
    agy_current='{}'
    if [ -s "$agy_settings" ]; then
      agy_current=$(cat "$agy_settings")
    fi
    agy_merged=$(printf '%s' "$agy_current" \
      | ${lib.getExe pkgs.jq} --argjson pinned '${builtins.toJSON { agentMode = "auto"; }}' '. * $pinned')
    run mkdir -p "$(dirname "$agy_settings")"
    run install -m 600 /dev/stdin "$agy_settings" <<< "$agy_merged"
  '';

  # agy's terminal sandbox creates user namespaces, which Ubuntu's AppArmor
  # denies to unconfined programs (kernel.apparmor_restrict_unprivileged_userns
  # = 1), so agy drops auto mode back to default. Like the profiles Ubuntu
  # ships for browsers, this one confines nothing and only grants `userns` to
  # the exact agy store path, so a new agy version needs a new profile.
  # Home-manager can't write /etc: the switch installs and reloads it with
  # passwordless sudo whenever it differs from the installed copy.
  home.activation.agyAppArmor =
    let
      profile = pkgs.writeText "antigravity-cli.apparmor" ''
        abi <abi/4.0>,
        include <tunables/global>

        profile antigravity-cli ${lib.getExe' pkgs.antigravity-cli "agy"} flags=(unconfined) {
          userns,
        }
      '';
    in
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      agy_profile=/etc/apparmor.d/antigravity-cli
      if ! ${pkgs.diffutils}/bin/cmp -s ${profile} "$agy_profile"; then
        if /usr/bin/sudo -n true 2>/dev/null; then
          run /usr/bin/sudo -n install -m 644 ${profile} "$agy_profile"
          run /usr/bin/sudo -n /usr/sbin/apparmor_parser -r "$agy_profile"
        else
          warnEcho "agy sandbox: no passwordless sudo; install ${profile} as $agy_profile, then run apparmor_parser -r on it"
        fi
      fi
    '';

  # Same userns restriction as agy above: bwrap can't build its sandbox
  # without user namespaces. Grant `userns` to the exact bwrap store path;
  # a new bubblewrap version needs a new profile.
  home.activation.bwrapAppArmor =
    let
      profile = pkgs.writeText "bwrap.apparmor" ''
        abi <abi/4.0>,
        include <tunables/global>

        profile nix-bwrap ${lib.getExe' pkgs.bubblewrap "bwrap"} flags=(unconfined) {
          userns,
        }
      '';
    in
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      bwrap_profile=/etc/apparmor.d/nix-bwrap
      if ! ${pkgs.diffutils}/bin/cmp -s ${profile} "$bwrap_profile"; then
        if /usr/bin/sudo -n true 2>/dev/null; then
          run /usr/bin/sudo -n install -m 644 ${profile} "$bwrap_profile"
          run /usr/bin/sudo -n /usr/sbin/apparmor_parser -r "$bwrap_profile"
        else
          warnEcho "bwrap sandbox: no passwordless sudo; install ${profile} as $bwrap_profile, then run apparmor_parser -r on it"
        fi
      fi
    '';

  programs.git = {
    enable = true;
    settings.user = {
      name = "zhenpeng-refl";
      email = "zhenpeng@reflection.ai";
    };
  };

  # NvChad ships its own wrapped nvim, so programs.neovim must stay disabled.
  # ~/.config/nvim is re-copied from the nix store on every switch; customize
  # through chadrcConfig / extraPlugins / extraConfig here, not in that dir.
  programs.nvchad = {
    enable = true;
    backup = false;
  };

  # The dev-VM mise config (overwritten by `nephos up`) also pins these;
  # skip them in mise so the nix-installed versions win on PATH.
  home.sessionVariables.MISE_DISABLE_TOOLS = "npm:@anthropic-ai/claude-code";

  home.sessionVariables.REFLECTION_USERNAME = "zhenpeng-refl";

  home.sessionVariables.DD_SITE = "us5.datadoghq.com";

  # Claude Code keeps session scratchpads and task outputs under /tmp by
  # default, which the boot-time /tmp cleanup wipes.
  home.sessionVariables.CLAUDE_CODE_TMPDIR = "${config.home.homeDirectory}/claude-tmp";

  programs.mise = {
    enable = true;
    enableFishIntegration = true;
  };

  programs.home-manager.enable = true;
}
