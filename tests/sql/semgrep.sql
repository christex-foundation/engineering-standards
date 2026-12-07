-- Fixtures for `semgrep --test tests/sql` (SCS v1.2 Rule 7).
-- Keep this directory's rule in sync with christex.scs.rule7.definer-search-path
-- in the repo-root semgrep.yml.
-- Annotations use // because semgrep --test does not treat SQL -- comments
-- as ruleid markers.

CREATE FUNCTION set_consent(p_user uuid, p_granted boolean) RETURNS void
// ruleid: christex.scs.rule7.definer-search-path
LANGUAGE sql SECURITY DEFINER SET search_path = public
AS $$ UPDATE consents SET granted = p_granted WHERE user_id = p_user $$;

CREATE FUNCTION app.set_consent(p_user uuid, p_granted boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
// ok: christex.scs.rule7.definer-search-path
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  UPDATE app.consents SET granted = p_granted WHERE user_id = p_user;
END $$;

CREATE FUNCTION app.no_path(p_user uuid) RETURNS void
// ruleid: christex.scs.rule7.definer-search-path
LANGUAGE sql SECURITY DEFINER
AS $$ SELECT 1 $$;
