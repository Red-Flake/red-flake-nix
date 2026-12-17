# Parameterized firefox base module
{ config
, lib
, pkgs
, chaoticPkgs
, ...
}:
let
  cfg = config.custom.firefox;

  addons = pkgs.nur.repos.rycee.firefox-addons;

  # Sanitize addon IDs for use in uiCustomization.state
  sanitize = s:
    lib.toLower (
      builtins.replaceStrings [ "@" "." "{" "}" ] [ "_" "_" "_" "_" ] s
    );

  # DNS provider URIs
  dnsProviderUri = {
    cloudflare = "https://mozilla.cloudflare-dns.com/dns-query";
    mullvad = "https://doh.mullvad.net/dns-query";
    none = "";
  };

  # Search engine definitions
  searchEngineConfigs = {
    google = {
      urls = [{ template = "https://www.google.com/search?q={searchTerms}&hl=en"; }];
      icon = "https://www.google.com/favicon.ico";
      updateInterval = 24 * 60 * 60 * 1000;
      definedAliases = [ "@go" ];
    };
    startpage = {
      urls = [{ template = "https://www.startpage.com/do/search?query={searchTerms}&cat=web&language=english&lui=english&t=device&qsr=all&qadf=none"; }];
      icon = "https://www.startpage.com/favicon.ico";
      updateInterval = 24 * 60 * 60 * 1000;
      definedAliases = [ "@sp" ];
    };
  };

  # Base settings shared across all profiles
  baseSettings = {
    # Disable remote prefs
    "remote.prefs.recommended" = false;

    # Performance settings
    "browser.preferences.defaultPerformanceSettings.enabled" = false;
    "gfx.use_text_smoothing_setting" = true;

    # Wayland / fractional scaling
    "widget.wayland.fractional-scale.enabled" = true;

    # Process count
    "dom.ipc.processCount" = cfg.processCount;

    # About config
    "browser.aboutConfig.showWarning" = false;

    # Custom CSS support
    "toolkit.legacyUserProfileCustomizations.stylesheets" = true;

    # Fullscreen warning
    "full-screen-api.warning.timeout" = 0;

    # Default browser
    "browser.shell.checkDefaultBrowser" = false;

    # Fingerprinting (disabled for pentesting)
    "privacy.resistFingerprinting" = false;
    # Lightweight fingerprinting protection (what ETP Strict uses), barely breaks anything
    "privacy.fingerprintingProtection" = true;

    # Translations
    "browser.translations.automaticallyPopup" = false;

    # Bookmarks
    "browser.bookmarks.defaultLocation" = "toolbar";
    "browser.toolbars.bookmarks.visibility" = "always";
    "browser.tabs.loadBookmarksInTabs" = true;
    "browser.bookmarks.restore_default_bookmarks" = false;
    "browser.bookmarks.addedImportButton" = true;

    # Disable search suggestions in order to suggest bookmarks, history and open tabs instead
    "browser.search.suggest.enabled" = false;

    # Session restore
    "browser.startup.page" = 3;
    "browser.sessionstore.resume_from_crash" = true;
    "browser.sessionstore.max_resumed_crashes" = 2;
    "browser.sessionstore.restore_on_demand" = true;
    "browser.sessionstore.restore_pinned_tabs_on_demand" = true;
    "browser.startup.couldRestoreSession.count" = -1;
    # Collect and write the session every 60 s instead of every 15 s; the state is
    # gathered on the main thread and the file is several MB. A crash can lose up to
    # a minute of tab changes.
    "browser.sessionstore.interval" = 60000;
    # Keep 10 recently closed tabs per window instead of 25 (smaller session file)
    "browser.sessionstore.max_tabs_undo" = 10;

    # New tab page
    "browser.newtabpage.enabled" = true;
    "browser.newtabpage.activity-stream.topSitesRows" = 2;
    "browser.newtabpage.storageVersion" = 1;
    "browser.newtab.preload" = false;
    "browser.newtabpage.activity-stream.telemetry" = false;
    "browser.newtabpage.activity-stream.showSponsored" = false;
    "browser.newtabpage.activity-stream.system.showSponsored" = false;
    "browser.newtabpage.activity-stream.showSponsoredTopSites" = false;
    "browser.newtabpage.activity-stream.feeds.topsites" = false;
    "browser.newtabpage.activity-stream.feeds.sections" = false;
    "browser.newtabpage.activity-stream.feeds.telemetry" = false;
    "browser.newtabpage.activity-stream.feeds.snippets" = false;
    "browser.newtabpage.activity-stream.feeds.section.topstories" = false;
    "browser.newtabpage.activity-stream.feeds.discoverystreamfeed" = false;
    "browser.newtabpage.activity-stream.section.highlights.includePocket" = false;
    "browser.newtabpage.activity-stream.section.highlights.includeBookmarks" = false;
    "browser.newtabpage.activity-stream.section.highlights.includeDownloads" = false;
    "browser.newtabpage.activity-stream.section.highlights.includeVisited" = false;
    "browser.newtabpage.activity-stream.default.sites" = "";

    # Nova UI redesign (Nightly-only, default-on since 156.0a1) - keep the old
    # tab/toolbar design with square-ish corners. Since 163.0a1 Nightly ships
    # these as *locked* defaults, which ignore user.js; the Preferences policy
    # below is what actually enforces them now.
    "browser.nova.enabled" = false;
    "browser.newtabpage.activity-stream.nova.enabled" = false;

    # Sidebar
    "sidebar.revamp" = false;

    # Tab manager
    "browser.tabs.tabmanager.enabled" = false;

    # Dark mode
    "browser.in-content.dark-mode" = true;
    "ui.systemUsesDarkTheme" = 1;
    "ui.key.menuAccessKeyFocuses" = false;
    "browser.theme.toolbar-theme" = 0;
    "browser.theme.content-theme" = 0;
    "layout.css.prefers-color-scheme.content-override" = 0;

    # DRM/Media
    "media.eme.enabled" = true;
    "media.gmp-widevinecdm.visible" = true;
    "media.gmp-widevinecdm.enabled" = true;

    # Extensions
    "browser.discovery.enabled" = false;
    "extensions.getAddons.showPane" = false;
    "extensions.getAddons.cache.enabled" = false;
    "extensions.htmlaboutaddons.recommendations.enabled" = false;
    "extensions.pocket.enabled" = false;
    # let Mozilla kill compromised extensions
    "extensions.blocklist.enabled" = true;
    "extensions.update.autoUpdateDefault" = false;
    "extensions.systemAddon.update.enabled" = false;
    "extensions.systemAddon.update.url" = "";
    "extensions.update.enabled" = false;
    "extensions.autoDisableScopes" = 0;
    "identity.fxaccounts.enabled" = false;
    "identity.fxaccounts.telemetry.clientAssociationPing.enabled" = false;

    # Telemetry / Data collection / Crash reporting
    "toolkit.telemetry.enabled" = false;
    "toolkit.telemetry.archive.enabled" = false;
    "toolkit.telemetry.bhrPing.enabled" = false;
    "toolkit.telemetry.firstShutdownPing.enabled" = false;
    "toolkit.telemetry.newProfilePing.enabled" = false;
    "toolkit.telemetry.prompted" = 2;
    "toolkit.telemetry.rejected" = true;
    "toolkit.telemetry.reportingpolicy.firstRun" = false;
    "toolkit.telemetry.server" = "";
    "toolkit.telemetry.shutdownPingSender.enabled" = false;
    "toolkit.telemetry.unified" = false;
    "toolkit.telemetry.unifiedIsOptIn" = false;
    "toolkit.telemetry.updatePing.enabled" = false;
    "app.shield.optoutstudies.enabled" = false;
    "datareporting.healthreport.service.enabled" = false;
    "datareporting.healthreport.uploadEnabled" = false;
    "datareporting.policy.dataSubmissionEnabled" = false;
    "datareporting.sessions.current.clean" = true;
    "devtools.onboarding.telemetry.logged" = false;
    "breakpad.reportURL" = "";
    "browser.tabs.crashReporting.sendReport" = false;
    "toolkit.coverage.endpoint.base" = "";
    "toolkit.coverage.opt-out" = true;
    "toolkit.telemetry.coverage.opt-out" = true;
    "browser.region.update.enabled" = false;
    "browser.region.network.url" = "";

    # Safe Browsing: phishing/malware on, download checks stay off (those cause the tool false positives)
    "browser.safebrowsing.phishing.enabled" = true;
    "browser.safebrowsing.malware.enabled" = true;
    "browser.safebrowsing.blockedURIs.enabled" = true;
    "browser.safebrowsing.downloads.enabled" = false;
    "browser.safebrowsing.downloads.remote.enabled" = false;
    "browser.safebrowsing.downloads.remote.block_dangerous" = false;
    "browser.safebrowsing.downloads.remote.block_dangerous_host" = false;
    "browser.safebrowsing.downloads.remote.block_potentially_unwanted" = false;
    "browser.safebrowsing.downloads.remote.block_uncommon" = false;
    "browser.safebrowsing.downloads.remote.url" = "";

    # First-run annoyances
    "browser.disableResetPrompt" = true;
    "browser.download.panel.shown" = true;
    "browser.messaging-system.whatsNewPanel.enabled" = false;
    "browser.rights.3.shown" = true;
    "browser.shell.defaultBrowserCheckCount" = 1;
    "browser.uitour.enabled" = false;
    "startup.homepage_override_url" = "";
    "startup.homepage_welcome_url.additional" = "";
    "trailhead.firstrun.didSeeAboutWelcome" = true;
    "browser.contentblocking.introCount" = 99;
    "browser.pagethumbnails.capturing_disabled" = true;
    "browser.startup.homepage_override.mstone" = "ignore";

    # Recommendations
    "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.addons" = false;
    "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.features" = false;
    "extensions.ui.lastCategory" = "about:addons";

    # Warnings
    "browser.tabs.warnOnClose" = false;
    "browser.tabs.warnOnCloseOtherTabs" = false;
    "browser.tabs.warnOnOpen" = false;
    "browser.warnOnQuit" = false;

    # Popup restrictions
    "browser.link.open_newwindow.restriction" = 0;

    # Downloads
    "browser.download.useDownloadDir" = false;

    # DevTools
    "devtools.selfxss.count" = 50;

    # Network / Privacy
    "browser.vpn_promo.enabled" = false;
    "app.normandy.enabled" = false;
    "extensions.webextensions.restrictedDomains" = "";
    "network.connectivity-service.enabled" = false;
    "browser.search.geoip.url" = "";

    # Media autoplay
    "media.autoplay.default" = 5;
    # HTTPS-first instead of HTTPS-only: upgrades when possible, HTTP lab targets still work
    "dom.security.https_only_mode" = false;
    "dom.security.https_first" = true;
    "dom.serviceWorkers.enabled" = false;

    # DNS over HTTPS
    "network.trr.mode" = if cfg.dnsProvider == "none" then 5 else 2;
    "network.trr.uri" = dnsProviderUri.${cfg.dnsProvider};
    "network.dns.echconfig.enabled" = true;
    "network.dns.http3_echconfig.enabled" = true;
    "security.OCSP.enabled" = 0;

    # Prefetch
    "network.prefetch-next" = false;
    "network.dns.disablePrefetch" = true;

    # WebRTC
    "media.peerconnection.ice.default_address_only" = true;

    # Forms / Autofill
    "signon.rememberSignons" = false;
    "signon.autofillForms" = false;
    "signon.autofillForms.http" = false;
    "signon.showAutoCompleteFooter" = false;
    "signon.management.page.breach-alerts.enabled" = false;
    "signon.generation.enabled" = false;
    "browser.formfill.enable" = false;
    "extensions.formautofill.addresses.enabled" = false;
    "extensions.formautofill.creditCards.enabled" = false;
    "extensions.formautofill.heuristics.enabled" = false;
    "signon.formlessCapture.enabled" = false;
    "network.auth.subresource-http-auth-allow" = 1;

    # Hardware acceleration
    "media.hardware-video-decoding.enabled" = true;
    "media.hardware-video-decoding.force-enabled" = true;
    "media.rdd-vpx.enabled" = true;
    "widget.dmabuf.force-enabled" = true;
    "webgl.enable-debug-renderer-info" = false;
    "network.http.speculative-parallel-limit" = 0;

    # XDG portal
    "widget.use-xdg-desktop-portal.file-picker" = 1;

    # Network performance
    "network.http.max-connections" = 900;
    "network.http.max-persistent-connections-per-server" = 10;
    # Don't delay tracker-classified requests ("tailing"). This made Plex Web wait 3-4 s
    # per clients.plex.tv call. Protection stays the same: trackers that ETP or uBlock
    # block are still blocked; only the allowed ones are no longer held back.
    "network.http.tailing.enabled" = false;
    # Don't rate-limit how fast requests start during a page load (default: 80/s in
    # bursts of 10). Helps request-heavy pages like Plex Web.
    "network.http.pacing.requests.enabled" = false;

    # Rendering
    "nglayout.initialpaint.delay" = 0;

    # Scrolling
    "apz.overscroll.enabled" = true;

    # HTB domain support (pentesting)
    "browser.fixup.domainsuffixwhitelist.htb" = true;
    "browser.urlbar.trimURLs" = false;

    # Toolbar layout with extension button order
    "browser.uiCustomization.state" = builtins.toJSON {
      placements = {
        nav-bar = [
          "back-button"
          "forward-button"
          "stop-reload-button"
          "customizableui-special-spring1"
          "vertical-spacer"
          "urlbar-container"
          "customizableui-special-spring2"
          "downloads-button"
          "fxa-toolbar-menu-button"
          "${sanitize addons.ublock-origin.addonId}-browser-action"
          "${sanitize addons.bitwarden.addonId}-browser-action"
          "${sanitize addons.pwnfox.addonId}-browser-action"
          "${sanitize addons.darkreader.addonId}-browser-action"
          "${sanitize addons.bypass-paywalls-clean.addonId}-browser-action"
          "${sanitize addons.cookie-editor.addonId}-browser-action"
          "${sanitize addons.hacktools.addonId}-browser-action"
          "${sanitize addons.simple-modify-header.addonId}-browser-action"
        ];
      };
    };
  };

  baseUserChrome = ''
    /* Remove the "Show sidebars" button everywhere */
    #sidebar-button,
    toolbarpaletteitem > #sidebar-button {
      display: none !important;
    }

    /* Remove the Firefox View / Recent Browsing button on the far left */
    #firefox-view-button {
      display: none !important;
    }

    /* Remove the List all tabs / Tab Manager button */
    #alltabs-button,
    toolbarpaletteitem > #alltabs-button {
      display: none !important;
    }
  '';

  mergedUserChrome = baseUserChrome + "\n" + cfg.extraUserChrome;

  # Scroll tuning settings (touchpad/APZ)
  scrollTuningSettings = lib.optionalAttrs cfg.enableScrollTuning {
    "apz.gtk.kinetic_scroll.enabled" = true;
    "apz.gtk.pangesture.delta_mode" = 2;
    "apz.gtk.pangesture.pixel_delta_mode_multiplier" = 20;
    "apz.gtk.touchpad_hold.enabled" = false;
    "general.smoothScroll" = true;
    "general.smoothScroll.msdPhysics.enabled" = true;
    "apz.fling_friction" = 0.012;
    "apz.fling_min_velocity_threshold" = 4.0;
  };

  # AI blocking settings
  aiBlockingSettings = lib.optionalAttrs cfg.enableAIBlocking {
    "browser.ai.control.default" = "blocked";
    "browser.ai.control.linkPreviewKeyPoints" = "blocked";
    "browser.ai.control.pdfjsAltText" = "blocked";
    "browser.ai.control.sidebarChatbot" = "blocked";
    "browser.ai.control.smartTabGroups" = "blocked";
    "browser.ai.control.translations" = "blocked";
    "browser.aiwindow.enabled" = false;
    "browser.ml.enable" = false;
    "browser.ml.chat.enabled" = false;
    "browser.ml.chat.hideFromLabs" = false;
    "browser.ml.chat.hideLabsShortcuts" = false;
    "browser.ml.chat.page" = false;
    "browser.ml.chat.page.footerBadge" = false;
    "browser.ml.chat.page.menuBadge" = false;
    "browser.ml.chat.menu" = false;
    "browser.ml.chat.sidebar" = false;
    "browser.ml.linkPreview.enabled" = false;
    "browser.ml.pageAssist.enabled" = false;
    "browser.ml.smartAssist.enabled" = false;
    "browser.tabs.groups.smart.enabled" = false;
    "browser.tabs.groups.smart.userEnabled" = false;
    "browser.tabs.groups.smart.userEnable" = false;
    "browser.search.visualSearch.featureGate" = false;
    "browser.urlbar.quicksuggest.mlEnabled" = false;
    "browser.translations.enable" = false;
    "extensions.ml.enabled" = false;
    "pdfjs.enableAltText" = false;
    "places.semanticHistory.featureGate" = false;
  };

  # Aggressive acceleration settings
  aggressiveAccelerationSettings = lib.optionalAttrs cfg.aggressiveAcceleration {
    "gfx.webrender.all" = true;
    "gfx.webgpu.ignore-blocklist" = true;
    "dom.webgpu.enabled" = true;
    "gfx.webrender.compositor" = true;
    "gfx.webrender.compositor.force-enabled" = true;
    "gfx.webrender.layer-compositor" = true;
    "gfx.webrender.precache-shaders" = true;
    "layers.force-active" = true;
    "layers.acceleration.disabled" = false;
    "layers.acceleration.force-enabled" = true;
    "gfx.canvas.accelerated" = true;
    "gfx.canvas.accelerated.aa-stroke.enabled" = true;
    "gfx.canvas.accelerated.async-present" = true;
    "gfx.canvas.accelerated.force-enabled" = true;
    "widget.wayland.opaque-region.enabled" = false;
    "webgl.force-enabled" = true;
    "layers.offmainthreadcomposition.async-animations" = true;
  };

  # Base extensions from NUR
  baseExtensionPackages = [
    addons.bitwarden
    addons.bypass-paywalls-clean
    addons.cookie-editor
    addons.darkreader
    addons.hacktools
    addons.pwnfox
    addons.simple-modify-header
    addons.ublock-origin
  ];

  # Base extension settings
  baseExtensionSettings = {
    # uBlock Origin - comprehensive filter lists
    "${addons.ublock-origin.addonId}" = {
      force = true;
      settings.selectedFilterLists = [
        "user-filters"
        "ublock-filters"
        "ublock-badware"
        "ublock-privacy"
        "ublock-quick-fixes"
        "ublock-unbreak"
        "easylist"
        "easyprivacy"
        "fanboy-cookiemonster"
        "easylist-chat"
        "easylist-newsletters"
        "easylist-notifications"
        "easylist-annoyances"
        "ublock-annoyances"
        "DEU-0"
        "urlhaus-1"
      ];
    };
    # Cookie-Editor - disable ads
    "${addons.cookie-editor.addonId}" = {
      force = true;
      settings.all_options.adsEnabled = false;
    };
    # PwnFox - enable with Burp proxy container
    "${addons.pwnfox.addonId}" = {
      force = true;
      settings = {
        enabled = true;
        useBurpProxyContainer = true;
        removeSecurityHeaders = true;
      };
    };
    # Bypass Paywalls Clean - opt-in
    "${addons.bypass-paywalls-clean.addonId}" = {
      force = true;
      settings = {
        optInShown = true;
        customShown = true;
        fetchShown = true;
        optInFetch = true;
        optIn = true;
        customOptIn = true;
        optInUpdate = false;
        sites."placeholder" = "#####";
      };
    };
    # Default Zoom extension for Firefox
    "${"default-zoom@jamielinux.com"}" = {
      force = true;
      settings = {
        defaultZoom = builtins.toString cfg.defaultZoom;
      };
    };
  };

  extensionSettings = baseExtensionSettings // cfg.extraExtensionSettings;

  profilesIni = "${config.programs.firefox.configPath}/profiles.ini";

  # Home Manager's own extensions.settings links storage.js to a read-only store
  # file. Firefox replaces that link on its next write, and every activation
  # (also at boot) puts it back, wiping logins and runtime state
  # (nix-community/home-manager#9211). Instead, merge the declared keys into
  # the real file and keep everything else the extension stored.
  extensionStorageScript =
    let
      profileDir = "$HOME/${config.programs.firefox.configPath}/${config.programs.firefox.profiles.redflake.path}";
      dataDir = "$HOME/${config.programs.firefox.configPath}/${config.programs.firefox.profiles.redflake.path}/browser-extension-data";
      mkEntry = id: ext:
        let
          nixJson = pkgs.writeText "firefox-extension-storage.json" (builtins.toJSON ext.settings);
          winner = if ext.force or false then "nix" else "extension";
        in
        lib.optionalString (ext.settings != { }) ''
          mergeFirefoxExtensionStorage ${lib.escapeShellArg id} ${nixJson} ${winner}
        '';
    in
    pkgs.writeShellScript "firefox-extension-storage" ''
      set -eu

      mergeFirefoxExtensionStorage() {
        local dir="${dataDir}/$1" nixJson="$2" winner="$3"
        local file="$dir/storage.js" tmp="$dir/storage.js.hm-tmp" filter

        mkdir -p "$dir"

        # Turn links left over from the upstream option into real files
        if [[ -L $file ]]; then
          if [[ -e $file ]]; then
            cp -L "$file" "$tmp"
            chmod 0644 "$tmp"
            mv -f "$tmp" "$file"
          else
            rm -f "$file"
          fi
        fi

        if [[ ! -s $file ]]; then
          install -m 0644 "$nixJson" "$file"
          return
        fi

        # jq's * is a deep merge where the right-hand side wins
        if [[ $winner == nix ]]; then
          filter='.[0] * .[1]'
        else
          filter='.[1] * .[0]'
        fi

        if ${lib.getExe pkgs.jq} -c -s "$filter" "$file" "$nixJson" > "$tmp"; then
          chmod 0644 "$tmp"
          mv -f "$tmp" "$file"
        else
          rm -f "$tmp"
          echo "Could not merge settings into $file, leaving it untouched" >&2
        fi
      }

      # Never create the profile dir here. If it is missing or a dangling psd
      # symlink, mkdir -p would plant a near-empty profile that psd's crash
      # recovery then cannot restore over.
      if [[ ! -d "${profileDir}" ]]; then
        echo "Firefox profile ${profileDir} is missing or a dangling link, skipping" >&2
        exit 0
      fi

      ${lib.concatStrings (lib.mapAttrsToList mkEntry extensionSettings)}
    '';
in
{
  imports = [ ./writable-files.nix ];

  options.custom.firefox = {
    enable = lib.mkEnableOption "custom firefox configuration";

    profile = lib.mkOption {
      type = lib.types.enum [ "security" "streaming" ];
      default = "security";
      description = "Firefox profile type (security or streaming).";
    };

    searchEngine = lib.mkOption {
      type = lib.types.enum [ "google" "startpage" ];
      default = "startpage";
      description = "Default search engine.";
    };

    dnsProvider = lib.mkOption {
      type = lib.types.enum [ "cloudflare" "mullvad" "none" ];
      default = "cloudflare";
      description = "DNS over HTTPS provider.";
    };

    processCount = lib.mkOption {
      type = lib.types.int;
      default = 8;
      description = "DOM IPC process count.";
    };

    aggressiveAcceleration = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable aggressive GPU acceleration (WebGPU, force-enabled layers, etc).";
    };

    enableScrollTuning = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable touchpad/APZ scroll tuning.";
    };

    enableAIBlocking = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Disable Firefox AI features.";
    };

    extraExtensionPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Additional NUR firefox-addons extension packages to install.";
    };

    extraExtensionSettings = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          force = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = ''
              Re-apply the declared keys on every activation. When false, they
              are only written if the extension has not stored them yet.
            '';
          };
          settings = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            default = { };
            description = "Keys to merge into the extension's storage.local.";
          };
        };
      });
      default = { };
      description = ''
        Additional extension settings (keyed by addon ID). These are merged into
        the extension's storage.js; anything else the extension stores is kept.
      '';
    };

    extraPolicyExtensions = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = { };
      description = "Additional extensions to install via Firefox policy (for addons not in NUR).";
    };

    extraUserChrome = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = "Additional userChrome.css content for Firefox.";
    };

    bookmarks = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      description = "Bookmarks to add to the toolbar.";
    };

    defaultZoom = lib.mkOption {
      type = lib.types.ints.between 30 300;
      default = 100;
      description = "Default zoom percentage for the Default Zoom Firefox extension.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Firefox writes to profiles.ini, so it can't be a store link. Take the
    # file over from the Firefox module and keep a writable copy of the
    # generated one instead (see writable-files.nix).
    home.file."${profilesIni}".enable = false;
    custom.writableFiles."${config.home.homeDirectory}/${profilesIni}".source =
      config.home.file."${profilesIni}".source;

    # Merge declared extension settings into the writable storage.js files.
    # Runs at login before the desktop session (so before Firefox can start),
    # and again on switch when the settings change.
    systemd.user.services.firefox-extension-storage = {
      Unit = {
        Description = "Merge declared Firefox extension settings";
        Before = [ "graphical-session-pre.target" ];
        # psd swaps the profile dir for a tmpfs link (or repairs it after a
        # crash) at login; write through its link, never race its recovery
        After = [ "psd.service" ];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${extensionStorageScript}";
      };
      Install.WantedBy = [ "default.target" ];
    };

    programs.firefox = {
      enable = true;
      configPath = ".mozilla/firefox";
      languagePacks = [ "en-US" ];
      package = chaoticPkgs.firefox_nightly;

      profiles.redflake = {
        id = 0;
        name = "Red-Flake";
        isDefault = true;
        path = "redflake";

        userChrome = mergedUserChrome;

        search = {
          default = cfg.searchEngine;
          privateDefault = cfg.searchEngine;
          force = true;
          order = [ cfg.searchEngine ];
          engines = {
            "${cfg.searchEngine}" = searchEngineConfigs.${cfg.searchEngine};
          };
        };

        settings =
          baseSettings
          // scrollTuningSettings
          // aiBlockingSettings
          // aggressiveAccelerationSettings
          // {
            # Keep extension storage.local in storage.js so the settings
            # merged by firefoxExtensionStorage are the ones Firefox reads
            "extensions.webextensions.ExtensionStorageIDB.enabled" = false;
          };

        bookmarks = {
          force = true;
          settings = [
            {
              name = "toolbar";
              toolbar = true;
              inherit (cfg) bookmarks;
            }
          ];
        };

        # Settings are applied by the firefox-extension-storage service,
        # not extensions.settings (see extensionStorageScript)
        extensions.packages = baseExtensionPackages ++ cfg.extraExtensionPackages;
      };

      policies = {
        # Updates & Background Services
        AppAutoUpdate = false;
        BackgroundAppUpdate = false;

        # Telemetry & Data Collection
        DisableTelemetry = true;
        DisableFirefoxStudies = true;
        DisablePocket = true;
        DisableFirefoxAccounts = true;
        DisableAccounts = true;

        # Disable useless features
        DisableMasterPasswordCreation = true;
        DisableProfileImport = true;
        DisableProfileRefresh = true;

        # Disable AI
        GenerativeAI = {
          Enabled = false;
          Chatbot = false;
          LinkPreviews = false;
          TabGroups = false;
          Translations = false;
          Locked = true;
        };

        # Nice to haves
        DisableFirefoxScreenshots = true;
        OverrideFirstRunPage = "";
        OverridePostUpdatePage = "";
        DontCheckDefaultBrowser = true;
        HardwareAcceleration = true;
        DisplayMenuBar = "default-off";
        SearchBar = "unified";
        OfferToSaveLogins = false;

        # Policy-based extensions (for addons not available in NUR)
        ExtensionSettings =
          {
            "plasma-browser-integration@kde.org" = {
              install_url = "https://addons.mozilla.org/firefox/downloads/latest/plasma-integration/latest.xpi";
              installation_mode = "force_installed";
            };
            "{ce25b613-ecd1-47e0-9492-c0260efb633c}" = {
              install_url = "https://addons.mozilla.org/firefox/downloads/latest/google-sign-in-popup-blocker/latest.xpi";
              installation_mode = "force_installed";
            };
            "default-compact-dark-theme@glitchii.github.io" = {
              install_url = "https://addons.mozilla.org/firefox/downloads/latest/default-compact-dark-theme/latest.xpi";
              installation_mode = "force_installed";
            };
            "default-zoom@jamielinux.com" = {
              install_url = "https://addons.mozilla.org/firefox/downloads/latest/default-zoom/latest.xpi";
              installation_mode = "force_installed";
            };
          }
          // cfg.extraPolicyExtensions;
      }
      // {
        # Nightly 163.0a1 locks the Nova redesign on via
        # pref("browser.nova.enabled", true, locked), so the user.js values in
        # baseSettings are ignored. The Preferences policy may still rewrite a
        # locked default (it unlocks, sets the default branch and relocks),
        # which brings back the old square-cornered tab/toolbar design.
        Preferences = {
          "browser.nova.enabled" = {
            Value = false;
            Status = "locked";
          };
          "browser.newtabpage.activity-stream.nova.enabled" = {
            Value = false;
            Status = "locked";
          };
        };
      }
      # Lock DoH off so a Nightly change can't quietly turn it back on
      // lib.optionalAttrs (cfg.dnsProvider == "none") {
        DNSOverHTTPS = {
          Enabled = false;
          Locked = true;
        };
      };
    };
  };
}
