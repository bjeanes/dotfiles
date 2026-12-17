{
  # NetworkManager otherwise counts a connection as up once either IPv4 or
  # IPv6 is. When IPv6 finishes first, `network-online.target` is reached
  # before there is an IPv4 route. The timeout is in milliseconds.
  networking.networkmanager.settings.connection."ipv4.required-timeout" = 30000;
}
