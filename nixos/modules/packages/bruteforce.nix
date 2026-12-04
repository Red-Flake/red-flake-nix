{ pkgs
, ...
}:

{
  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    ffuf
    feroxbuster
    gobuster
    kerbrute
    hashcat
    john
    jwtcrack
    thc-hydra
    ncrack
    dirsearch # top-level app since 26.11; python313Packages.dirsearch needs >= 3.14
    # python313Packages.patator # is marked as broken
    fcrackzip
    medusa
  ];
}
