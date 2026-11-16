
- Shared settings/lookup tables are read via `public.is_staff(auth.uid())` (admin, or active user with a security profile) and site child records via `public.can_view_site(auth.uid(), site_id)`, never `USING (true)` — self-signups or unprovisioned accounts must not read company data.
