# Recherche de vols — V2-ADR-023.

module "flight_search_lambda" {
  source = "../../modules/flight_search_lambda"

  function_name = "${local.name_prefix}-flight-search"
  source_dir    = "${path.root}/../../../lambda/flight_search"
  secret_name   = "${local.name_prefix}/flight-search/provider-key"

  log_retention_days = 30
  tags               = local.common_tags
}

data "aws_iam_policy_document" "gateway_flight_search" {
  statement {
    sid       = "InvokeOnlyFlightSearchLambda"
    actions   = ["lambda:InvokeFunction"]
    resources = [module.flight_search_lambda.function_arn]
  }
}

resource "aws_iam_role_policy" "gateway_flight_search" {
  name   = "${local.name_prefix}-gateway-flight-search"
  role   = aws_iam_role.agentcore_gateway.id
  policy = data.aws_iam_policy_document.gateway_flight_search.json
}

resource "aws_bedrockagentcore_gateway_target" "flight_search" {
  count              = var.enable_platform ? 1 : 0
  name               = "${local.name_prefix}-flight-search"
  gateway_identifier = aws_bedrockagentcore_gateway.tools_mcp[0].gateway_id
  description        = "Read-only flight search. Receives no user identity."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = module.flight_search_lambda.function_arn

        tool_schema {
          inline_payload {
            name        = "search_flights"
            description = "Search real flights and current prices for a route and dates. Returns the cheapest offers and a link to the results page. Does not book."
            input_schema {
              type = "object"
              property {
                name        = "originCity"
                type        = "string"
                description = "Departure city, in English, without accents. Never an airport code."
                required    = true
              }
              property {
                name        = "originCountry"
                type        = "string"
                description = "Departure country, ISO 3166 two-letter code, for example FR."
                required    = true
              }
              property {
                name        = "destinationCity"
                type        = "string"
                description = "Arrival city, in English, without accents. Never an airport code."
                required    = true
              }
              property {
                name        = "destinationCountry"
                type        = "string"
                description = "Arrival country, ISO 3166 two-letter code, for example DZ."
                required    = true
              }
              property {
                name        = "outboundDate"
                type        = "string"
                description = "Departure date, YYYY-MM-DD."
                required    = true
              }
              property {
                name        = "returnDate"
                type        = "string"
                description = "Return date, YYYY-MM-DD. Leave out for a one-way flight."
              }
              property {
                name        = "adults"
                type        = "integer"
                description = "Number of adults, 1 to 9. Defaults to 1."
              }
              property {
                name        = "cabin"
                type        = "string"
                description = "economy, premium_economy, business or first. Defaults to economy."
              }
              property {
                name        = "maxPrice"
                type        = "number"
                description = "Total budget in euros, if the user gave one."
              }
            }
          }
        }
      }
    }
  }

  depends_on = [aws_iam_role_policy.gateway_flight_search]
}
