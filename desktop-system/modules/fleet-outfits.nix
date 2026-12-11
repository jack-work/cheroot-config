let
  viaRou2 = model: {
    layers = [
      "house"
      "via-rou2"
    ];
    system.model = model;
  };
  opusAuto = viaRou2 "claude-opus-5-5@auto";
  sonnetAuto = viaRou2 "claude-sonnet-5-5@auto";
in
{
  flake.modules.homeManager.fleet-outfits = {
    my.figaro.outfits = {
      "model/opus5-auto" = opusAuto;
      "model/sonn5-auto" = sonnetAuto;
      "model/sonncop" = {
        layers = [
          "house"
          "via-copilot"
        ];
        system.model = "claude-sonnet-5.5";
      };
      "default/default-copilot" = {
        layers = [
          "house"
          "via-copilot"
        ];
        system = {
          eager_tool_streaming = true;
          ttl = "7d";
          model = "claude-opus-5.5";
        };
      };
      "model/opus5-max".layers = [
        "house"
        "via-rou2"
      ];
      "model/opus5-max".system.model = "anthropic-max/claude-opus-5-5";
      "model/sonn5-max".layers = [
        "house"
        "via-rou2"
      ];
      "model/sonn5-max".system.model = "anthropic-max/claude-sonnet-5-5";
      "model/opus5-kic".layers = [
        "house"
        "via-rou2"
      ];
      "model/opus5-kic".system.model = "anthropic-kic/claude-opus-5-5";
      "model/sonn5-kic".layers = [
        "house"
        "via-rou2"
      ];
      "model/sonn5-kic".system.model = "anthropic-kic/claude-sonnet-5-5";
      "model/opus5-kic2".layers = [
        "house"
        "via-rou2"
      ];
      "model/opus5-kic2".system.model = "anthropic-kic-2/claude-opus-5-5";
      "model/sonn5-kic2".layers = [
        "house"
        "via-rou2"
      ];
      "model/sonn5-kic2".system.model = "anthropic-kic-2/claude-sonnet-5-5";
      "model/neon".layers = [
        "house"
        "via-rou2"
      ];
      "model/neon".system.model = "gemini/gemini-4-neon";
      "model/review-sonnet".layers = [
        "house"
        "via-rou2"
      ];
      "model/review-sonnet".system.model = "anthropic-kic/claude-sonnet-5-5";
      "model/fable-kic".layers = [
        "house"
        "via-rou2"
      ];
      "model/fable-kic".system.model = "anthropic-kic/claude-fable-5-2";
      "model/fable-kic2".layers = [
        "house"
        "via-rou2"
      ];
      "model/fable-kic2".system.model = "anthropic-kic-2/claude-fable-5-2";
      "default/default_kic".layers = [
        "house"
        "via-rou2"
      ];
      "default/default_kic".system = {
        model = "anthropic-kic/claude-opus-5-5";
        eager_tool_streaming = true;
        ttl = "7d";
        reap_if_empty = true;
        methods.enabled = true;
        methods.reasoning-effort.keep_cache = false;
      };
    };
  };
}
