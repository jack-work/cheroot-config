{ inputs, ... }:
{
  flake.modules.homeManager.figaro-credo =
    { lib, ... }:
    {
      home.activation.copyFigaroCredo = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run install -m 644 ${inputs.figaro-credo}/credo.md "$HOME/.config/figaro/credo.md.new"
        run mv -fT "$HOME/.config/figaro/credo.md.new" "$HOME/.config/figaro/credo.md"
      '';
    };
}
