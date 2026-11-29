# Files

- [Testing the MCP and OAuth Layer](mcp-testing.md) - How the MCP connector and its OAuth server are tested - the layered suites, the MCPHelpers and OAuthFixtures helpers, transport and header rules, PKCE, refresh rotation and reuse cases, per-tool role and scope denial sweeps, and the rate limiter and telemetry tests.
- [Test Strategy and Support](test-strategy.md) - How the mc_emcomm test suite is organized and run, including the Ecto SQL sandbox, Mox storage mock, Swoosh test adapter, disabled config-gated processes, LiveView and PhoenixTest conventions, and the precommit and prepush quality gates.
