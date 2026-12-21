{
  flake.modules.homeManager.eivbro = {
    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;

      settings."github.com" = {
        HostName = "github.com";
        User = "git";
        IdentityFile = "~/.ssh/id_ed25519_github";
        IdentitiesOnly = true;
      };

      # Rescue stick over WireGuard. rescue.local is the same host on the LAN.
      settings.rescue = {
        HostName = "10.202.0.6";
        User = "root";
        IdentityFile = "~/.ssh/ssh_host_ed25519_key";
        IdentitiesOnly = true;
      };
      settings."rescue.local" = {
        User = "root";
        IdentityFile = "~/.ssh/ssh_host_ed25519_key";
        IdentitiesOnly = true;
      };
    };
  };
}
