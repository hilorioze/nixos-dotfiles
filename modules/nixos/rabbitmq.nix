{
  # keep-sorted start
  lib',
  lib,
  # keep-sorted end
  ...
}: let
  jsonAttrs = with lib.types; attrsOf json;
in {
  options.services.rabbitmq.definitions = lib.mkOption {
    type = with lib.types;
      submodule {
        options = {
          bindings = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              arguments = lib.mkOption {
                type = jsonAttrs;

                default = {};
              };

              destination = lib.mkOption {
                type = str;
              };

              destination_type = lib.mkOption {
                type = enum [
                  # keep-sorted start
                  "exchange"
                  "queue"
                  # keep-sorted end
                ];
              };

              routing_key = lib.mkOption {
                type = str;
              };

              source = lib.mkOption {
                type = str;
              };

              vhost = lib.mkOption {
                type = str;
              };
            };

            default = [];
          };

          exchanges = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              arguments = lib.mkOption {
                type = jsonAttrs;

                default = {};
              };

              auto_delete = lib.mkOption {
                type = bool;

                default = false;
              };

              durable = lib.mkOption {
                type = bool;

                default = true;
              };

              internal = lib.mkOption {
                type = bool;

                default = false;
              };

              name = lib.mkOption {
                type = str;
              };

              type = lib.mkOption {
                type = str;
              };

              vhost = lib.mkOption {
                type = str;
              };
            };

            default = [];
          };

          global_parameters = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              name = lib.mkOption {
                type = str;
              };

              value = lib.mkOption {
                type = json;
              };
            };

            default = [];
          };

          parameters = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              component = lib.mkOption {
                type = str;
              };

              name = lib.mkOption {
                type = str;
              };

              value = lib.mkOption {
                type = json;
              };

              vhost = lib.mkOption {
                type = str;
              };
            };

            default = [];
          };

          permissions = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              configure = lib.mkOption {
                type = str;
              };

              read = lib.mkOption {
                type = str;
              };

              user = lib.mkOption {
                type = str;
              };

              vhost = lib.mkOption {
                type = str;
              };

              write = lib.mkOption {
                type = str;
              };
            };

            default = [];
          };

          policies = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              apply-to = lib.mkOption {
                type = enum [
                  # keep-sorted start
                  "all"
                  "classic_queues"
                  "exchanges"
                  "queues"
                  "quorum_queues"
                  "streams"
                  # keep-sorted end
                ];

                default = "all";
              };

              definition = lib.mkOption {
                type = jsonAttrs;
              };

              name = lib.mkOption {
                type = str;
              };

              pattern = lib.mkOption {
                type = str;
              };

              priority = lib.mkOption {
                type = int;

                default = 0;
              };

              vhost = lib.mkOption {
                type = str;
              };
            };

            default = [];
          };

          queues = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              arguments = lib.mkOption {
                type = jsonAttrs;

                default = {};
              };

              auto_delete = lib.mkOption {
                type = bool;

                default = false;
              };

              durable = lib.mkOption {
                type = bool;

                default = true;
              };

              exclusive = lib.mkOption {
                type = bool;

                default = false;
              };

              name = lib.mkOption {
                type = str;
              };

              type = lib.mkOption {
                type = nullOr str;

                default = null;
              };

              vhost = lib.mkOption {
                type = str;
              };
            };

            default = [];
          };

          rabbit_version = lib.mkOption {
            type = nullOr str;

            default = null;
          };

          rabbitmq_version = lib.mkOption {
            type = nullOr str;

            default = null;
          };

          topic_permissions = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              exchange = lib.mkOption {
                type = str;
              };

              read = lib.mkOption {
                type = str;
              };

              user = lib.mkOption {
                type = str;
              };

              vhost = lib.mkOption {
                type = str;
              };

              write = lib.mkOption {
                type = str;
              };
            };

            default = [];
          };

          users = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              hashing_algorithm = lib.mkOption {
                type = str;
              };

              limits = lib.mkOption {
                type = json;

                default = {};
              };

              name = lib.mkOption {
                type = str;
              };

              password_hash = lib.mkOption {
                type = str;
              };

              tags = lib.mkOption {
                type = either str (listOf str);

                default = [];
              };
            };

            default = [];
          };

          vhosts = lib.mkOption {
            type = lib'.options.listOfSubmodule {
              description = lib.mkOption {
                type = nullOr str;

                default = null;
              };

              # rabbitmq exports vhost `limits` in definitions, but importing definitions does not restore them; the actual limit state lives in the `vhost-limits` runtime parameter
              # limits = lib.mkOption {
              #   type = json;
              #
              #   default = {};
              # };

              metadata = lib.mkOption {
                type = jsonAttrs;

                default = {};
              };

              name = lib.mkOption {
                type = str;
              };

              tags = lib.mkOption {
                type = listOf str;

                default = [];
              };

              tracing = lib.mkOption {
                type = nullOr bool;

                default = null;
              };
            };

            default = [];
          };
        };
      };

    default = {};

    apply = lib'.attrsets.pruneAttrs;
  };
}
