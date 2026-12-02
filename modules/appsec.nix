{
  # Application-security tooling beside the dev setup, on every host.
  flake.modules.homeManager.dev =
    {
      lib,
      osConfig ? { },
      pkgs,
      ...
    }:
    {
      home.packages =
        with pkgs;
        [
          # semgrep is left out: nixpkgs' 1.180.0 fails to build (patchelf) and,
          # once patched, crashes on import against mcp 2.x.
          ast-grep # structural search and rewrite (sg)
          nuclei # templated web scanning
          ffuf # web fuzzing
        ]
        # gdb can't debug natively on Apple silicon (lldb covers macOS);
        # strace/ltrace are Linux syscalls/ELF only, and proot already owns ptrace on Nix-on-Droid.
        ++ lib.optionals (stdenv.hostPlatform.isLinux && !(osConfig ? android-integration)) [
          gdb
          gef # exploit-dev gdb extension (pwndbg isn't in nixpkgs): gef ./binary
          strace
          ltrace
        ];
    };
}
