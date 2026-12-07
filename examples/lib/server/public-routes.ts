// Convention for Rule 1 "deny by default" (SCS v1.2).
//
// Put this file at lib/server/public-routes.ts (Python: app/server/public_routes.py
// exporting PUBLIC_ROUTES as a frozenset of pathnames; underscore so it imports).
//
// A route handler is treated as public by Semgrep iff it imports PUBLIC_ROUTES
// or isPublicRoute from this module. Review still checks that every listed
// path belongs on the list. Auth wrappers: requireAuth / withAuth /
// getAuthContext from lib/server/auth.

export const PUBLIC_ROUTES = new Set<string>([
  "/api/health",
]);

export function isPublicRoute(pathname: string): boolean {
  return PUBLIC_ROUTES.has(pathname);
}
