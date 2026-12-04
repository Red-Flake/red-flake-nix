{ pkgs
, ...
}:

{
  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    evil-winrm
    evil-winrm-py
    openssh
    freerdp
    #rdesktop # removed in NixOS 26.11 (unmaintained upstream); for kiosk/no-login RDP use: xfreerdp /v:HOST /sec:nla:off /cert:ignore
    remmina
    moonlight-qt
  ];
}
