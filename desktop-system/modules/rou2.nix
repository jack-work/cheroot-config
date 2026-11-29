{ inputs, ... }:
{
  flake.modules.homeManager.rou2 =
    { pkgs, ... }:
    {
      home.packages = [
        (inputs.rou2.packages.${pkgs.stdenv.hostPlatform.system}.rou2.overrideAttrs (_: {
          doCheck = false;
        }))
      ];

      my.figaro.providers.rou2 = {
        preset = "gateway";
        catalog_refresh = "15m";
        base_url = "https://rou2.kelliher.info/v1";
        messages_path = "/messages";
        send_figaro_id = true;
        max_request_bytes = 8323072;

        oauth = {
          issuer = "https://auth.kelliher.info";
          client_id = "rou2";
          scopes = [
            "openid"
            "profile"
            "groups"
            "offline_access"
          ];
          flow = "device";
        };

        routing = {
          catalog = "/models";
          rule = [
            {
              model = "openai/*";
              transport = "responses";
            }
          ];
        };

        models = {
          "explabs/glm-5.3".text_only = true;
          "explabs/glm-5.3-uncensored".text_only = true;
        };

        effort = {
          default_rung = "high";
          map_model = "^(?P<model>(?:[a-z0-9_-]+/)?(?:gemini-[a-z0-9.-]+?|claude-(?:opus|sonnet)-[0-9-]+?))-(?P<effort>low|medium|high|xhigh)$";
          model_template = "{{ .Model }}-{{ .Effort }}";
          ladder = {
            low = 0;
            medium = 50;
            high = 75;
            xhigh = 100;
          };
        };
      };
    };
}
