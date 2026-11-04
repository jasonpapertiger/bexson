-- Move access helpers out of the API-exposed schema so they can't be called via /rest/v1/rpc.
create schema if not exists private;
grant usage on schema private to authenticated;

alter function public.current_household_id() set schema private;
alter function public.is_household_parent(uuid) set schema private;

create or replace function public.can_see(hid uuid, vis text, owner uuid)
returns boolean
language sql stable
set search_path = ''
as $$
  select private.is_household_parent(hid) and (vis = 'shared' or owner = auth.uid())
$$;
alter function public.can_see(uuid, text, uuid) set schema private;

revoke all on function private.current_household_id() from public, anon;
revoke all on function private.is_household_parent(uuid) from public, anon;
revoke all on function private.can_see(uuid, text, uuid) from public, anon;
grant execute on function private.current_household_id() to authenticated;
grant execute on function private.is_household_parent(uuid) to authenticated;
grant execute on function private.can_see(uuid, text, uuid) to authenticated;

-- Trigger-only function: nobody should call it directly.
revoke all on function public.link_parent_on_signup() from public, anon, authenticated;

-- allowed_parents is intentionally closed to clients; make that explicit.
create policy allowed_parents_none on public.allowed_parents for select to authenticated using (false);
