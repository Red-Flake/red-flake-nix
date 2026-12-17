# profile-sync-daemon: stop crash recovery and unsync from deleting profiles
#
# - Crash recovery ran `rm -rf "$BACKUP"` even when restoring the profile
#   failed (e.g. something recreated the profile dir during recovery), which
#   deleted the only full on-disk copy.
# - Unsync ran `rm -rf "$TMP"` even when `fusermount3 -u` failed, which
#   deletes through the still-mounted overlay.
#
# Both now abort and leave the data in place instead.
_final: prev: {
  profile-sync-daemon = prev.profile-sync-daemon.overrideAttrs (oldAttrs: {
    patches = (oldAttrs.patches or [ ]) ++ [ ./safe-recovery.patch ];
  });
}
