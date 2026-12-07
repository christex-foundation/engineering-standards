// Fixtures for `semgrep --test` against semgrep.yml (SCS v1.2).
// Positive lines are marked ruleid; negatives are marked ok.

import type { NextRequest } from "next/server";
import { z } from "zod";

// ---------------------------------------------------------------------------
// Rule 1 — no db client in route handlers
// ---------------------------------------------------------------------------

// ruleid: christex.scs.rule1.no-db-in-routes
import { db } from "@/lib/db";

// ok: christex.scs.rule1.no-db-in-routes
import { deleteImage } from "@/lib/server/data/images";

// ---------------------------------------------------------------------------
// Rule 1 — deny by default
// ---------------------------------------------------------------------------

// ruleid: christex.scs.rule1.deny-by-default
export async function GET(_req: NextRequest) {
  return Response.json({ ok: true });
}

export async function DELETE(req: NextRequest) {
  // ok: christex.scs.rule1.deny-by-default
  const ctx = await requireAuth(req);
  return Response.json({ userId: ctx.userId });
}

// ruleid: christex.scs.rule1.deny-by-default-const-handler
export const POST = async (_req: NextRequest) => {
  return Response.json({ ok: true });
};

export const PATCH = async (req: NextRequest) => {
  // ok: christex.scs.rule1.deny-by-default-const-handler
  const ctx = await requireAuth(req);
  return Response.json({ userId: ctx.userId });
};

// ---------------------------------------------------------------------------
// Rule 2 — non-literal fetch outside safe-fetch
// ---------------------------------------------------------------------------

export async function proxyBad(url: string) {
  // ruleid: christex.scs.rule2.fetch-non-literal
  const r = await fetch(url);
  return new Response(r.body);
}

export async function proxyLiteral() {
  // ok: christex.scs.rule2.fetch-non-literal
  const r = await fetch("https://api.example.com/health");
  return new Response(r.body);
}

export async function proxySafe(url: string) {
  // ok: christex.scs.rule2.fetch-non-literal
  const r = await safeFetch(url, { allowHosts: ["cdn.example.com"], maxBytes: 5_000_000 });
  return new Response(r.bytes);
}

export async function copyUpstreamType(url: string) {
  const r = await safeFetch(url, { allowHosts: ["cdn.example.com"], maxBytes: 1000 });
  // ruleid: christex.scs.rule2.copy-upstream-content-type
  return new Response(r.bytes, { headers: { "Content-Type": r.headers.get("content-type") } });
}

export async function setSniffedType(bytes: Uint8Array, type: string) {
  // ok: christex.scs.rule2.copy-upstream-content-type
  return new Response(bytes, {
    headers: { "Content-Type": type, "X-Content-Type-Options": "nosniff" },
  });
}

// ---------------------------------------------------------------------------
// Rule 3 — CSP + CORS
// ---------------------------------------------------------------------------

export function badCsp() {
  // ruleid: christex.scs.rule3.script-src-unsafe
  return "script-src 'self' 'unsafe-inline' 'unsafe-eval'";
}

export function goodCsp(nonce: string) {
  // ok: christex.scs.rule3.script-src-unsafe
  return `script-src 'self' 'nonce-${nonce}' 'strict-dynamic'`;
}

export function styleUnsafeIsAllowed() {
  // ok: christex.scs.rule3.script-src-unsafe
  return "style-src 'self' 'unsafe-inline'";
}

export function reflectOrigin(req: NextRequest, headers: Headers) {
  // ruleid: christex.scs.rule3.cors-reflect-origin
  headers.set("Access-Control-Allow-Origin", req.headers.get("origin"));
}

export function listedOrigin(headers: Headers) {
  // ok: christex.scs.rule3.cors-reflect-origin
  headers.set("Access-Control-Allow-Origin", "https://app.example.com");
}

export function wildcardWithCredentials(headers: Headers) {
  headers.set("Access-Control-Allow-Origin", "*");
  // ruleid: christex.scs.rule3.cors-wildcard-credentials
  headers.set("Access-Control-Allow-Credentials", "true");
}

export function closedCors(headers: Headers) {
  headers.set("Access-Control-Allow-Origin", "https://app.example.com");
  // ok: christex.scs.rule3.cors-wildcard-credentials
  headers.set("Access-Control-Allow-Credentials", "true");
}

// ---------------------------------------------------------------------------
// Rule 4 — secrets in URLs, loggers, client
// ---------------------------------------------------------------------------

const env = { VENDOR_API_KEY: "placeholder", VENDOR_HOST: "api.vendor.test" };
const VENDOR_BASE = "https://api.vendor.test";

export async function secretInQuery() {
  // ruleid: christex.scs.rule4.secret-in-url
  const leaked = `${VENDOR_BASE}/v1/lookup?key=${env.VENDOR_API_KEY}`;
  return leaked;
}

export async function secretInHeader() {
  // ok: christex.scs.rule4.secret-in-url
  return fetch(`${VENDOR_BASE}/v1/lookup`, {
    headers: { Authorization: `Bearer ${env.VENDOR_API_KEY}` },
  });
}

// ruleid: christex.scs.rule4.logger-not-from-helper
import pino from "pino";

// ok: christex.scs.rule4.logger-not-from-helper
import { logger } from "@/lib/server/log";

void pino;
void logger;

("use client");
export function ClientLeak() {
  // ruleid: christex.scs.rule4.secret-in-client
  const k = process.env.VENDOR_API_KEY;
  return k;
}

export function ClientPublic() {
  // ok: christex.scs.rule4.secret-in-client
  const k = process.env.NEXT_PUBLIC_APP_URL;
  return k;
}

// ---------------------------------------------------------------------------
// Rule 5 — vendor SDK only in lib/server/vendors/
// ---------------------------------------------------------------------------

// ruleid: christex.scs.rule5.vendor-sdk-outside-wrapper
import Stripe from "stripe";

// ok: christex.scs.rule5.vendor-sdk-outside-wrapper
import { geocode } from "@/lib/server/vendors/geocode";

void Stripe;
void geocode;

// ---------------------------------------------------------------------------
// Rule 6 — schema validation
// ---------------------------------------------------------------------------

export async function rawDestructure(req: NextRequest) {
  // ruleid: christex.scs.rule6.raw-json-destructure
  const { submissionId, imageId } = await req.json();
  return { submissionId, imageId };
}

export async function parsedBody(req: NextRequest) {
  const Body = z.object({ submissionId: z.string().uuid() }).strict();
  // ok: christex.scs.rule6.raw-json-destructure
  const parsed = Body.safeParse(await req.json());
  return parsed;
}

export async function rawAssigned(req: NextRequest) {
  // ruleid: christex.scs.rule6.raw-json-unparsed
  const body = await req.json();
  return body;
}

export async function assignedThenParsedInline(req: NextRequest) {
  const Body = z.object({ submissionId: z.string().uuid() }).strict();
  // ok: christex.scs.rule6.raw-json-unparsed
  return Body.safeParse(await req.json());
}

export async function assignedThenParsed(req: NextRequest) {
  const Body = z.object({ submissionId: z.string().uuid() }).strict();
  // ok: christex.scs.rule6.raw-json-unparsed
  const body = await req.json();
  return Body.safeParse(body);
}

export async function assignedThenParse(req: NextRequest) {
  const Body = z.object({ submissionId: z.string().uuid() }).strict();
  // ok: christex.scs.rule6.raw-json-unparsed
  const body = await req.json();
  return Body.parse(body);
}

export async function rawQuery(req: NextRequest) {
  // ruleid: christex.scs.rule6.raw-search-params
  const id = req.nextUrl.searchParams.get("id");
  return id;
}

export async function parsedQueryInline(req: NextRequest) {
  const Query = z.object({ id: z.string().uuid() }).strict();
  // ok: christex.scs.rule6.raw-search-params
  return Query.safeParse({ id: req.nextUrl.searchParams.get("id") });
}

export async function assignedThenParsedQuery(req: NextRequest) {
  const Query = z.object({ id: z.string().uuid() }).strict();
  // ok: christex.scs.rule6.raw-search-params
  const id = req.nextUrl.searchParams.get("id");
  return Query.safeParse({ id });
}

// Stubs so the fixtures type-check in a vacuum.
declare function requireAuth(req: NextRequest): Promise<{ userId: string }>;
declare function safeFetch(
  url: string,
  opts: { allowHosts: string[]; maxBytes: number },
): Promise<{ bytes: Uint8Array; headers: { get(n: string): string | null } }>;
