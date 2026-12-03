{ ... }:
let
  hubVendor = "1a40";
  hubProduct = "0101";

  udevRule = ''
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="${hubVendor}", ATTR{idProduct}=="${hubProduct}", ATTR{power/control}="on"
  '';
in
{
  flake.modules.nixos.merlin-kvm = {
    services.udev.extraRules = udevRule;
  };
}
