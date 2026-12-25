{
  services.teamspeak3 = {
    enable = true;
    openFirewall = true;
    openFirewallServerQuery = false;
    queryIP = "127.0.0.1";
  };

  my.systemd.harden = [ "teamspeak3-server" ];

  systemd.services.teamspeak3-server.serviceConfig = {
    StateDirectory = "teamspeak3-server";
    LogsDirectory = "teamspeak3-server";
  };

  my.networking = {
    usedUDPPorts.teamspeak3-voice = 9987;
    usedTCPPorts = {
      teamspeak3-filetransfer = 30033;
      teamspeak3-query = 10011;
      teamspeak3-query-ssh = 10022;
      teamspeak3-query-http = 10080;
    };
  };
}
