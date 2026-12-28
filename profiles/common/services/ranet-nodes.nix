let
  baseurl = "diffumist.me";
in
{
  noboard-tyo = {
    dualStack = true;
    endpoint = "tyo-0.${baseurl}";
    ipv4 = "10.203.0.2";
    ipv6 = "fd42:203::2";
    publicKey = "MCowBQYDK2VwAyEAxaxg3eSL5D7leJWSY3wTVCfBuGZHNXRA7I8iqTCJQfY=";
  };
  wawo-hkg = {
    dualStack = true;
    endpoint = "hkg-0.${baseurl}";
    ipv4 = "10.203.0.3";
    ipv6 = "fd42:203::3";
    publicKey = "MCowBQYDK2VwAyEA5W61PykXaGk/o6hkTbFhO/kGeu+Vyj9Rnx+i2IkUw5E=";
  };
  vpstown-hkg = {
    dualStack = true;
    endpoint = "hkg-1.${baseurl}";
    ipv4 = "10.203.0.4";
    ipv6 = "fd42:203::4";
    publicKey = "MCowBQYDK2VwAyEAb36LDpzA0a54vXQwpmP4RdDG0GJMV5Xw2KZbuPZC+Rg=";
  };
  liteserver-ams = {
    dualStack = true;
    endpoint = "ams-0.${baseurl}";
    ipv4 = "10.203.0.11";
    ipv6 = "fd42:203::11";
    publicKey = "MCowBQYDK2VwAyEAHWD6/iFFNulDjkJ+RnYtdpc5XuuQNg0h83ETEjxuR/I=";
  };
  netcup-nue = {
    dualStack = true;
    endpoint = "nue-0.${baseurl}";
    ipv4 = "10.203.0.12";
    ipv6 = "fd42:203::12";
    publicKey = "MCowBQYDK2VwAyEANQX80uFK9lpujZVGJumGx5MoqGOfrpjPynBGXuVnhHY=";
  };
  rabisu-tur = {
    endpoint = "tur-0.${baseurl}";
    ipv4 = "10.203.0.13";
    ipv6 = "fd42:203::13";
    publicKey = "MCowBQYDK2VwAyEAoCrm/HrKymXZ06qH1UY6TsNqVQ8TASnM+LJ/jqtNBJM=";
  };
  berohost-fra = {
    dualStack = true;
    endpoint = "fra-0.${baseurl}";
    ipv4 = "10.203.0.14";
    ipv6 = "fd42:203::14";
    publicKey = "MCowBQYDK2VwAyEAC3CxSsu3k0hGgEpBr1IHNzX0rMWipXd34C72ZkxQgYk=";
  };
  dedirock-lax = {
    dualStack = true;
    endpoint = "lax-0.${baseurl}";
    ipv4 = "10.203.0.21";
    ipv6 = "fd42:203::21";
    publicKey = "MCowBQYDK2VwAyEA7HDRa9C8RhgvI+G4l+s4pAPaezQezPskA9e0DTIlCZ0=";
  };
  hostdzire-sfo = {
    dualStack = true;
    endpoint = "sjc-0.${baseurl}";
    ipv4 = "10.203.0.22";
    ipv6 = "fd42:203::22";
    publicKey = "MCowBQYDK2VwAyEA5bSezCNGCPGbcjwwRBT8at2v7xvotEAJ+l9DS8bfMRo=";
  };
  vmrack-lax = {
    endpoint = "lax-1.${baseurl}";
    ipv4 = "10.203.0.23";
    ipv6 = "fd42:203::23";
    publicKey = "MCowBQYDK2VwAyEAoJqu1kceg0UIsqlVHkkBkWKmoH6qC73hvm7e1lAPTbg=";
  };
  netcup-mnz = {
    dualStack = true;
    endpoint = "mnz-0.${baseurl}";
    ipv4 = "10.203.0.24";
    ipv6 = "fd42:203::24";
    publicKey = "MCowBQYDK2VwAyEA36Mkx/5pjnVLKh4HJ9uh3qQNuDCXzO1phlD4DEd8ES0=";
  };
  cloudnium-lax = {
    dualStack = true;
    endpoint = "lax-2.${baseurl}";
    ipv4 = "10.203.0.25";
    ipv6 = "fd42:203::25";
    publicKey = "MCowBQYDK2VwAyEAKUx+lmypr6aJSZSINXsTNSgaFAFJ0c3f3H2w2V4fWBI=";
  };
  moecloud-sjc = {
    endpoint = "sjc-1.${baseurl}";
    ipv4 = "10.203.0.26";
    ipv6 = "fd42:203::26";
    publicKey = "MCowBQYDK2VwAyEAUorS8qi1XuWUjGr7h+ZJ1t93KwiqwfueydSFvZY2EOo=";
  };
  vmiss-lax = {
    dualStack = true;
    endpoint = "lax-3.${baseurl}";
    ipv4 = "10.203.0.27";
    ipv6 = "fd42:203::27";
    publicKey = "MCowBQYDK2VwAyEAdfZipMMgZ+B+zKXUHBQ+M/fQ6qEPmj1a/gTgHZhxdqY=";
  };
  raksmart-nyc = {
    endpoint = "nyc-0.${baseurl}";
    ipv4 = "10.203.0.28";
    ipv6 = "fd42:203::28";
    publicKey = "MCowBQYDK2VwAyEAqgH0bBvnaLyJOi8ASOYrMQ4qhuuo8m0ShFquA9gDTBE=";
  };
  google-west = {
    endpoint = "pdx-0.${baseurl}";
    ipv4 = "10.203.0.30";
    ipv6 = "fd42:203::30";
    publicKey = "MCowBQYDK2VwAyEAZ9klOv0f3TuOZiJ4Ie+YkApNjoZDOvic5m5YOkekfzM=";
  };
  google-east = {
    endpoint = "chs-0.${baseurl}";
    ipv4 = "10.203.0.31";
    ipv6 = "fd42:203::31";
    publicKey = "MCowBQYDK2VwAyEAqqz6YqgH6wRBhFrpKyUW5oVuBZnTjrAREPc3PqnCaos=";
  };
}
