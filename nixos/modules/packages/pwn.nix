{ inputs
, pkgs
, ...
}:

let
  # Built against the host pkgs, like pwndbg's own flake does internally.
  # (The local capstone fuzz-target patch was dropped: capstone >= 5.0.9 only
  # adds fuzz_disasm under CAPSTONE_BUILD_TESTS, which its setup.py disables.)
  pwndbg = import "${inputs.pwndbg}/nix/pwndbg.nix" {
    inherit pkgs;
    groups = [
      "gdb"
    ];
    inputs = inputs.pwndbg.inputs // {
      self = inputs.pwndbg;
    };
  };
in
{
  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    edb
    pwndbg
    gef
    gdb
  ];
}
