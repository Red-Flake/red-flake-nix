{ pkgs
, ...
}:

let
  revSSHkey = builtins.readFile ./ssh/id_reverse-ssh;
  scriptWriteRevSSHKey = pkgs.writeShellScript "write-ssh-key" ''
    #!/run/current-system/sw/bin/bash
    # Check if ~/.ssh exists, if not, create it
    if [ ! -d "$HOME/.ssh" ]; then
      mkdir -p $HOME/.ssh
      chmod 700 $HOME/.ssh
    fi
    # Write the SSH key only if the file doesn't already exist
    if [ ! -f "$HOME/.ssh/id_reverse-ssh" ]; then
      echo "${revSSHkey}" > $HOME/.ssh/id_reverse-ssh
    fi
  '';
in
{
  # systemd user service to run the script to create the key
  systemd.user.services.writesshkey = {
    Unit = {
      Description = "Write reverse-ssh private key";
      After = [ "default.target" ]; # Ensure the user session is ready before running
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
    Service = {
      ExecStart = "${scriptWriteRevSSHKey}";
      ExecStartPost = ''
        ${pkgs.bash}/bin/bash -c '${pkgs.toybox}/bin/chmod 600 %h/.ssh/id_reverse-ssh' || true
      '';
      Type = "oneshot"; # Ensures the service runs once and exits
      RemainAfterExit = true; # Keep the service status as 'active' after it finishes
    };
  };

  # Set ~/.ssh/config for reverse-ssh
  home.file.".ssh/config" = {
    text = ''
      # Host entries kept outside this repo (see pascal/modules/ssh-config.nix)
      Include ~/.ssh/config.d/*

      Host target
          Hostname 127.0.0.1
          Port 8888
          IdentityFile ~/.ssh/id_reverse-ssh
          IdentitiesOnly yes
          StrictHostKeyChecking no
          UserKnownHostsFile /dev/null
          SetEnv TERM=xterm-256color

      Host *
          HostKeyAlgorithms +ssh-rsa,rsa-sha2-256,rsa-sha2-512,ecdsa-sha2-nistp256,ssh-ed25519
          PubkeyAcceptedKeyTypes +ssh-rsa,rsa-sha2-256,rsa-sha2-512,ecdsa-sha2-nistp256,ssh-ed25519
          KexAlgorithms +diffie-hellman-group14-sha256,curve25519-sha256,diffie-hellman-group14-sha1
          Ciphers +aes128-ctr,aes192-ctr,aes256-ctr,chacha20-poly1305@openssh.com
          MACs +hmac-sha2-256,hmac-sha2-512,hmac-sha1
          SetEnv TERM=xterm-256color
    '';
    force = true;
  };

}
