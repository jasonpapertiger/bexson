-- Bexson Phase 1 schema
-- Household, people, memory (facts + sources + questions), chat, to-dos, AI usage/budget.
-- Every table has RLS on. Access is limited to the two parent accounts of the household.

create extension if not exists vector with schema extensions;

-- ───────────────────────── Household and people ─────────────────────────

create table public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  timezone text not null default 'America/New_York',
  created_at timestamptz not null default now()
);

-- Only these Apple ID emails may create an account (enforced by the auth hook below).
create table public.allowed_parents (
  email text primary key check (email = lower(email)),
  household_id uuid not null references public.households(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table public.people (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  kind text not null check (kind in ('parent','child')),
  display_name text not null,
  email text check (email is null or email = lower(email)),
  auth_user_id uuid unique references auth.users(id) on delete set null,
  birthdate date,
  likes text[] not null default '{}',
  dislikes text[] not null default '{}',
  notes text not null default '',
  avatar_path text,
  color_key smallint not null default 0,
  sort smallint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint parents_have_email check (kind = 'child' or email is not null)
);
create index people_household_idx on public.people(household_id);

-- ───────────────────────── Access helpers ─────────────────────────

-- The household of the signed-in parent (null for anyone else).
create or replace function public.current_household_id()
returns uuid
language sql stable security definer
set search_path = ''
as $$
  select p.household_id
  from public.people p
  where p.auth_user_id = auth.uid() and p.kind = 'parent'
  limit 1
$$;

create or replace function public.is_household_parent(hid uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.people p
    where p.auth_user_id = auth.uid() and p.kind = 'parent' and p.household_id = hid
  )
$$;

-- Shared rows are visible to both parents; private rows only to their owner.
create or replace function public.can_see(hid uuid, vis text, owner uuid)
returns boolean
language sql stable
set search_path = ''
as $$
  select public.is_household_parent(hid) and (vis = 'shared' or owner = auth.uid())
$$;

revoke execute on function public.current_household_id() from anon;
revoke execute on function public.is_household_parent(uuid) from anon;
revoke execute on function public.can_see(uuid, text, uuid) from anon;

-- ───────────────────────── Memory ─────────────────────────

create table public.memory_sources (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  kind text not null check (kind in ('chat','typed','dictated','photo','pdf','link','share_text','calendar')),
  storage_path text,
  url text,
  excerpt text not null default '',
  title text,
  added_by uuid not null default auth.uid() references auth.users(id),
  visibility text not null default 'shared' check (visibility in ('shared','private')),
  owner_id uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now()
);
create index memory_sources_household_idx on public.memory_sources(household_id);

create table public.memory_facts (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  root_id uuid,                        -- groups every version of the same fact
  supersedes_id uuid references public.memory_facts(id),
  statement text not null,
  status text not null default 'current' check (status in ('current','pending','superseded','deleted')),
  visibility text not null default 'shared' check (visibility in ('shared','private')),
  owner_id uuid not null default auth.uid() references auth.users(id),
  added_by uuid not null default auth.uid() references auth.users(id),
  source_id uuid references public.memory_sources(id) on delete set null,
  sensitive boolean not null default false,
  confidence real not null default 1.0,
  fact_date date,
  valid_from date,
  valid_until date,
  embedding extensions.vector(384),
  search tsvector generated always as (to_tsvector('english', statement)) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index memory_facts_household_status_idx on public.memory_facts(household_id, status);
create index memory_facts_root_idx on public.memory_facts(root_id);
create index memory_facts_search_idx on public.memory_facts using gin(search);
create index memory_facts_embedding_idx on public.memory_facts using hnsw (embedding extensions.vector_cosine_ops);

create or replace function public.memory_facts_set_root()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.root_id is null then new.root_id := new.id; end if;
  return new;
end $$;
create trigger memory_facts_root before insert on public.memory_facts
  for each row execute function public.memory_facts_set_root();

create table public.memory_fact_people (
  fact_id uuid not null references public.memory_facts(id) on delete cascade,
  person_id uuid not null references public.people(id) on delete cascade,
  primary key (fact_id, person_id)
);
create index memory_fact_people_person_idx on public.memory_fact_people(person_id);

create table public.memory_topics (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null,
  unique (household_id, name)
);

create table public.memory_fact_topics (
  fact_id uuid not null references public.memory_facts(id) on delete cascade,
  topic_id uuid not null references public.memory_topics(id) on delete cascade,
  primary key (fact_id, topic_id)
);
create index memory_fact_topics_topic_idx on public.memory_fact_topics(topic_id);

-- Questions Bexson asks: conflicts, sensitive confirmations, uncertain facts, weekly review.
create table public.memory_questions (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  kind text not null check (kind in ('conflict','sensitive_confirm','uncertain','weekly_review')),
  status text not null default 'open' check (status in ('open','resolved','dismissed')),
  prompt text not null,
  options jsonb not null default '[]',
  fact_ids uuid[] not null default '{}',
  payload jsonb not null default '{}',
  resolution jsonb,
  visibility text not null default 'shared' check (visibility in ('shared','private')),
  owner_id uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index memory_questions_open_idx on public.memory_questions(household_id, status);

-- ───────────────────────── Chat ─────────────────────────

create table public.chat_threads (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  owner_id uuid not null default auth.uid() references auth.users(id),
  title text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index chat_threads_owner_idx on public.chat_threads(owner_id, updated_at desc);

create table public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.chat_threads(id) on delete cascade,
  role text not null check (role in ('user','assistant')),
  text text not null default '',
  citations jsonb not null default '[]',   -- [{n, fact_id|source_id, label, date}]
  cards jsonb not null default '[]',       -- inline items created: [{type:'todo', id}, ...]
  memory_updates jsonb not null default '[]', -- [{fact_id, statement}]
  model text,
  created_at timestamptz not null default now()
);
create index chat_messages_thread_idx on public.chat_messages(thread_id, created_at);

-- ───────────────────────── To-dos ─────────────────────────

create table public.todo_lists (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null,
  color text not null default '#5CBFA6',
  shape text not null default 'circle',
  visibility text not null default 'shared' check (visibility in ('shared','private')),
  owner_id uuid not null default auth.uid() references auth.users(id),
  sort integer not null default 0,
  created_at timestamptz not null default now()
);

create table public.todos (
  id uuid primary key default gen_random_uuid(),
  list_id uuid not null references public.todo_lists(id) on delete cascade,
  household_id uuid not null references public.households(id) on delete cascade,
  title text not null,
  notes text not null default '',
  due_date date,
  remind_at timestamptz,
  assignee_id uuid references public.people(id) on delete set null,
  about_ids uuid[] not null default '{}',
  done_at timestamptz,
  done_by uuid references auth.users(id),
  created_by uuid not null default auth.uid() references auth.users(id),
  sort integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index todos_list_idx on public.todos(list_id, done_at, sort);
create index todos_due_idx on public.todos(household_id, due_date) where done_at is null;

-- ───────────────────────── AI usage and budget ─────────────────────────

create table public.ai_usage (
  id bigint generated always as identity primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid references auth.users(id),
  route text not null,
  model text not null,
  input_tokens integer not null default 0,
  output_tokens integer not null default 0,
  cache_read_tokens integer not null default 0,
  cache_write_tokens integer not null default 0,
  cost_usd numeric(10,6) not null default 0,
  created_at timestamptz not null default now()
);
create index ai_usage_household_month_idx on public.ai_usage(household_id, created_at);

create table public.ai_budget (
  household_id uuid primary key references public.households(id) on delete cascade,
  monthly_limit_usd numeric(8,2) not null default 30,
  warn_ratio numeric(3,2) not null default 0.80
);

-- ───────────────────────── updated_at triggers ─────────────────────────

create or replace function public.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;

create trigger people_touch before update on public.people for each row execute function public.touch_updated_at();
create trigger memory_facts_touch before update on public.memory_facts for each row execute function public.touch_updated_at();
create trigger chat_threads_touch before update on public.chat_threads for each row execute function public.touch_updated_at();
create trigger todos_touch before update on public.todos for each row execute function public.touch_updated_at();

-- ───────────────────────── Row-level security ─────────────────────────

alter table public.households enable row level security;
alter table public.allowed_parents enable row level security;
alter table public.people enable row level security;
alter table public.memory_sources enable row level security;
alter table public.memory_facts enable row level security;
alter table public.memory_fact_people enable row level security;
alter table public.memory_topics enable row level security;
alter table public.memory_fact_topics enable row level security;
alter table public.memory_questions enable row level security;
alter table public.chat_threads enable row level security;
alter table public.chat_messages enable row level security;
alter table public.todo_lists enable row level security;
alter table public.todos enable row level security;
alter table public.ai_usage enable row level security;
alter table public.ai_budget enable row level security;

-- households: parents read their own
create policy households_read on public.households for select to authenticated
  using (public.is_household_parent(id));

-- allowed_parents: no client access at all (service role / auth hook only)

-- people: both parents read and edit all family profiles; no client inserts/deletes in Phase 1
create policy people_read on public.people for select to authenticated
  using (public.is_household_parent(household_id));
create policy people_update on public.people for update to authenticated
  using (public.is_household_parent(household_id))
  with check (public.is_household_parent(household_id));

-- memory_sources / memory_facts / memory_questions: shared or own-private
create policy sources_read on public.memory_sources for select to authenticated
  using (public.can_see(household_id, visibility, owner_id));
create policy sources_write on public.memory_sources for insert to authenticated
  with check (public.is_household_parent(household_id) and owner_id = auth.uid());
create policy sources_update on public.memory_sources for update to authenticated
  using (public.can_see(household_id, visibility, owner_id))
  with check (public.is_household_parent(household_id) and (visibility = 'shared' or owner_id = auth.uid()));
create policy sources_delete on public.memory_sources for delete to authenticated
  using (public.can_see(household_id, visibility, owner_id));

create policy facts_read on public.memory_facts for select to authenticated
  using (public.can_see(household_id, visibility, owner_id));
create policy facts_insert on public.memory_facts for insert to authenticated
  with check (public.is_household_parent(household_id) and owner_id = auth.uid());
create policy facts_update on public.memory_facts for update to authenticated
  using (public.can_see(household_id, visibility, owner_id))
  with check (public.is_household_parent(household_id) and (visibility = 'shared' or owner_id = auth.uid()));
create policy facts_delete on public.memory_facts for delete to authenticated
  using (public.can_see(household_id, visibility, owner_id));

create policy fact_people_all on public.memory_fact_people for all to authenticated
  using (exists (select 1 from public.memory_facts f where f.id = fact_id and public.can_see(f.household_id, f.visibility, f.owner_id)))
  with check (exists (select 1 from public.memory_facts f where f.id = fact_id and public.can_see(f.household_id, f.visibility, f.owner_id)));

create policy topics_all on public.memory_topics for all to authenticated
  using (public.is_household_parent(household_id))
  with check (public.is_household_parent(household_id));

create policy fact_topics_all on public.memory_fact_topics for all to authenticated
  using (exists (select 1 from public.memory_facts f where f.id = fact_id and public.can_see(f.household_id, f.visibility, f.owner_id)))
  with check (exists (select 1 from public.memory_facts f where f.id = fact_id and public.can_see(f.household_id, f.visibility, f.owner_id)));

create policy questions_read on public.memory_questions for select to authenticated
  using (public.can_see(household_id, visibility, owner_id));
create policy questions_insert on public.memory_questions for insert to authenticated
  with check (public.is_household_parent(household_id) and owner_id = auth.uid());
create policy questions_update on public.memory_questions for update to authenticated
  using (public.can_see(household_id, visibility, owner_id))
  with check (public.is_household_parent(household_id));

-- chat: private to the parent who started the thread
create policy threads_own on public.chat_threads for all to authenticated
  using (owner_id = auth.uid() and public.is_household_parent(household_id))
  with check (owner_id = auth.uid() and public.is_household_parent(household_id));
create policy messages_own on public.chat_messages for all to authenticated
  using (exists (select 1 from public.chat_threads t where t.id = thread_id and t.owner_id = auth.uid()))
  with check (exists (select 1 from public.chat_threads t where t.id = thread_id and t.owner_id = auth.uid()));

-- to-dos
create policy lists_read on public.todo_lists for select to authenticated
  using (public.can_see(household_id, visibility, owner_id));
create policy lists_insert on public.todo_lists for insert to authenticated
  with check (public.is_household_parent(household_id) and owner_id = auth.uid());
create policy lists_update on public.todo_lists for update to authenticated
  using (public.can_see(household_id, visibility, owner_id))
  with check (public.is_household_parent(household_id));
create policy lists_delete on public.todo_lists for delete to authenticated
  using (public.can_see(household_id, visibility, owner_id));

create policy todos_all on public.todos for all to authenticated
  using (exists (select 1 from public.todo_lists l where l.id = list_id and public.can_see(l.household_id, l.visibility, l.owner_id)))
  with check (exists (select 1 from public.todo_lists l where l.id = list_id and l.household_id = household_id and public.can_see(l.household_id, l.visibility, l.owner_id)));

-- AI usage: parents can read their household's spend; writes only via service role
create policy usage_read on public.ai_usage for select to authenticated
  using (public.is_household_parent(household_id));
create policy budget_read on public.ai_budget for select to authenticated
  using (public.is_household_parent(household_id));
create policy budget_update on public.ai_budget for update to authenticated
  using (public.is_household_parent(household_id))
  with check (public.is_household_parent(household_id));

-- ───────────────────────── Hybrid memory search ─────────────────────────
-- Runs as the caller, so RLS hides the other parent's private facts.
create or replace function public.match_facts(
  query_embedding extensions.vector(384),
  query_text text,
  match_count integer default 12,
  person_filter uuid[] default null
)
returns table (id uuid, statement text, visibility text, added_by uuid, source_id uuid, created_at timestamptz, fact_date date, score real)
language sql stable security invoker
set search_path = ''
as $$
  with candidates as (
    select f.*
    from public.memory_facts f
    where f.status = 'current'
      and (person_filter is null or exists (
        select 1 from public.memory_fact_people fp where fp.fact_id = f.id and fp.person_id = any(person_filter)))
  ),
  by_vector as (
    select id, row_number() over (order by embedding operator(extensions.<=>) query_embedding) as r
    from candidates where embedding is not null
    order by embedding operator(extensions.<=>) query_embedding limit 50
  ),
  by_text as (
    select id, row_number() over (order by ts_rank(search, websearch_to_tsquery('english', query_text)) desc) as r
    from candidates where search @@ websearch_to_tsquery('english', query_text)
    limit 50
  ),
  fused as (
    select coalesce(v.id, t.id) as id,
           (coalesce(1.0 / (60 + v.r), 0) + coalesce(1.0 / (60 + t.r), 0))::real as score
    from by_vector v full outer join by_text t on v.id = t.id
  )
  select c.id, c.statement, c.visibility, c.added_by, c.source_id, c.created_at, c.fact_date, fu.score
  from fused fu join candidates c on c.id = fu.id
  order by fu.score desc
  limit match_count
$$;

-- ───────────────────────── Sign-in allowlist ─────────────────────────

-- Before-user-created auth hook: reject anyone not on the allowlist.
-- Enable in Dashboard → Authentication → Hooks → "Before User Created" → public.hook_before_user_created
create or replace function public.hook_before_user_created(event jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  em text := lower(coalesce(event->'user'->>'email', ''));
begin
  if em <> '' and exists (select 1 from public.allowed_parents a where a.email = em) then
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('error', jsonb_build_object(
    'http_code', 403,
    'message', 'This app is private to one family.'));
end $$;

grant usage on schema public to supabase_auth_admin;
grant execute on function public.hook_before_user_created(jsonb) to supabase_auth_admin;
revoke execute on function public.hook_before_user_created(jsonb) from authenticated, anon, public;
grant select on public.allowed_parents to supabase_auth_admin;

-- When an allowed parent signs up, link them to their people row.
create or replace function public.link_parent_on_signup()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.people
     set auth_user_id = new.id
   where kind = 'parent' and email = lower(new.email) and auth_user_id is null;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.link_parent_on_signup();

-- ───────────────────────── Storage ─────────────────────────

insert into storage.buckets (id, name, public, file_size_limit)
values ('avatars', 'avatars', false, 5242880),
       ('memory-files', 'memory-files', false, 26214400)
on conflict (id) do nothing;

-- Paths are "<household_id>/<...>". Parents may read/write their household's folder.
create policy avatars_rw on storage.objects for all to authenticated
  using (bucket_id = 'avatars' and public.is_household_parent(((storage.foldername(name))[1])::uuid))
  with check (bucket_id = 'avatars' and public.is_household_parent(((storage.foldername(name))[1])::uuid));

-- Memory files: "<household_id>/<owner_uid>/<file>"; readable when the owning source is visible.
create policy memory_files_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'memory-files'
    and public.is_household_parent(((storage.foldername(name))[1])::uuid)
    and (storage.foldername(name))[2] = auth.uid()::text);
create policy memory_files_read on storage.objects for select to authenticated
  using (bucket_id = 'memory-files' and exists (
    select 1 from public.memory_sources s
    where s.storage_path = name and public.can_see(s.household_id, s.visibility, s.owner_id)));
create policy memory_files_delete on storage.objects for delete to authenticated
  using (bucket_id = 'memory-files' and (storage.foldername(name))[2] = auth.uid()::text);
