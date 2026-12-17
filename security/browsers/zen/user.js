// Zen Browser — privacy defaults (per-profile; deployed by browser-hardening.sh)
// Restart Zen after ./install.sh or security/scripts/browser-hardening.sh

// Telemetry & reporting
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("datareporting.spolicy.current_revision", 0);
user_pref("toolkit.telemetry.enabled", false);
user_pref("toolkit.telemetry.unified", false);
user_pref("toolkit.telemetry.archive.enabled", false);
user_pref("toolkit.telemetry.server", "");
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("app.normandy.enabled", false);
user_pref("breakpad.reportURL", "");
user_pref("browser.tabs.crashReporting.sendReport", false);
user_pref("browser.crashReports.unsubmittedCheck.autoSubmit2", false);
user_pref("browser.ping-centre.telemetry", false);
user_pref("browser.newtabpage.activity-stream.feeds.telemetry", false);
user_pref("browser.newtabpage.activity-stream.telemetry", false);
user_pref("browser.newtabpage.activity-stream.feeds.snippets", false);
user_pref("browser.newtabpage.activity-stream.showSponsored", false);
user_pref("browser.newtabpage.activity-stream.showSponsoredTopSites", false);

// Debloat: suggestions, pocket, discovery
user_pref("browser.urlbar.quicksuggest.enabled", false);
user_pref("browser.urlbar.suggest.quicksuggest.sponsored", false);
user_pref("browser.urlbar.suggest.quicksuggest.nonsponsored", false);
user_pref("browser.discovery.enabled", false);
user_pref("extensions.pocket.enabled", false);
user_pref("captivedetect.canonicalURL", "");
user_pref("network.captive-portal-service.enabled", false);

// Follow GNOME / freedesktop color-scheme (Wayland portal)
user_pref("widget.content.gtk", true);
user_pref("layout.css.prefers-color-scheme.enabled", true);
user_pref("browser.theme.content-theme", 0);
user_pref("browser.theme.toolbar-theme", 0);

// WebRTC: only the default-route interface (the tunnel when the VPN is up) and
// no host/LAN candidates, so sites cannot learn the ISP or LAN address.
user_pref("media.peerconnection.ice.default_address_only", true);
user_pref("media.peerconnection.ice.no_host", true);

// Balanced hardening (few sites break). Not RFP: Chameleon spoofs instead
// (security/browsers/chameleon/README.md). DNS stays with the system resolver.
user_pref("dom.security.https_only_mode", true);
user_pref("dom.security.https_only_mode_send_http_background_request", false);
user_pref("network.trr.mode", 5);
// Strict Enhanced Tracking Protection (Total Cookie Protection, fingerprinter blocking).
user_pref("browser.contentblocking.category", "strict");
// Cross-site referrer: scheme+host+port only.
user_pref("network.http.referer.XOriginTrimmingPolicy", 2);
// No prefetching or speculative connections.
user_pref("network.prefetch-next", false);
user_pref("network.dns.disablePrefetch", true);
user_pref("network.dns.disablePrefetchFromHTTPS", true);
user_pref("network.http.speculative-parallel-limit", 0);
user_pref("browser.places.speculativeConnect.enabled", false);
user_pref("browser.urlbar.speculativeConnect.enabled", false);
// No search suggestions, form history or autofill.
user_pref("browser.search.suggest.enabled", false);
user_pref("browser.urlbar.suggest.searches", false);
user_pref("browser.formfill.enable", false);
user_pref("extensions.formautofill.addresses.enabled", false);
user_pref("extensions.formautofill.creditCards.enabled", false);
user_pref("signon.autofillForms", false);
// Safe Browsing stays on; downloads are not sent to Google for remote checks.
user_pref("browser.safebrowsing.downloads.remote.enabled", false);
// Phishing: show IDN domains as punycode; no scripts in PDFs; no TLS 0-RTT replay.
user_pref("network.IDN_show_punycode", true);
user_pref("pdfjs.enableScripting", false);
user_pref("security.tls.enable_0rtt_data", false);
// Containers (Container Halo mod colors the window by container).
user_pref("privacy.userContext.enabled", true);
user_pref("privacy.userContext.ui.enabled", true);
