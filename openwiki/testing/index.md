# Files

- [Testing the MCP and OAuth Layer](mcp-testing.md) - How the MCP connector and its OAuth server are tested - the layered suites, the MCPHelpers and OAuthFixtures helpers, transport and header rules, PKCE, refresh rotation and reuse cases, per-tool role and scope denial sweeps, and the rate limiter and telemetry tests.
- [Project Checks and Contract Tests](project-checks.md) - The executable conventions of mc_emcomm - the seven Credo checks MC0001 to MC0007, the test/project consistency tests, and the schema, route, MCP tool and template contract tests. Covers what each one refuses, what to do when it fails, how to make an exception, and how to add a new check.
- [Test Strategy and Support](test-strategy.md) - How the mc_emcomm test suite is organized and run, including the Ecto SQL sandbox, Mox storage mock, Swoosh test adapter, disabled config-gated processes, LiveView and PhoenixTest conventions, and the precommit and prepush quality gates.
