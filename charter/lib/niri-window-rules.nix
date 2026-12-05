{ lib }:
let
  blocks =
    text:
    map (piece: builtins.head (lib.splitString "\n}" piece)) (
      builtins.tail (lib.splitString "window-rule {" text)
    );
  lines = block: map lib.trim (lib.splitString "\n" block);
  directive = prefix: found: builtins.filter (lib.hasPrefix prefix) (lib.concatMap lines found);
in
{ appId, text }:
let
  every = blocks text;
  own = builtins.filter (b: builtins.elem ''match app-id=r#"${appId}"#'' (lines b)) every;
in
{
  openFocused = directive "open-focused " own;
  openOnOutput = directive "open-on-output " own;
  anyOpenFocused = directive "open-focused " every;
  anyOpenOnOutput = directive "open-on-output " every;
}
