{ lib
, pkgs
, ...
}:

{
  # Private SSH hosts live in ~/.ssh/config.d/ (pulled in by the Include in
  # common/modules/ssh-config.nix) so hostnames never end up in this public repo.
  home.activation.sshConfigDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "$HOME/.ssh/config.d"
    run chmod 700 "$HOME/.ssh" "$HOME/.ssh/config.d"
  '';

  # id_ed25519 (the git signing key) is passphrase protected. Load it into the
  # agent at login so commits are signed without a prompt each time.
  # ksshaskpass asks once; with "Remember password" ticked the passphrase goes
  # into KWallet, which PAM unlocks at login, so later logins load it silently.
  systemd.user.services.ssh-add-keys = {
    Unit = {
      Description = "Load SSH keys into the agent";
      ConditionPathExists = "%h/.ssh/id_ed25519";
      Wants = [ "ssh-agent.service" ];
      After = [ "graphical-session.target" "ssh-agent.service" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      Environment = [
        "SSH_AUTH_SOCK=%t/ssh-agent"
        "SSH_ASKPASS=${pkgs.kdePackages.ksshaskpass}/bin/ksshaskpass"
        "SSH_ASKPASS_REQUIRE=force"
      ];
      ExecStart = "${pkgs.openssh}/bin/ssh-add %h/.ssh/id_ed25519";
      StandardInput = "null";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
