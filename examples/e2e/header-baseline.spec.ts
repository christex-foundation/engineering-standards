// Rule 3 header baseline + CORS. Copy into the consuming app's Playwright
// (or equivalent) suite. The shared reusable workflow cannot run this: it
// needs the app serving. Gate the app's own test job on it.
import { test, expect } from "@playwright/test";

const APP = process.env.E2E_BASE_URL ?? "http://127.0.0.1:3000";
const LISTED_ORIGIN = process.env.E2E_LISTED_ORIGIN ?? "https://app.example.com";
const UNLISTED_ORIGIN = "https://evil.example";

test("sends the Rule 3 header baseline", async ({ request }) => {
  const res = await request.get(APP);
  const csp = res.headers()["content-security-policy"] ?? "";
  expect(csp).toMatch(/script-src/i);
  expect(csp).not.toMatch(/script-src[^;]*unsafe-inline/i);
  expect(csp).not.toMatch(/script-src[^;]*unsafe-eval/i);
  expect(res.headers()["x-content-type-options"]).toBe("nosniff");
  expect(res.headers()["referrer-policy"]).toBe("strict-origin-when-cross-origin");
  expect(res.headers()["permissions-policy"]).toBeTruthy();
  const hsts = res.headers()["strict-transport-security"] ?? "";
  // max-age of at least one year. Skip on http localhost.
  if (APP.startsWith("https://")) {
    const age = Number((/max-age=(\d+)/.exec(hsts) || [])[1] || 0);
    expect(age).toBeGreaterThanOrEqual(31536000);
  }
});

test("CORS allows a listed origin and refuses an unlisted origin", async ({ request }) => {
  const allowed = await request.get(APP, { headers: { Origin: LISTED_ORIGIN } });
  expect(allowed.headers()["access-control-allow-origin"]).toBe(LISTED_ORIGIN);

  const denied = await request.get(APP, { headers: { Origin: UNLISTED_ORIGIN } });
  const acao = denied.headers()["access-control-allow-origin"];
  expect(acao === undefined || acao === "" || acao !== UNLISTED_ORIGIN).toBeTruthy();
  expect(acao).not.toBe("*");
});
