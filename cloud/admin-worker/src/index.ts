// The admin site's door. Cloudflare Access signs visitors in before this
// Worker runs and sends a signed token (Cf-Access-Jwt-Assertion) with every
// request it lets through. The Worker checks that token itself, as
// Cloudflare documents (cloudflare-one/.../validating-json): Cloudflare's
// signature, our team as issuer, this application as audience, not
// expired. Then the email must be in ADMIN_EMAILS. Anything missing or
// wrong, and the page stays shut, even if Access were switched off.
import { createRemoteJWKSet, jwtVerify, type JWTVerifyGetKey } from "jose";

import consoleJs from "../static/console.mjs";
import consoleCss from "../static/console.css";
import consoleHtml from "../static/console.html";
import reviewJs from "../static/review.mjs";

export interface Env {
  /** Comma-separated admin emails, a Worker secret. Unset: nobody gets in. */
  ADMIN_EMAILS?: string;
  /** The Zero Trust team address, e.g. https://team.cloudflareaccess.com. */
  ACCESS_TEAM_DOMAIN?: string;
  /** The Access application's audience (AUD) tag. */
  ACCESS_AUD?: string;
}

/** The admins in [list], lower-cased; empty when unset. */
export function admins(list: string | undefined): Set<string> {
  return new Set(
    (list ?? "")
      .split(",")
      .map((e) => e.trim().toLowerCase())
      .filter((e) => e.length > 0),
  );
}

/** Why the door refused, for the Worker's own log only. */
export type Refusal = "no-config" | "no-token" | "bad-token" | "no-email" | "no-admins" | "not-admin" | "no-route";

const SECURITY = {
  "cache-control": "no-store",
  "x-frame-options": "DENY",
  "referrer-policy": "no-referrer",
  "x-content-type-options": "nosniff",
};

/**
 * What the console may load and talk to: its own files, Google's Firebase
 * library and sign-in, Firestore, and the reviewAward Function. Nothing
 * else runs, even if text from an award were ever treated as markup.
 */
export const contentPolicy = [
  "default-src 'none'",
  "script-src 'self' https://www.gstatic.com https://apis.google.com",
  "style-src 'self'",
  // Pavilion photos on a reported listing, from the photos Worker.
  "img-src 'self' data: https://bnp-photos.quikfly-api.workers.dev",
  "connect-src 'self' https://firestore.googleapis.com https://identitytoolkit.googleapis.com https://securetoken.googleapis.com https://asia-south1-bnp-scorer.cloudfunctions.net",
  "frame-src https://bnp-scorer.firebaseapp.com https://accounts.google.com",
  "base-uri 'none'",
  "form-action 'none'",
  "frame-ancestors 'none'",
].join("; ");

/** The console's files by path, after the door. */
const files: Record<string, { body: string; type: string }> = {
  "/": { body: consoleHtml, type: "text/html; charset=utf-8" },
  "/console.css": { body: consoleCss, type: "text/css; charset=utf-8" },
  "/console.js": { body: consoleJs, type: "text/javascript; charset=utf-8" },
  "/review.js": { body: reviewJs, type: "text/javascript; charset=utf-8" },
};

/** Cloudflare's signing keys for a team, fetched once and kept. */
const keySets = new Map<string, JWTVerifyGetKey>();
export function teamKeys(team: string): JWTVerifyGetKey {
  let keys = keySets.get(team);
  if (!keys) {
    keys = createRemoteJWKSet(new URL(`${team}/cdn-cgi/access/certs`));
    keySets.set(team, keys);
  }
  return keys;
}

export interface Deps {
  /** The keys a token is checked against: Cloudflare's, or a test's. */
  keys: (team: string) => JWTVerifyGetKey;
  log: (entry: object) => void;
}

const defaults: Deps = { keys: teamKeys, log: (entry) => console.log(JSON.stringify(entry)) };

function refuse(reason: Refusal, log: Deps["log"]): Response {
  log({ message: "refused", reason });
  // The same answer whatever the reason, so it tells an outsider nothing.
  return new Response("Not found", { status: 404, headers: SECURITY });
}

/** The email Access signed for this request, or why there is none. */
async function signedEmail(
  request: Request,
  env: Env,
  deps: Deps,
): Promise<{ email: string } | { refusal: Refusal }> {
  const team = env.ACCESS_TEAM_DOMAIN?.trim().replace(/\/+$/, "");
  const aud = env.ACCESS_AUD?.trim();
  if (!team || !aud) return { refusal: "no-config" };
  const token = request.headers.get("cf-access-jwt-assertion");
  if (!token) return { refusal: "no-token" };
  try {
    const { payload } = await jwtVerify(token, deps.keys(team), {
      issuer: team,
      audience: aud,
      algorithms: ["RS256"],
    });
    const email = typeof payload.email === "string" ? payload.email.trim().toLowerCase() : "";
    return email ? { email } : { refusal: "no-email" };
  } catch {
    return { refusal: "bad-token" };
  }
}

export async function handle(request: Request, env: Env, deps: Deps = defaults): Promise<Response> {
  const signed = await signedEmail(request, env, deps);
  if ("refusal" in signed) return refuse(signed.refusal, deps.log);
  const email = signed.email;
  const allowed = admins(env.ADMIN_EMAILS);
  if (allowed.size === 0) return refuse("no-admins", deps.log);
  if (!allowed.has(email)) return refuse("not-admin", deps.log);
  const path = new URL(request.url).pathname;
  const file = request.method === "GET" ? files[path] : undefined;
  if (file) {
    return new Response(file.body, {
      headers: { ...SECURITY, "content-type": file.type, "content-security-policy": contentPolicy },
    });
  }
  if (request.method === "GET" && path === "/api/whoami") {
    return Response.json({ email }, { headers: SECURITY });
  }
  return refuse("no-route", deps.log);
}

export default {
  fetch: (request, env) => handle(request, env),
} satisfies ExportedHandler<Env>;
