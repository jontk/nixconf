{ config, pkgs, lib, inputs, ... }:

{
  
  # NixOS base configuration for development machine
  
  # System identification
  networking.hostName = "nixos-dev";
  networking.domain = "ar.jontk.com";
  
  # System state version - IMPORTANT: Don't change after initial install
  system.stateVersion = "25.05";
  
  # Home Manager configuration
  home-manager = {
    backupFileExtension = "backup";
  };
  
  # Nix configuration
  nix = {
    # Enable flakes and new nix command
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      # Trusted users for binary cache
      trusted-users = [ "root" "@wheel" "jontk" ];
      # Auto optimize store
      auto-optimise-store = true;
      # Build options
      max-jobs = "auto";
      cores = 0; # Use all available cores
      # Substituters
      substituters = [
        "https://cache.nixos.org/"
        "https://nix-community.cachix.org"
        "https://hyprland.cachix.org"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
      ];
    };
    
    # Garbage collection
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };
  
  # Hardware configuration and service imports
  imports = [
    ./hardware-configuration.nix
    ./services.nix
    ./nfs-export.nix
    ../../modules/common
    ../../modules/development
    ../../modules/desktop
    ../../modules/remote-access
    ../../modules/secrets
    # ../../modules/backup.nix  # TODO: Fix flake path issues
    ../../modules/containers
  ];
  
  # Enable secrets management
  modules.secrets = {
    enable = true;
    # defaultSopsFile = ../../secrets/secrets.yaml;
    # secrets = {
    #   "monitoring/grafana/admin_password" = {
    #     owner = "grafana";
    #     group = "grafana";
    #     mode = "0400";
    #   };
    #   "database/postgresql/password" = {
    #     owner = "postgres";
    #     group = "postgres";
    #     mode = "0400";
    #   };
    #   "database/redis/password" = {
    #     owner = "redis";
    #     group = "redis";
    #     mode = "0400";
    #   };
    #   "monitoring/alertmanager/slack_webhook_url" = {
    #     owner = "root";
    #     group = "root";
    #     mode = "0400";
    #   };
    # };
  };
  
  # TODO: Enable comprehensive backup system once flake path issues are resolved
  # modules.backup = {
  #   enable = true;
  #   strategies.rsync.enable = true;
  #   strategies.borg.enable = true;
  #   database.enable = true;
  #   monitoring.enable = true;
  # };
  
  # Enable desktop environment
  desktop = {
    enable = true;
    graphics = {
      driver = "nvidia"; # RTX 4070 graphics card
      highDpi = false; # Set to true for high DPI displays
    };
  };
  
  # Enable remote access features
  modules.remoteAccess = {
    enable = true;
    ssh = {
      enable = true;
      port = 22;
      passwordAuthentication = true;
      permitRootLogin = "prohibit-password";
    };
    rustdesk = {
      enable = true;
      server = {
        enable = true; # Run local RustDesk server
        relayPort = 21117;
        wsPort = 21118;
        tcpPort = 21119;
      };
    };
    fail2ban = {
      enable = true;
      maxRetries = 5;
      banTime = "10m";
      ignoreIP = [ "127.0.0.1/8" "::1" "192.168.1.0/24" ];
    };
    firewall = {
      allowedTCPPorts = [ ];
      allowedUDPPorts = [ ];
    };
  };
  
  # Boot loader configuration
  boot = {
    # Use systemd-boot
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 10; # Keep last 10 generations
        editor = false; # Disable editor for security
      };
      efi.canTouchEfiVariables = true;
      timeout = 3; # Boot menu timeout in seconds
    };
    
    # Kernel parameters
    kernelParams = [
      "quiet"
      "splash"
      "nvidia-drm.modeset=1" # For NVIDIA GPUs
    ];
    
    # Use latest kernel
    kernelPackages = pkgs.linuxPackages_latest;
    
    # Enable SysRq keys
    kernel.sysctl = {
      "kernel.sysrq" = 1;
    };
    
    # Initial RAM disk
    initrd = {
      # Modules to load early
      availableKernelModules = [
        "xhci_pci"
        "ahci"
        "nvme"
        "usbhid"
        "usb_storage"
        "sd_mod"
      ];
    };
    
    # Support NTFS and CIFS (for network shares)
    supportedFilesystems = [ "ntfs" "cifs" ];

    # Plymouth boot splash
    plymouth = {
      enable = true;
      theme = "breeze";
    };
  };

  # Shared export, served locally from /data/export (see nfs-export.nix, docs/nfs-export.md)
  fileSystems."/mnt/export" = {
    device = "/data/export";
    fsType = "none";
    options = [
      "bind"
      "nofail"
      "x-systemd.requires-mounts-for=/data"
    ];
  };
  
  # Local SLURM cluster for s9s testing
  services.slurm-local = {
    enable = true;
    gpu.enable = true;
    gpu.deviceFile = "/dev/nvidia0";
  };

  # Networking configuration
  networking = {
    # Enable NetworkManager (desktop-friendly)
    networkmanager = {
      enable = true;
      dns = "default"; # Use DHCP-provided DNS
      wifi = {
        backend = "wpa_supplicant";
        macAddress = "random"; # Privacy
      };

      # Declarative profile for the onboard 2.5GbE NIC (enp42s0).
      # Without this, NM's DHCP client gave up (~45s of retries) before the
      # switch finished its STP listening/learning delay, and ipv4.may-fail
      # (NM default: true) let the connection report "connected" via IPv6
      # only, leaving no IPv4 lease after every reboot until set manually.
      ensureProfiles.profiles."Wired connection 1" = {
        connection = {
          id = "Wired connection 1";
          uuid = "bd8c3aa3-2139-3ddb-bafe-e2b45ba78ecc";
          type = "ethernet";
          interface-name = "enp42s0";
          autoconnect-priority = 0;
        };
        ethernet.auto-negotiate = true;
        ipv4 = {
          method = "auto";
          dhcp-timeout = 60;
          may-fail = false;
        };
        ipv6 = {
          method = "auto";
          addr-gen-mode = "stable-privacy";
        };
      };
    };
    
    # Firewall configuration
    firewall = {
      enable = true;
      allowPing = true;
      # Trust libvirt bridge so VMs can DHCP and communicate with host services
      trustedInterfaces = [ "virbr0" ];
      # Open ports for development
      allowedTCPPorts = [
        22    # SSH
        80    # HTTP
        443   # HTTPS
        3000  # Development servers
        3001  # Development servers
        8080  # Alternative HTTP
        8081  # Alternative HTTP
        8888  # Jupyter notebooks
        9090  # Prometheus
        9999  # Development profiling
        5000  # Docker registry
        5001  # Docker registry UI
        6443  # k3s API server
        10250 # Kubelet metrics
        18080 # Development servers
        18081 # Development servers
        18082 # Development servers
        15174 # Development servers
      ];
      allowedUDPPorts = [
        # mDNS
        5353
      ];
    };
    
    # Enable IPv6
    enableIPv6 = true;
    
    # Hosts file additions
    hosts = {
      "127.0.0.1" = [ "localhost" "dev.local" ];
      "::1" = [ "localhost" "dev.local" ];
    };
    
  };
  
  # Enable enhanced development features
  modules.development = {
    # Container development - temporarily disabled
    containers = {
      enable = false;
      docker = {
        enable = false; # Using Podman with Docker compatibility
        buildkit = true;
        compose.enable = true;
      };
      devcontainers.enable = true;
      tools = {
        dive = true;
        lazydocker = true;
        ctop = true;
        hadolint = true;
      };
    };
    
    # Code quality and security - temporarily disabled
    codeQuality = {
      enable = false;
      linting.enable = true;
      formatting = {
        enable = true;
        prettier.enable = true;
      };
      security = {
        enable = true;
        gitSecrets = true;
        gitleaks = true;
        trivy = true;
        semgrep = true;
      };
      preCommit.enable = true;
    };
    
    # Performance profiling - temporarily disabled
    profiling = {
      enable = false;
      systemProfilers.enable = true;
      languageProfilers.enable = true;
      debuggers.enable = true;
      benchmarking = {
        enable = true;
        hyperfine = true;
        wrk = true;
        vegeta = true;
      };
      visualization = {
        enable = true;
        flamegraph = true;
      };
    };
    
    # Remote development - temporarily disabled
    remoteDev = {
      enable = false;
      ssh = {
        enable = true;
        forwardAgent = true;
      };
      vscodeServer = {
        enable = true;
        extensions = [
          "ms-python.python"
          "rust-lang.rust-analyzer"
          "golang.go"
          "dbaeumer.vscode-eslint"
        ];
      };
      collaboration = {
        enable = true;
        tmux.enable = true;
        tmate = true;
      };
      tools = {
        mosh = true;
        eternal-terminal = true;
        asciinema = true;
      };
    };
  };
  
  # Enable Kubernetes (k3s) with advanced features
  modules.containers = {
    enable = true;
    
    
    # Local container registry for development (disabled)
    registry = {
      enable = false;
      port = 5000;
      storage = "/var/lib/registry";
    };
    
    # Kubernetes (k3s) configuration
    kubernetes = {
      enable = true;
      
      # Disable development registry
      development.registry.enable = false;
      distribution = "k3s";
      role = "single"; # All-in-one for development
      
      # Network configuration
      networking = {
        serviceCIDR = "10.43.0.0/16";
        clusterCIDR = "10.42.0.0/16";
      };
      
      # Features
      features = {
        traefik = true;        # Ingress controller
        servicelb = true;      # Load balancer
        metrics = true;        # Resource metrics
        localStorage = true;   # Local path provisioner
      };
      
      
      
      # GitOps with ArgoCD
      argocd = {
        enable = true;
        adminPassword = "change-me"; # Override in /etc/nixos/secrets or via sops
        applications = [ "sample-app" ];
        sealedSecrets = {
          enable = true;
          namespace = "kube-system";
        };
        notifications = {
          enable = true;
          slack = {
            enable = false; # Enable when you have a webhook
            webhook = "";
            channel = "#deployments";
          };
        };
      };
      
      # Service Mesh with Istio - temporarily disabled to fix build issues
      # istio = {
      #   enable = true;
      #   profile = "demo"; # Full feature set for development
      #   version = "1.20.0";
      #   
      #   security = {
      #     mtls = {
      #       enable = true;
      #       mode = "PERMISSIVE"; # Allow both mTLS and plain text
      #     };
      #     authz = {
      #       enable = true;
      #       defaultDeny = false; # Start permissive, tighten later
      #     };
      #   };
      #   
      #   observability = {
      #     tracing = {
      #       enable = true;
      #       jaeger = {
      #         enable = true;
      #         sampling = 1; # 1% sampling for development
      #       };
      #     };
      #     kiali = {
      #       enable = true;
      #     };
      #     prometheus = {
      #       enable = true;
      #     };
      #   };
      #   
      #   gateway = {
      #     enable = true;
      #     replicas = 1;
      #     loadBalancer = false; # Use NodePort for development
      #   };
      #   
      #   trafficManagement = {
      #     canary.enable = true;
      #     circuitBreaker.enable = true;
      #     retries = {
      #       enable = true;
      #       attempts = 3;
      #     };
      #   };
      #   
      #   namespaces = [ "development" "staging" "production" ];
      # };
    };
    
    # Development tools
    tools = {
      enable = true;
    };
    
  };
  
  # Time zone and locale
  time.timeZone = lib.mkForce "Europe/London"; # London timezone
  
  # Internationalization
  i18n = {
    defaultLocale = "en_US.UTF-8";
    extraLocaleSettings = {
      LC_ADDRESS = "en_US.UTF-8";
      LC_IDENTIFICATION = "en_US.UTF-8";
      LC_MEASUREMENT = "en_US.UTF-8";
      LC_MONETARY = "en_US.UTF-8";
      LC_NAME = "en_US.UTF-8";
      LC_NUMERIC = "en_US.UTF-8";
      LC_PAPER = "en_US.UTF-8";
      LC_TELEPHONE = "en_US.UTF-8";
      LC_TIME = "en_US.UTF-8";
    };
  };
  
  # Console configuration
  console = {
    packages = with pkgs; [ terminus_font ];
    font = "ter-v16b";
    keyMap = "uk";
  };
  
  # Users configuration
  users = {
    # Disable mutable users
    mutableUsers = false;
    
    # Define users
    users = {
      jontk = {
        isNormalUser = true;
        description = "Jon Thor Kristinsson";
        hashedPasswordFile = "/etc/nixos/secrets/jontk-password-hash";
        extraGroups = [
          "wheel"
          "networkmanager"
          "audio"
          "video"
          "dialout"
          "docker"
          "libvirtd"
          "kvm"
          "input"
          "render"
        ];
        shell = pkgs.zsh;
        openssh.authorizedKeys.keys = [
          # GitHub key
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKaJLsLPvlPcHfK/PBdgI27vh6a7aOy6JWKXso6lZF5h git@jontk.com"
          # Personal key
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGKj7IWs0Vy85Sv3uMjLrRtQ+kwC2yMNmge+svF7XPZV git@jontk.com"
        ];
      };
      
      # Root user configuration
      root = {
        hashedPasswordFile = "/etc/nixos/secrets/root-password-hash";
      };
    };
  };
  
  # System packages
  environment.systemPackages = with pkgs; [
    # Essential system tools
    vim
    wget
    curl
    git
    htop
    btop
    tree
    file
    which
    gnumake
    
    # System administration
    pciutils
    usbutils
    lshw
    dmidecode
    
    # Network tools
    iproute2
    iputils
    dnsutils
    nmap
    netcat
    traceroute
    
    # File systems
    ntfs3g
    exfat
    e2fsprogs
    btrfs-progs
    xfsprogs
    cifs-utils
    erofs-utils   # mkfs.erofs, fsck.erofs — EROFS filesystem tools for composefs bundles
    composefs     # mkcomposefs, composefs-info, mount.composefs — composefs image creation
    
    # Compression
    zip
    unzip
    p7zip
    
    # Terminal utilities
    tmux
    screen
    ttyd
    
    # Hardware monitoring
    lm_sensors
    smartmontools

    # Cryptography and password tools
    openssl
    pwgen
  ];
  
  
  # Programs configuration
  programs = {
    # Enable zsh system-wide
    zsh = {
      enable = true;
      enableCompletion = true;
      autosuggestions.enable = true;
      syntaxHighlighting.enable = true;
    };
    
    # Enable mtr (network diagnostic tool)
    mtr.enable = true;
    
    # Enable GNU Privacy Guard
    gnupg.agent = {
      enable = true;
      enableSSHSupport = true;
      pinentryPackage = pkgs.pinentry-gtk2;
    };
    
    # Enable git
    git = {
      enable = true;
      lfs.enable = true;
    };
    
    # SSH configuration
    ssh = {
      startAgent = false; # We use gpg-agent
      extraConfig = ''
        Host *
          ServerAliveInterval 60
          ServerAliveCountMax 3
      '';
    };
    
    # Neovim as default editor
    neovim = {
      enable = true;
      defaultEditor = true;
      viAlias = true;
      vimAlias = true;
    };
  };
  
  # Services configuration
  services = {
    # X11 configuration (for compatibility, even with Wayland)
    xserver = {
      enable = true;
      
      # Configure keyboard
      xkb = {
        layout = lib.mkForce "gb";
        variant = "";
        options = "caps:escape"; # Caps Lock as Escape
      };
      
      # Touchpad configuration kept for X11 compatibility
      # (actual libinput config moved to services.libinput)
      
      # Video drivers (will be specified in hardware-configuration.nix)
      videoDrivers = [ ];
    };
    
    # Enable CUPS for printing
    printing = {
      enable = true;
      drivers = with pkgs; [
        gutenprint
        hplip
        epson-escpr
        epson-escpr2
      ];
    };
    
    # Enable sound with PipeWire
    pipewire = {
      enable = true;
      alsa = {
        enable = true;
        support32Bit = true;
      };
      pulse.enable = true;
      jack.enable = true;
      wireplumber.enable = true;
    };
    
    # SSH server is configured via modules.remoteAccess
    
    # Touchpad support
    libinput = {
      enable = true;
      touchpad = {
        naturalScrolling = true;
        tapping = true;
        clickMethod = "clickfinger";
        disableWhileTyping = true;
      };
    };
    
    # Disable PulseAudio as we're using PipeWire
    pulseaudio.enable = false;
    
    # Enable fstrim for SSDs
    fstrim.enable = true;
    
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = [ "/" ];
    };

    # Thermald is for Intel CPUs - disable for AMD system
    # thermald.enable = true;
    
    # Enable TLP for laptop power management
    tlp = {
      enable = true;
      settings = {
        CPU_SCALING_GOVERNOR_ON_AC = lib.mkForce "performance";
        CPU_SCALING_GOVERNOR_ON_BAT = lib.mkForce "powersave";
        START_CHARGE_THRESH_BAT0 = 75;
        STOP_CHARGE_THRESH_BAT0 = 80;
      };
    };
    
    # Bluetooth
    blueman.enable = true;
    
    # Enable GVFS for trash and mounting
    gvfs.enable = true;
    
    # Enable Avahi for network discovery
    avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
      publish = {
        enable = true;
        addresses = true;
        workstation = true;
      };
    };
    
    # System monitoring
    smartd = {
      enable = true;
      autodetect = true;
    };
    
    # Enable locate database
    locate = {
      enable = true;
      package = pkgs.plocate;
      pruneBindMounts = true;
    };
  };
  
  # Security configuration
  security = {
    # Enable PolicyKit
    polkit.enable = true;
    
    # Enable rtkit for real-time scheduling
    rtkit.enable = true;
    
    # PAM configuration
    pam.services = {
      swaylock = {};
      login.enableGnomeKeyring = true;
    };
    
    # Sudo configuration
    sudo = {
      enable = true;
      wheelNeedsPassword = true;
      extraRules = [
        {
          users = [ "jontk" ];
          commands = [
            {
              command = "ALL";
              options = [ "NOPASSWD" ];
            }
          ];
        }
      ];
    };
  };
  
  # Hardware configuration
  hardware = {
    # Enable all firmware
    enableAllFirmware = true;
    enableRedistributableFirmware = true;
    
    # CPU microcode - enable AMD only
    cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
    
    # Graphics
    graphics = {
      enable = true;
      enable32Bit = true;
    };
    
    # Bluetooth
    bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings = {
        General = {
          Enable = "Source,Sink,Media,Socket";
          Experimental = true;
        };
      };
    };
    
    # Sound configuration moved to services.pulseaudio
  };
  
  # System environment
  environment = {
    # Session variables
    sessionVariables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
      BROWSER = "firefox";
      TERMINAL = "alacritty";
      # XDG directories
      XDG_CACHE_HOME = "$HOME/.cache";
      XDG_CONFIG_HOME = "$HOME/.config";
      XDG_DATA_HOME = "$HOME/.local/share";
      XDG_STATE_HOME = "$HOME/.local/state";
    };
    
    # Default shell
    shells = with pkgs; [ bash zsh ];
    
    # System-wide aliases
    shellAliases = {
      # System management
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos";
      update = "nix flake update";
      upgrade = "sudo nixos-rebuild switch --upgrade --flake /etc/nixos";
      
      # Convenience
      l = "ls -CF";
      
      # Safety
      cp = "cp -i";
      mv = "mv -i";
      rm = "rm -i";
    };
  };
  
  # Systemd configuration
  systemd = {
    
    # User services
    user.services = {
      # Example: Backup service
      # backup-home = {
      #   description = "Backup home directory";
      #   serviceConfig = {
      #     Type = "oneshot";
      #     ExecStart = "${pkgs.rsync}/bin/rsync -av $HOME/ /backup/";
      #   };
      # };
    };
    
    # Temporary files
    tmpfiles.rules = [
      "d /var/cache/nixos 0755 root root -"
      "d /var/log/journal 0755 root root -"
      # Create /bin/bash symlink for script compatibility
      "L+ /bin/bash - - - - ${pkgs.bash}/bin/bash"
    ];
  };
  
  # Fonts configuration
  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      # System fonts
      dejavu_fonts
      liberation_ttf
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-emoji
      
      # Programming fonts
      fira-code
      fira-code-symbols
      jetbrains-mono
      cascadia-code
      
      # Nerd Fonts
      nerd-fonts.fira-code
      nerd-fonts.jetbrains-mono
      nerd-fonts.hack
      nerd-fonts.iosevka
      nerd-fonts.symbols-only
      
      # Icon fonts
      font-awesome
      material-design-icons
    ];
    
    # Font configuration
    fontconfig = {
      enable = true;
      defaultFonts = {
        serif = [ "Noto Serif" "DejaVu Serif" ];
        sansSerif = [ "Noto Sans" "DejaVu Sans" ];
        monospace = [ "JetBrains Mono" "FiraCode Nerd Font" ];
        emoji = [ "Noto Color Emoji" ];
      };
    };
  };
  
  # Virtualisation
  virtualisation = {
    # Docker (disabled in favor of Podman with Docker compatibility)
    # docker = {
    #   enable = true;
    #   enableOnBoot = true;
    #   autoPrune = {
    #     enable = true;
    #     dates = "weekly";
    #   };
    # };
    
    # Libvirt for VMs
    libvirtd = {
      enable = true;
      qemu = {
        ovmf.enable = true;
        swtpm.enable = true;
      };
      # Start the default NAT network on boot so VMs get DHCP
      onBoot = "start";
    };
    
    # Podman as Docker alternative
    podman = {
      enable = true;
      dockerCompat = true;
      defaultNetwork.settings.dns_enabled = true;
    };
  };
  
  # Documentation
  documentation = {
    enable = true;
    man.enable = true;
    info.enable = true;
    doc.enable = true;
    nixos.enable = true;
  };
  
  # Dotfiles now managed by chezmoi instead of Home Manager
  # modules.dotfilesIntegration = {
  #   enable = true;
  #   user = "jontk";
  # };

  # Home Manager integration
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    users.jontk = import ../../users/jontk {
      inherit config pkgs lib;
      isDarwin = false;
      isNixOS = true;
    };
    extraSpecialArgs = {
      inherit (config.nixpkgs) overlays;
      inherit inputs;
      isDarwin = false;
      isNixOS = true;
    };
    sharedModules = [
      ../../modules/dotfiles-integration/home-integration-simple.nix
    ];
  };
  
  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It's perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  # system.stateVersion is already defined at the top of this file
}