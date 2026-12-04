{ pkgs
, ...
}:

{
  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    #pidgin # removed in NixOS 26.11 (relied on gtk2); replaced by gajim
    gajim
    irssi
    _64gram
  ];
}
