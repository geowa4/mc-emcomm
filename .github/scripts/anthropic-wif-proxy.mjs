#!/usr/bin/env node
// Local proxy that lets a tool which only accepts a static ANTHROPIC_API_KEY
// (OpenWiki) call the Claude API with Workload Identity Federation.
//
// The tool is pointed at this proxy with ANTHROPIC_BASE_URL. For each request
// the proxy drops the placeholder X-Api-Key, adds "Authorization: Bearer" with a
// short-lived Anthropic access token, and forwards to the Claude API.
//
// The access token comes from exchanging a GitHub Actions OIDC token at
// POST /v1/oauth/token (jwt-bearer grant). Federated tokens live only a few
// minutes (at most twice the GitHub token's remaining lifetime), so the proxy
// fetches a fresh GitHub token and re-exchanges shortly before expiry.
// Neither token is ever written to stdout, stderr or disk.
//
// Required env: ACTIONS_ID_TOKEN_REQUEST_URL, ACTIONS_ID_TOKEN_REQUEST_TOKEN
// (set by GitHub when the job has `id-token: write`), ANTHROPIC_FEDERATION_RULE_ID,
// ANTHROPIC_ORGANIZATION_ID, ANTHROPIC_SERVICE_ACCOUNT_ID.
// Optional env: ANTHROPIC_WORKSPACE_ID, ANTHROPIC_WIF_AUDIENCE
// (default https://api.anthropic.com), ANTHROPIC_WIF_PROXY_PORT (default 8787),
// ANTHROPIC_WIF_UPSTREAM (default https://api.anthropic.com),
// ANTHROPIC_WIF_READY_FILE (written once the first exchange succeeds).

import http from "node:http";
import { writeFileSync } from "node:fs";
import { Readable, pipeline } from "node:stream";

const env = process.env;
const upstream = (env.ANTHROPIC_WIF_UPSTREAM || "https://api.anthropic.com").replace(/\/+$/u, "");
const audience = env.ANTHROPIC_WIF_AUDIENCE || "https://api.anthropic.com";
const port = Number(env.ANTHROPIC_WIF_PROXY_PORT || 8787);
const refreshMarginMs = 120_000;

for (const name of [
  "ACTIONS_ID_TOKEN_REQUEST_URL",
  "ACTIONS_ID_TOKEN_REQUEST_TOKEN",
  "ANTHROPIC_FEDERATION_RULE_ID",
  "ANTHROPIC_ORGANIZATION_ID",
  "ANTHROPIC_SERVICE_ACCOUNT_ID",
]) {
  if (!env[name]) {
    console.error(`anthropic-wif-proxy: ${name} is not set`);
    process.exit(1);
  }
}

let cached = null; // { token, expiresAt }
let pending = null;

async function fetchGitHubJwt() {
  const url = new URL(env.ACTIONS_ID_TOKEN_REQUEST_URL);
  url.searchParams.set("audience", audience);
  const res = await fetch(url, {
    headers: { authorization: `Bearer ${env.ACTIONS_ID_TOKEN_REQUEST_TOKEN}` },
  });
  if (!res.ok) {
    throw new Error(`GitHub OIDC token request failed with HTTP ${res.status}`);
  }
  const { value } = await res.json();
  if (!value) {
    throw new Error("GitHub OIDC token response had no value");
  }
  return value;
}

async function exchange() {
  // A fresh GitHub JWT for every exchange: Anthropic rejects a reused jti.
  const assertion = await fetchGitHubJwt();
  const body = {
    grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
    assertion,
    federation_rule_id: env.ANTHROPIC_FEDERATION_RULE_ID,
    organization_id: env.ANTHROPIC_ORGANIZATION_ID,
    service_account_id: env.ANTHROPIC_SERVICE_ACCOUNT_ID,
  };
  if (env.ANTHROPIC_WORKSPACE_ID) {
    body.workspace_id = env.ANTHROPIC_WORKSPACE_ID;
  }
  const res = await fetch(`${upstream}/v1/oauth/token`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) {
    // The error body never contains the token; it explains a failed match.
    const detail = (await res.text()).slice(0, 500);
    throw new Error(`token exchange failed with HTTP ${res.status}: ${detail}`);
  }
  const { access_token: token, expires_in: expiresIn } = await res.json();
  if (!token) {
    throw new Error("token exchange response had no access_token");
  }
  const lifetimeMs = Math.max(60, Number(expiresIn) || 60) * 1000;
  cached = { token, expiresAt: Date.now() + lifetimeMs };
  console.log(`anthropic-wif-proxy: access token refreshed, valid for ${Math.round(lifetimeMs / 1000)}s`);
  return token;
}

async function getToken({ force = false } = {}) {
  if (!force && cached && Date.now() < cached.expiresAt - refreshMarginMs) {
    return cached.token;
  }
  if (!pending) {
    pending = exchange().finally(() => {
      pending = null;
    });
  }
  return pending;
}

const hopByHop = new Set([
  "host",
  "connection",
  "keep-alive",
  "transfer-encoding",
  "content-length",
  "x-api-key",
  "authorization",
]);

function forwardHeaders(incoming, token) {
  const headers = {};
  for (const [name, value] of Object.entries(incoming)) {
    if (!hopByHop.has(name.toLowerCase()) && value !== undefined) {
      headers[name] = Array.isArray(value) ? value.join(", ") : value;
    }
  }
  headers.authorization = `Bearer ${token}`;
  return headers;
}

async function readBody(req) {
  const chunks = [];
  for await (const chunk of req) {
    chunks.push(chunk);
  }
  return chunks.length ? Buffer.concat(chunks) : undefined;
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.url === "/__wif_proxy/health") {
      res.writeHead(200).end("ok");
      return;
    }
    const body = await readBody(req);
    const send = async (token) =>
      fetch(`${upstream}${req.url}`, {
        method: req.method,
        headers: forwardHeaders(req.headers, token),
        body: ["GET", "HEAD"].includes(req.method) ? undefined : body,
      });
    let upstreamRes = await send(await getToken());
    if (upstreamRes.status === 401) {
      // The token may have been revoked or expired early: re-exchange once.
      await upstreamRes.body?.cancel();
      upstreamRes = await send(await getToken({ force: true }));
    }
    const headers = {};
    upstreamRes.headers.forEach((value, name) => {
      // fetch has already decoded the body, so drop encoding and length.
      if (!["content-encoding", "content-length", "transfer-encoding", "connection"].includes(name)) {
        headers[name] = value;
      }
    });
    res.writeHead(upstreamRes.status, headers);
    if (upstreamRes.body) {
      // pipeline() handles a client that disconnects mid-stream without
      // crashing the proxy for the rest of the run.
      pipeline(Readable.fromWeb(upstreamRes.body), res, (error) => {
        if (error && error.code !== "ERR_STREAM_PREMATURE_CLOSE") {
          console.error(`anthropic-wif-proxy: response stream failed: ${error.message}`);
        }
      });
    } else {
      res.end();
    }
  } catch (error) {
    console.error(`anthropic-wif-proxy: ${error.message}`);
    if (!res.headersSent) {
      res.writeHead(502, { "content-type": "application/json" });
    }
    res.end(
      JSON.stringify({
        type: "error",
        error: { type: "api_error", message: `anthropic-wif-proxy: ${error.message}` },
      }),
    );
  }
});

try {
  // Exchange once up front so a misconfigured rule fails this step clearly.
  await getToken();
} catch (error) {
  console.error(`anthropic-wif-proxy: ${error.message}`);
  process.exit(1);
}

server.listen(port, "127.0.0.1", () => {
  console.log(`anthropic-wif-proxy: listening on http://127.0.0.1:${port}`);
  if (env.ANTHROPIC_WIF_READY_FILE) {
    writeFileSync(env.ANTHROPIC_WIF_READY_FILE, "ready\n");
  }
});
