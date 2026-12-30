from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    # JWKS / authentication (V2-LLD-001 §7.1.4)
    sse_keepalive_seconds: int
    cognito_issuer: str
    cognito_app_client_id: str
    jwks_cache_ttl_seconds: int
    jwks_stale_tolerance_seconds: int
    jwks_refresh_min_interval_seconds: int

    # Agent runtime (V2-LLD-003 §12.1)
    # Empty string = stub mode (no AgentCore Runtime call)
    agentcore_runtime_arn: str = ""
    agent_runtime_endpoint_name: str = "default"
    bedrock_invocation_id: str = ""
    agent_prompt_version: str = "v1"

    # Transport bounds for the AgentCore Runtime call. The read timeout also bounds how
    # long a disconnected client keeps a worker thread busy: cancellation does not reach
    # an in-flight call. The adapter caps it at the deadline it hands to Runtime.
    agent_runtime_connect_timeout_seconds: int = 5
    agent_runtime_read_timeout_seconds: int = 115

    # Agent budgets (V2-LLD-003 §5.2) — defaults are configurable via SSM/Secrets
    agent_max_turns: int = 10
    agent_max_tool_calls: int = 20
    agent_max_tokens: int = 8192
    agent_deadline_seconds: int = 120

    # Shared cancellation registry (V2-ADR-021). Empty = in-memory, single process only.
    operations_table_name: str = ""
    cancel_poll_interval_seconds: float = 1.0


settings = Settings()
