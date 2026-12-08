# Microsoft Intune: the Company Portal enrolls the machine with the work
# account (Entra ID) and checks its compliance. Accounts stay local
{
  config,
  lib,
  ...
}:
let
  cfg = config.dotnix.services.intune;
in
{
  options.dotnix.services.intune.enable =
    lib.mkEnableOption "Microsoft Intune (Company Portal and identity broker)";

  config = lib.mkIf cfg.enable {
    services.intune.enable = true;
  };
}
