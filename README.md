# nixos-dotfiles

NixOS and Home Manager configurations for my machines, users, and infrastructure.

![The SDDM login screen](.github/assets/sddm-login.png)

![The KDE Plasma desktop of hilonix](.github/assets/hosts/hilonix.png)


## Highlights

- Multiple **NixOS** and **Home Manager** configurations for my **workstations**, **servers**, and **users**
- **Multi-architecture** support for **x86_64** and **aarch64**
- Modular **[configuration structure](#configuration-layout)** with shared reusable features and per-host user overrides
- Fully **declarative** self-hosted infrastructure with **Headscale**, **Authentik**, **[mailserver](https://gitlab.com/simple-nixos-mailserver/nixos-mailserver)**, **Traefik**, and a lot of other services
- **Monitoring** driven by a stack of **Grafana**, **Prometheus**, **Loki**, **[Gatus](https://github.com/TwiN/gatus)** and **Alertmanager**
- **[CI-driven deployments](/.github/workflows/deploy-nixos.yaml)** via **[deploy-rs](https://github.com/serokell/deploy-rs)**, powered by the **tailnet** and a self-hosted **[niks3](https://github.com/Mic92/niks3)** binary cache
- Self-deploying **[agentboxes](/hosts/se0/features/virtualisation/agentbox.nix)** for **[Hermes](https://github.com/NousResearch/hermes-agent)** agents with dedicated **[Knot DNS](https://www.knot-dns.cz/)** zones and personal git repositories based on **[agentbox-nixos](https://github.com/hilorioze/agentbox-nixos)**
- **Cloudflare** DNS records and workers declared by **OpenTofu** and auto-deployed by **[CI](/.github/workflows/deploy-tofu.yaml)**
- **Secrets** via **[sops-nix](https://github.com/Mic92/sops-nix)**, encrypted with **age**
- **VM** checks of every host and a **[testbed](#testbed)** of the desktops
- **[Custom rescue ISO](/hosts/hisonix)**
- **[devenv](https://devenv.sh/)** development shell with **treefmt**, **pre-commit hooks**, and **helper scripts**


## Hosts

List of machines managed by this project:

<!-- keep-sorted start skip_lines=2 -->
| Host                                              | Role    | Notes                                                                         |
|---------------------------------------------------|---------|-------------------------------------------------------------------------------|
| [`cex-nixos`](/hosts/cex-nixos)                   | Server  | Home VM                                                                       |
| [`de0`](/hosts/de0)                               | Server  | [OCI](https://www.oracle.com/cloud/), `aarch64`                               |
| [`fakesynology-nixos`](/hosts/fakesynology-nixos) | Server  | Home VM                                                                       |
| [`hel0`](/hosts/hel0)                             | Server  | Hetzner                                                                       |
| [`hilonix`](/hosts/hilonix)                       | Desktop | AMD Zen 4 / RDNA 2, NVIDIA Ampere, btrfs, ublue kernel                        |
| [`hisonix`](/hosts/hisonix)                       | ISO     | Rescue ISO                                                                    |
| [`lelonix`](/hosts/lelonix)                       | Laptop  | Lenovo Legion 5 Pro, Intel Alder Lake, NVIDIA Ampere, btrfs, ublue kernel     |
| [`se0`](/hosts/se0)                               | Server  | [OCI](https://www.oracle.com/cloud/), `aarch64`                               |
<!-- keep-sorted end -->


## Testbed

Boot a host in a VM:

```sh
nix run --accept-flake-config github:hilorioze/nixos-dotfiles#testbed:hilonix
```

![The hilonix testbed](.github/assets/testbed.png)


## Configuration layout

Conceptual layout of the project:

```
/
├── home/                                  # Home Manager configurations
│   ├── common/                            # Shared reusable base user configurations
│   │   ├── features/                      # Reusable user features
│   │   │   ├── <group>/<feature>.nix
│   │   │   └── default.nix
│   │   ├── hosts/                         # Host-specific shared user configurations
│   │   │   └── <host>/
│   │   │       ├── features/
│   │   │       │   ├── <group>/<feature>.nix
│   │   │       │   └── default.nix        # Picked shared features; every file here is imported
│   │   │       └── default.nix
│   │   └── default.nix
│   └── <user>/                            # User-specific configurations
│       ├── features/                      # Features specific to this user
│       │   ├── <group>/<feature>.nix
│       │   └── default.nix
│       ├── hosts/                         # Host-specific user overrides
│       │   └── <host>/
│       │       ├── features/              # Features specific to this user on this host
│       │       │   ├── <group>/<feature>.nix
│       │       │   └── default.nix        # Picked shared features; every file here is imported
│       │       ├── default.nix
│       │       └── secrets.yaml           # Host-specific user sops-encrypted secrets
│       ├── default.nix
│       └── secrets.yaml                   # Global user sops-encrypted secrets
├── hosts/                                 # NixOS configurations
│   ├── common/                            # Shared reusable base system configurations
│   │   ├── features/                      # Reusable system features
│   │   │   ├── <group>/<feature>.nix
│   │   │   └── default.nix
│   │   ├── users/                         # Shared system users
│   │   │   ├── <user>.nix
│   │   │   └── default.nix
│   │   ├── default.nix                    # Base system entrypoint
│   │   └── secrets.yaml                   # Global system sops-encrypted secrets
│   └── <host>/                            # Host-specific configurations
│       ├── features/                      # Features specific to this host
│       │   ├── <group>/<feature>.nix
│       │   └── default.nix                # Picked shared features; every file here is imported
│       ├── users/                         # Host-specific user accounts
│       │   ├── <user>.nix
│       │   └── default.nix
│       ├── default.nix
│       ├── facter.json                    # Hardware report (only for servers, generated by `nixos-facter`)
│       ├── README.md                      # Host overview
│       ├── secrets.yaml                   # Host-specific system sops-encrypted secrets
│       └── ssh_host_ed25519_key.pub       # Public SSH key of the host
├── modules/                               # Custom NixOS and Home Manager modules
│   ├── home-manager/
│   │   ├── <module>.nix
│   │   └── default.nix
│   └── nixos/
│       ├── <module>.nix
│       └── default.nix
├── overlays/                              # Custom Nixpkgs overlays and package patches
│   ├── <overlay>/
│   │   └── default.nix
│   └── default.nix
├── packages/                              # Custom package definitions
│   ├── <package>/
│   │   └── default.nix
│   └── default.nix
├── tests/
│   └── hosts/                             # VM checks and testbeds of the hosts
├── tofu/                                  # OpenTofu configurations of external resources
│   └── <configuration>/
│       ├── <topic>.tofu
│       ├── secrets.yaml                   # sops-encrypted credentials for local runs
│       └── terraform.tfstate              # State, committed by CI after each apply
└── flake.nix                              # Flake entrypoint (inputs, systems, and deploy-rs configs)
```


## License

This project is licensed under the MIT License. See the [LICENSE](/LICENSE) file for details.

![Praying to the servers](.github/assets/server-prayer.jpg)
