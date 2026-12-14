# Git HTTPS credentials from sops-nix (see SECRETS.md)
{ lib, osConfig, ... }:
let
  secret = lib.attrByPath [ "sops" "secrets" "git-credentials" ] null osConfig;
in
{
  # Read-only: only "get" goes to credential-store. "store"/"erase" are dropped,
  # because the sops file in /run/secrets can't be written (avoids the lock warning).
  programs.git.settings = lib.mkIf (secret != null) {
    credential.helper = "!f() { [ \"$1\" = get ] && git credential-store --file ${secret.path} get; }; f";
  };
}
