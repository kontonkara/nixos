{ config, lib, pkgs, ... }:

let
  cfg = config.modules.system.services.sing-box;

  # Snapshot of SagerNet/sing-geosite's rule-set branch (2026-12-24). Local
  # files: present at boot without the network, and the lists change only
  # when this commit does. Each file is a single default rule, which
  # sing-box ORs into the rule that names the set.
  geositeRev = "ed62e028649df8e8120d5b304e268417768c1089";

  fetchGeosite =
    name: hash:
    pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/SagerNet/sing-geosite/${geositeRev}/geosite-${name}.srs";
      inherit hash;
    };

  # openai: ChatGPT, Codex, the API, its CDNs and voice hosts.
  # anthropic: Claude, including Claude Code.
  # github-copilot: githubcopilot.com and the Copilot CDN hosts, not GitHub.
  # reddit: reddit.com and its CDNs.
  # x: Twitter, x.com and xAI (grok.com, api.x.ai, accounts.x.ai).
  # google-deepmind: Gemini, AI Studio and Antigravity. Not google.com, so
  # accounts.google.com and auth.cloud.google stay on the local resolver
  # (a datacenter IP makes Google's sign-in page suspicious; the OAuth
  # redirect lands on antigravity.google, which this set already covers).
  proxyRuleSets = {
    openai = "sha256-6vbyY9y7A5i/u7YLeOeJLLbMf8btTzYSPYHQUszu30U=";
    anthropic = "sha256-DUbt2Q8u7T4zc0+7K07Ic/bngptIT1U2jj+RQSYyVLc=";
    github-copilot = "sha256-wnAhqN1UDO0wcCDCnrq7zRdNVsIGxe7JTB+pAFWThOA=";
    reddit = "sha256-uA9K29uPExyf+UsQe/vvLKn+PJtSVrWXlzpL3gYkpyw=";
    x = "sha256-/UG0Ld2vyrOY6FUbo/V5hxHQbngRrkZzdGOdzmTZk5Q=";
    google-deepmind = "sha256-sjjipsVI7DjkM1sxUU51wBxcmbRHGQMyUcUEbJl59XY=";
  };

  proxyRuleSetTags = map (name: "geosite-${name}") (lib.attrNames proxyRuleSets);

  # Not in those categories. Taken from the CLIs that are installed
  # (agy, codex, claude, vibe), not from a general block list. Office zones
  # are absent on purpose: yandex-vpn matches them later, the first DNS hit
  # wins, and a FakeIP here would hide the office resolver.
  proxyDomains = [
    # agy calls these beside the deepmind set. The sandbox names are not
    # subdomains of the prod ones, so the set does not match them.
    "businessaicode.googleapis.com"
    "aicode.sandbox.googleapis.com"
    "businessaicode.sandbox.googleapis.com"
    "cloudcode-pa.sandbox.googleapis.com"
    "preprod-daily-cloudcode-pa.sandbox.googleapis.com"
    "preprod-aicode.sandbox.googleapis.com"
    "autopush-cloudcode-pa.sandbox.googleapis.com"
    "autopush-aicode.sandbox.googleapis.com"
    "aiplatform.googleapis.com"
    "oauth2.googleapis.com"
    "oauth2.mtls.googleapis.com"
    "sts.googleapis.com"
    "www.googleapis.com"
    "iamcredentials.googleapis.com"
    "play.googleapis.com"
    "safebrowsing.googleapis.com"

    # Claude on Google, and Codex's Statsig (feature flags and their CDN).
    "claude.googleapis.com"
    "statsigapi.net"
    "featureassets.org"
    "prodregistryv2.org"

    # vibe's API. No geosite category.
    "mistral.ai"

    "ai.com"
    "deepl.com"
    "terraform.io"
    "grafana.com"
    "cdn.auth0.com"
    "identrust.com"
    "default.exp-as.file.core.windows.net"
    "muse.ai"
  ];

  # rule_set and domain_suffix on one rule are OR (the sets merge in).
  proxyMatch = extra: {
    rule_set = proxyRuleSetTags;
    domain_suffix = proxyDomains;
  } // extra;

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
        "sing-box/vless/sni"
        "sing-box/vless/uuid"
        "sing-box/vless/public-key"
        "sing-box/vless/short-id"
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
                # DoH to the address, not UDP. Truncated UDP answers failed
                # until DNS-over-TCP to this stub was allowed through the
                # firewall, and plaintext DNS is rewritten on other networks.
                # The name is only for the certificate: dialing the IP needs
                # no resolver, so this server can start first. The office
                # resolver and Tailscale's stay on their own transports.
                type = "https";
                tag = "dns-direct";
                server = directDnsServer;
                tls = {
                  enabled = true;
                  server_name = "cloudflare-dns.com";
                };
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
                  # HTTPS/SVCB records can contain real IP hints. Browsers may
                  # use them for QUIC and bypass the FakeIP route entirely.
                  (proxyMatch {
                    query_type = [ "HTTPS" ];
                    action = "predefined";
                    rcode = "NOERROR";
                  })
                  (proxyMatch {
                    query_type = [
                      "A"
                      "AAAA"
                    ];
                    server = "dns-fakeip";
                  })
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

              # Pin the 1.14 default. With auto_route, port 53 is hijacked to
              # dns_address, which otherwise is just the next address in the
              # prefix (172.18.0.2). An app that queries 8.8.8.8 itself would
              # learn real addresses for proxied names and connect past the
              # tun, because only the FakeIP range is routed here.
              dns_mode = "hijack";
              dns_address = [ tunDnsAddress ];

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

              # VLESS over TCP with XTLS Vision.
              flow = "xtls-rprx-vision";

              tls = {
                enabled = true;
                server_name._secret = config.sops.secrets."sing-box/vless/sni".path;
                insecure = false;

                utls = {
                  enabled = true;
                  fingerprint = "chrome";
                };

                reality = {
                  enabled = true;
                  public_key._secret = config.sops.secrets."sing-box/vless/public-key".path;
                  short_id._secret = config.sops.secrets."sing-box/vless/short-id".path;
                };
              };
            }
            {
              type = "direct";
              tag = "direct";
            }
          ];

          route = {
            rule_set = lib.mapAttrsToList (name: hash: {
              type = "local";
              tag = "geosite-${name}";
              format = "binary";
              path = "${fetchGeosite name hash}";
            }) proxyRuleSets;

            rules = [
              {
                action = "sniff";
              }
              {
                protocol = "dns";
                action = "hijack-dns";
              }
              (proxyMatch {
                outbound = "proxy-out";
              })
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
