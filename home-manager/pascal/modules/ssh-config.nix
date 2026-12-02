{ lib
, ...
}:

# Private SSH hosts live in ~/.ssh/config.d/ (pulled in by the Include in
# common/modules/ssh-config.nix) so hostnames never end up in this public repo.
{
  home.activation.sshConfigDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "$HOME/.ssh/config.d"
    run chmod 700 "$HOME/.ssh" "$HOME/.ssh/config.d"
  '';
}
