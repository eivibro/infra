{
  # SSH in the initrd, for unlocking the LUKS root remotely. The host key is
  # state on disk, kept apart from the system's own host key.
  #
  # The I225-V has two predictable names for one port: eno1 (onboard, the name
  # udev keeps) and enp8s0 (PCI path). The old ip= line named enp8s0 and ended
  # with a colon. systemd 262 rejects that trailing colon, so the initrd
  # network generator failed and DHCP never started. Match the MAC instead, so
  # the name does not matter.
  flake.modules.nixos.masterchiefInitrdUnlock = {
    boot.initrd = {
      availableKernelModules = ["igc"];

      systemd.network.networks."10-ethernet" = {
        matchConfig.MACAddress = "10:7c:61:48:8a:66";
        networkConfig.DHCP = "ipv4";
        dhcpV4Config.Hostname = "masterchief";
      };

      # The SSH session is the passphrase prompt. It exits once the disk opens.
      systemd.users.root.shell = "/bin/systemd-tty-ask-password-agent";

      network = {
        enable = true;
        ssh = {
          enable = true;
          port = 2222;
          hostKeys = ["/etc/secrets/initrd/ssh_host_ed25519_key"];
          # authorizedKeys defaults to root's keys in masterchief.nix.
        };
      };
    };
  };
}
