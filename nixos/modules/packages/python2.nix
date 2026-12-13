{ inputs
, lib
, pkgs
, ...
}:

let
  # Python 2 was removed from nixpkgs in 26.11; take it from the pinned 26.05
  # rev. Imported with the shared config because python27 is marked insecure.
  pkgsPython2 = import inputs.nixpkgs-python2 {
    inherit (pkgs.stdenv.hostPlatform) system;
    config = import ../../shared/nixpkgs-config.nix;
  };
in
{
  environment.systemPackages = [
    # lowPrio: python27Full also ships bin/python, pydoc, idle, python-config.
    # Let python3 own those names; Python 2 stays reachable as python2/python2.7.
    (lib.lowPrio pkgsPython2.python27Full)
  ];
}
