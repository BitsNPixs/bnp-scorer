import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT, type CryptoKey } from "jose";
import { beforeAll, describe, expect, it } from "vitest";

import { admins, handle, type Deps, type Env } from "../src/index";

const TEAM = "https://team.cloudflareaccess.com";
const AUD = "aud-tag-of-bnp-admin";
const env: Env = {
  ADMIN_EMAILS: " Owner@Example.com, second@example.com ",
  ACCESS_TEAM_DOMAIN: `${TEAM}/`,
  ACCESS_AUD: AUD,
};

let cloudflare: CryptoKey;
let stranger: CryptoKey;
let reasons: string[];
let deps: Deps;

beforeAll(async () => {
  const pair = await generateKeyPair("RS256");
  cloudflare = pair.privateKey;
  stranger = (await generateKeyPair("RS256")).privateKey;
  const jwk = { ...(await exportJWK(pair.publicKey)), kid: "k1", alg: "RS256" };
  const keys = createLocalJWKSet({ keys: [jwk] });
  reasons = [];
  deps = { keys: () => keys, log: (e) => reasons.push((e as { reason: string }).reason) };
});

/** A token as Access signs it, with any part changed. */
async function token(
  claims: Record<string, unknown> = { email: "owner@example.com" },
  { key = cloudflare, iss = TEAM, aud = AUD, exp = "5m" }: { key?: CryptoKey; iss?: string; aud?: string; exp?: string | number } = {},
) {
  return new SignJWT(claims)
    .setProtectedHeader({ alg: "RS256", kid: "k1" })
    .setIssuer(iss)
    .setAudience(aud)
    .setIssuedAt()
    .setExpirationTime(exp)
    .sign(key);
}

function get(path: string, jwt?: string, method = "GET") {
  return new Request(`https://bnp-admin.example.workers.dev${path}`, {
    method,
    headers: jwt ? { "cf-access-jwt-assertion": jwt } : {},
  });
}

async function refusedFor(request: Request, e: Env = env) {
  reasons.length = 0;
  const res = await handle(request, e, deps);
  expect(res.status).toBe(404);
  expect(await res.text()).toBe("Not found");
  return reasons[0];
}

describe("the door", () => {
  it("lets in an admin Access signed in, whatever the case of their email", async () => {
    const res = await handle(get("/", await token({ email: "OWNER@example.com" })), env, deps);
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toContain("text/html");
    expect(await res.text()).toContain("<title>BNP Scorer admin</title>");
    const me = await handle(get("/api/whoami", await token({ email: "second@example.com" })), env, deps);
    expect(await me.json()).toEqual({ email: "second@example.com" });
  });

  it("stays shut without Access's token", async () => {
    expect(await refusedFor(get("/"))).toBe("no-token");
  });

  it("refuses a token not signed by Cloudflare's key", async () => {
    expect(await refusedFor(get("/", await token(undefined, { key: stranger })))).toBe("bad-token");
  });

  it("refuses a token for another team or another application", async () => {
    expect(await refusedFor(get("/", await token(undefined, { iss: "https://other.cloudflareaccess.com" })))).toBe(
      "bad-token",
    );
    expect(await refusedFor(get("/", await token(undefined, { aud: "another-app" })))).toBe("bad-token");
  });

  it("refuses an expired token, and one that is not a JWT at all", async () => {
    const past = Math.floor(Date.now() / 1000) - 60;
    expect(await refusedFor(get("/", await token(undefined, { exp: past })))).toBe("bad-token");
    expect(await refusedFor(get("/", "not.a.token"))).toBe("bad-token");
  });

  it("refuses an unsigned token (alg none)", async () => {
    const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const none = `${b64({ alg: "none" })}.${b64({ email: "owner@example.com", iss: TEAM, aud: AUD })}.`;
    expect(await refusedFor(get("/", none))).toBe("bad-token");
  });

  it("refuses a valid token without an email, or for someone not on the list", async () => {
    expect(await refusedFor(get("/", await token({ sub: "service" })))).toBe("no-email");
    expect(await refusedFor(get("/", await token({ email: "stranger@example.com" })))).toBe("not-admin");
  });

  it("lets nobody in when it is not set up", async () => {
    const jwt = await token();
    expect(await refusedFor(get("/", jwt), { ...env, ADMIN_EMAILS: " , " })).toBe("no-admins");
    expect(await refusedFor(get("/", jwt), { ...env, ACCESS_AUD: undefined })).toBe("no-config");
    expect(await refusedFor(get("/", jwt), { ...env, ACCESS_TEAM_DOMAIN: "" })).toBe("no-config");
  });

  it("answers only the page and whoami, never cached or framed", async () => {
    const jwt = await token();
    expect(await refusedFor(get("/other", jwt))).toBe("no-route");
    expect(await refusedFor(get("/", jwt, "POST"))).toBe("no-route");
    const res = await handle(get("/", jwt), env, deps);
    expect(res.headers.get("cache-control")).toBe("no-store");
    expect(res.headers.get("x-frame-options")).toBe("DENY");
  });

  it("serves the console's files to an admin, each with the content policy", async () => {
    const jwt = await token();
    for (const [path, type] of [
      ["/", "text/html"],
      ["/console.css", "text/css"],
      ["/console.js", "text/javascript"],
      ["/review.js", "text/javascript"],
    ]) {
      const res = await handle(get(path, jwt), env, deps);
      expect(res.status, path).toBe(200);
      expect(res.headers.get("content-type")).toContain(type);
      const policy = res.headers.get("content-security-policy") ?? "";
      expect(policy).toContain("default-src 'none'");
      expect(policy).toContain("frame-ancestors 'none'");
      expect(policy).not.toContain("unsafe-inline");
    }
    expect(await (await handle(get("/console.js", jwt), env, deps)).text()).toContain('from "./review.js"');
  });

  it("serves none of them without the door", async () => {
    for (const path of ["/console.css", "/console.js", "/review.js"]) {
      expect(await refusedFor(get(path))).toBe("no-token");
    }
  });

  it("reads the admin list leniently", () => {
    expect([...admins(" A@x.com ,b@Y.com,, ")]).toEqual(["a@x.com", "b@y.com"]);
    expect(admins(undefined).size).toBe(0);
  });
});
