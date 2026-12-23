{
  # Impeccable design skill and its design-check hooks.
  # The release bundle is the officially built per-harness skill tree; the
  # engine binary is pinned per platform so the hooks run offline and never
  # download into ~/.impeccable on first edit.
  flake.modules.homeManager.dev =
    { pkgs, ... }:
    let
      version = "4.13.20";
      engineVersion = "0.1.55";

      bundle = pkgs.fetchzip {
        url = "https://github.com/pbakaus/impeccable/releases/download/skill-v${version}/universal.zip";
        hash = "sha256-xNTPa6omXq3GZ0aKHEq0S5muv+L98e5Gb6u+daX/Qt4=";
        stripRoot = false;
      };

      # Digests from engine-checksums.txt in the skill bundle.
      engines = {
        x86_64-linux = {
          asset = "impeccable-linux-x64";
          dir = "linux-x64";
          hash = "sha256-VPCryzjhwF5hr4N07OybueRBOPf33vobY9nr7AZpwpU=";
        };
        aarch64-linux = {
          asset = "impeccable-linux-arm64";
          dir = "linux-arm64";
          hash = "sha256-DxDA1gHAOmc67wZZV4ojjmRkq7y4muaJPYIS5LXpYbc=";
        };
        aarch64-darwin = {
          asset = "impeccable-darwin-arm64";
          dir = "darwin-arm64";
          hash = "sha256-LDBCqOxDI6lhoQ04kpKvjvM7Ha9v6kgThdxVeWWUTR4=";
        };
        x86_64-darwin = {
          asset = "impeccable-darwin-x64";
          dir = "darwin-x64";
          hash = "sha256-qxrIuKuTbnDkN9miSB/c6arISFnGFy4UH6ZP2QcqYa8=";
        };
      };
      engineInfo =
        engines.${pkgs.stdenv.hostPlatform.system}
          or (throw "impeccable: no engine asset for ${pkgs.stdenv.hostPlatform.system}");
      engine = pkgs.fetchurl {
        url = "https://github.com/pbakaus/impeccable/releases/download/engine-v${engineVersion}/${engineInfo.asset}";
        hash = engineInfo.hash;
      };

      skill = pkgs.runCommand "impeccable-skill-${version}" { } ''
        mkdir -p $out/.agents/skills $out/.pi/skills $out/.pi/extensions $out/.claude/agents
        cp -r ${bundle}/.agents/skills/impeccable $out/.agents/skills/
        cp -r ${bundle}/.pi/skills/impeccable $out/.pi/skills/
        cp -r ${bundle}/.pi/extensions/impeccable-design-hook $out/.pi/extensions/
        cp -r ${bundle}/.claude/agents/. $out/.claude/agents/
        chmod -R u+w $out
        for dir in .agents/skills/impeccable .pi/skills/impeccable; do
          install -Dm755 ${engine} "$out/$dir/scripts/bin/${engineInfo.dir}/impeccable"
        done
      '';
    in
    {
      home.file = {
        # Canonical skill tree; ai-skills-sync links it into ~/.claude/skills
        # and ~/.gemini/config/skills, and Pi, Codex, Zed and OpenCode read it
        # directly.
        ".agents/skills/impeccable" = {
          source = "${skill}/.agents/skills/impeccable";
          force = true;
        };
        # Pi's own copy (Pi-flavoured SKILL.md) next to the design-check
        # extension, which runs the launcher on write/edit results and at
        # turn end.
        ".pi/agent/skills/impeccable" = {
          source = "${skill}/.pi/skills/impeccable";
          force = true;
        };
        ".pi/agent/extensions/impeccable-design-hook" = {
          source = "${skill}/.pi/extensions/impeccable-design-hook";
          force = true;
        };
        # Claude Code subagents used by critique and audit.
        ".claude/agents/impeccable-asset-producer.md" = {
          source = "${skill}/.claude/agents/impeccable-asset-producer.md";
          force = true;
        };
        ".claude/agents/impeccable-documenter.md" = {
          source = "${skill}/.claude/agents/impeccable-documenter.md";
          force = true;
        };
        ".claude/agents/impeccable-finish-reviewer.md" = {
          source = "${skill}/.claude/agents/impeccable-finish-reviewer.md";
          force = true;
        };
        ".claude/agents/impeccable-manual-edit-applier.md" = {
          source = "${skill}/.claude/agents/impeccable-manual-edit-applier.md";
          force = true;
        };
        ".claude/agents/impeccable-motion-reviewer.md" = {
          source = "${skill}/.claude/agents/impeccable-motion-reviewer.md";
          force = true;
        };
      };
    };
}
