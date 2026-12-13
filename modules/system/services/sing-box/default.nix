{ config, lib, pkgs, ... }:

let
  cfg = config.modules.system.services.sing-box;

  proxyDomains = [
    # anthropic / claude — geosite:anthropic
    "anthropic.com"
    "clau.de"
    "claude.ai"
    "claude.com"
    "claudemcpclient.com"
    "claudemcpcontent.com"
    "claudeusercontent.com"
    "servd-anthropic-website.b-cdn.net"
    # claude support / telemetry
    "statsig.com"
    "stripe.com"
    "usefathom.com"
    "sentry.io"
    # openai — geosite:openai
    "openai.com"
    "chatgpt.com"
    "chatgpt.site"
    "chat.com"
    "crixet.com"
    "oaistatic.com"
    "oaistatsig.com"
    "oaiusercontent.com"
    "sora.com"
    "ai.com"
    "livekit.cloud"
    "openai.com.cdn.cloudflare.net"
    "openaiapi-site.azureedge.net"
    "openaiassets.blob.core.windows.net"
    "openaicom-api-bdcpf8c6d2e9atf6.z01.azurefd.net"
    "openaicom.imgix.net"
    "openaicomproductionae4b.blob.core.windows.net"
    "production-openaicom-storage.azureedge.net"
    "openai.qualtrics.com"
    # google antigravity (agy CLI) — the backend refuses unsupported
    # regions by the exit IP. The rest of Google (google.com, googleapis.com,
    # gstatic, …) is covered by the geosite-google rule set, but
    # antigravity.google is under the .google gTLD and not in it.
    # accounts.google.com is explicitly kept local: see the DNS rules.
    "antigravity.google"
    "antigravity.google.com"
    # misc from previous set
    "deepl.com"
    "terraform.io"
    "grafana.com"
    "cdn.auth0.com"
    "identrust.com"
    "browser-intake-datadoghq.com"
    "default.exp-as.file.core.windows.net"
    "reddit.com"
    "muse.ai"
    # arr stack metadata APIs
    "radarr.video"
    "sonarr.tv"
    "servarr.com"
    "prowlarr.com"
    # github
    "github.com"
    "githubassets.com"
    "githubusercontent.com"
    # misc
    "fabricmc.net"
    "modrinth.com"
    "patreon.com"
    "quay.io"
    "qualcomm.com"
    "fragment.com"
    "nvidia.com"
    "pages.dev"
  ];

  # Pinned snapshot of the geosite:google category from sing-geosite's
  # rule-set branch. A local file, not a remote rule set: available at boot
  # without the network, and the content only changes when the commit does.
  geositeGoogle = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/SagerNet/sing-geosite/2c9e1a63fdf5170a0c7c11cd4bf8ed1e33e217fe/geosite-google.srs";
    hash = "sha256-Z954+D5z9Aa3r6nAQ3l5VNDjwAuQagXYa0BqNfOKctc=";
  };

  fakeIpRange = "198.18.0.0/15";
  tunDnsAddress = "172.18.0.2";
  # A distinctive name rather than tun0, so trusting it in the firewall
  # can't accidentally trust some future VPN that grabs tun0.
  tunInterface = "sing0";
  directDnsServer = "1.1.1.1";
  # Tailscale's resolver answers the *.ts.net names of every tailnet the
  # host is in, even with MagicDNS left out of the system (see the tailscale
  # module).
  tailscale = config.services.tailscale;
  # Docker and libvirt bridges. Their containers and VMs resolve through
  # sing-box too: docker hands them the host's nameserver, libvirt's dnsmasq
  # forwards to it.
  guestBridges = [
    "docker0"
    "br-+"
    "virbr+"
  ];
in
{
  options = {
    modules = {
      system = {
        services = {
          sing-box = {
            enable = lib.mkEnableOption "sing-box transparent proxy";
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = lib.genAttrs
      [
        "sing-box/vless/address"
        "sing-box/vless/host"
        "sing-box/vless/path"
        "sing-box/vless/sni"
        "sing-box/vless/uuid"
      ]
      (_: {
        restartUnits = [ "sing-box.service" ];
      });

    # DNS must enter sing-box so selected domains can receive FakeIP addresses.
    networking = {
      nameservers = [ tunDnsAddress ];
      networkmanager = {
        dns = "none";
      };
      # The system stack NATs TCP to tunDnsAddress into a new inbound
      # connection on the tun (random port), which the firewall dropped:
      # DNS over TCP timed out and truncated answers never resolved.
      firewall = {
        trustedInterfaces = [ tunInterface ];
        # auto_redirect REDIRECTs guests' TCP to a FakeIP onto sing-box's
        # random-port listener on the host, so it arrives as new INPUT that
        # nixos-fw refused. Accept exactly those redirected connections.
        extraCommands = lib.concatMapStrings (bridge: ''
          iptables -w -A nixos-fw -i ${bridge} -m conntrack --ctstate DNAT --ctorigdst ${fakeIpRange} -j nixos-fw-accept
        '') guestBridges;
      };
    };

    services = {
      sing-box = {
        enable = true;

        settings = {
          # info logs every DNS answer and connection — browsing history in
          # the persistent journal.
          log.level = "warn";

          # IPv4 only, but not as dns.strategy: that one empties AAAA for every
          # rule, and the office VPN's hosts are IPv6 only. Instead the last
          # rule answers AAAA empty, after the rules that may keep them.
          dns = {
            servers = [
              {
                type = "udp";
                tag = "dns-direct";
                server = directDnsServer;
              }
              {
                type = "fakeip";
                tag = "dns-fakeip";
                inet4_range = fakeIpRange;
              }
            ]
            ++ lib.optional tailscale.enable {
              type = "udp";
              tag = "dns-tailnet";
              server = "100.100.100.100";
              # auto_detect_interface binds sing-box's sockets to the default
              # interface, and 100.100.100.100 is only there on tailscale0.
              bind_interface = tailscale.interfaceName;
            };

            rules = lib.mkMerge [
              (
                [
                  {
                    # Canary domain: NXDOMAIN tells apps with automatic DoH
                    # (Firefox rollout) to keep using the system resolver.
                    domain = [ "use-application-dns.net" ];
                    action = "predefined";
                    rcode = "NXDOMAIN";
                  }
                ]
                ++ lib.optional tailscale.enable {
                  domain_suffix = [ "ts.net" ];
                  server = "dns-tailnet";
                }
                ++ [
                  {
                    # OAuth sign-in from a datacenter IP looks suspicious to
                    # Google, so the sign-in page keeps the local resolver
                    # even though geosite-google covers google.com.
                    domain_suffix = [ "accounts.google.com" ];
                    server = "dns-direct";
                  }
                  {
                    rule_set = [ "geosite-google" ];
                    query_type = [ "HTTPS" ];
                    action = "predefined";
                    rcode = "NOERROR";
                  }
                  {
                    rule_set = [ "geosite-google" ];
                    query_type = [
                      "A"
                      "AAAA"
                    ];
                    server = "dns-fakeip";
                  }
                  {
                    # HTTPS/SVCB records can contain real IP hints. Browsers may
                    # use them for QUIC and bypass the FakeIP route entirely.
                    domain_suffix = proxyDomains;
                    query_type = [ "HTTPS" ];
                    action = "predefined";
                    rcode = "NOERROR";
                  }
                  {
                    domain_suffix = proxyDomains;
                    query_type = [
                      "A"
                      "AAAA"
                    ];
                    server = "dns-fakeip";
                  }
                ]
              )
              # Last, after other modules' mkAfter rules: no AAAA otherwise.
              (lib.mkOrder 2000 [
                {
                  query_type = [ "AAAA" ];
                  action = "predefined";
                }
              ])
            ];

            final = "dns-direct";
          };

          inbounds = [
            {
              type = "tun";
              interface_name = tunInterface;
              address = [ "172.18.0.1/30" ];
              mtu = 65535;

              auto_route = true;
              auto_redirect = true;
              # No strict_route: on an IPv4-only tun it rejects every IPv6
              # packet in nftables, ::1 included, and drops the ICMPv6 error
              # too, so IPv6 connects hang (adb's localhost server). Only the
              # FakeIP range is routed here anyway, so it guards nothing.
              stack = "system";

              route_address = [
                fakeIpRange
              ];
            }
          ];

          outbounds = [
            {
              type = "vless";
              tag = "proxy-out";

              server._secret = config.sops.secrets."sing-box/vless/address".path;
              server_port = 443;
              uuid._secret = config.sops.secrets."sing-box/vless/uuid".path;

              tls = {
                enabled = true;
                server_name._secret = config.sops.secrets."sing-box/vless/sni".path;
                insecure = false;
                # transport is WebSocket over TLS/TCP — ALPN must be http/1.1.
                # h3 (from the URI) is for QUIC and makes the server reject
                # with "tls: no application protocol".
                alpn = [ "http/1.1" ];

                utls = {
                  enabled = true;
                  fingerprint = "chrome";
                };
              };

              transport = {
                type = "ws";
                path._secret = config.sops.secrets."sing-box/vless/path".path;
                headers.Host._secret = config.sops.secrets."sing-box/vless/host".path;
              };
            }
            {
              type = "direct";
              tag = "direct";
            }
          ];

          route = {
            rule_set = [
              {
                type = "local";
                tag = "geosite-google";
                format = "binary";
                path = "${geositeGoogle}";
              }
            ];

            rules = [
              {
                action = "sniff";
              }
              {
                protocol = "dns";
                action = "hijack-dns";
              }
              {
                domain_suffix = proxyDomains;
                outbound = "proxy-out";
              }
              {
                rule_set = [ "geosite-google" ];
                outbound = "proxy-out";
              }
            ];

            final = "direct";
            auto_detect_interface = true;
            # sing-box's own lookups for outbounds, as dns.strategy did.
            default_domain_resolver = {
              server = "dns-direct";
              strategy = "ipv4_only";
            };
          };

          experimental = {
            cache_file = {
              enabled = true;
              store_fakeip = true;
            };
          };
        };
      };
    };
  };
}
