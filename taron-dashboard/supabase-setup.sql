-- =====================================================================
--  TEAM HUB v2 — Supabase database setup
--  Paste this WHOLE file into Supabase → SQL Editor → New query → Run.
--  It is safe to run more than once.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------- TABLES ----------------------------------------------------

create table if not exists public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  email      text not null,
  name       text not null default '',
  role       text not null default 'developer' check (role in ('owner','developer','intern')),
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

-- People the owner has invited. A sign-up is only allowed for an invited email
-- (except the very first account, which becomes the owner).
create table if not exists public.invites (
  email      text primary key,
  name       text not null default '',
  role       text not null default 'developer' check (role in ('owner','developer','intern')),
  created_at timestamptz not null default now()
);

create table if not exists public.clients (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  company    text default '',
  email      text default '',
  phone      text default '',
  notes      text default '',
  created_at timestamptz not null default now()
);

create table if not exists public.deals (
  id         uuid primary key default gen_random_uuid(),
  title      text not null,
  client_id  uuid references public.clients(id) on delete set null,
  value      text default '',
  stage      text not null default 'lead' check (stage in ('lead','contacted','proposal','won','lost')),
  expected   text default '',
  note       text default '',
  created_at timestamptz not null default now()
);

create table if not exists public.projects (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  status      text not null default 'Active',
  client_id   uuid references public.clients(id) on delete set null,
  description text default '',
  github_repo text default '',          -- e.g. "my-org/my-repo"
  due_date    date,
  created_at  timestamptz not null default now()
);

-- Money stays in its own table so only the owner can ever read it.
create table if not exists public.project_finance (
  project_id uuid primary key references public.projects(id) on delete cascade,
  cost       text default '',
  notes      text default ''
);

-- Per-project roles: the same person can be lead on one project and member on another.
create table if not exists public.project_members (
  project_id uuid not null references public.projects(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  role       text not null default 'member' check (role in ('lead','member','viewer')),
  added_at   timestamptz not null default now(),
  primary key (project_id, user_id)
);

create table if not exists public.tasks (
  id          uuid primary key default gen_random_uuid(),
  project_id  uuid not null references public.projects(id) on delete cascade,
  title       text not null,
  description text default '',
  assignee    uuid references public.profiles(id) on delete set null,
  status      text not null default 'todo' check (status in ('todo','progress','done')),
  priority    text not null default 'normal' check (priority in ('low','normal','high')),
  due_date    date,
  created_by  uuid default auth.uid(),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.files (
  id         uuid primary key default gen_random_uuid(),
  project_id uuid references public.projects(id) on delete cascade,  -- null = personal file
  owner_id   uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  name       text not null,
  size       bigint not null default 0,
  mime       text default '',
  path       text not null unique,      -- location inside the "files" storage bucket
  created_at timestamptz not null default now()
);

create table if not exists public.meetings (
  id         uuid primary key default gen_random_uuid(),
  title      text not null,
  starts_at  timestamptz not null,
  who        text default '',
  link       text default '',
  project_id uuid references public.projects(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.attendance (
  id      bigserial primary key,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  kind    text not null check (kind in ('in','out')),
  at      timestamptz not null default now()
);

create table if not exists public.activity (
  id      bigserial primary key,
  user_id uuid default auth.uid() references public.profiles(id) on delete set null,
  action  text not null,
  at      timestamptz not null default now()
);

-- Each person's own connected tools (GitHub token, Claude key, ChatGPT key).
-- Only that person can read their row — not even the owner.
create table if not exists public.user_integrations (
  user_id    uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  provider   text not null check (provider in ('github','claude','chatgpt')),
  token      text not null,
  settings   jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, provider)
);

create index if not exists tasks_project_idx on public.tasks(project_id);
create index if not exists tasks_assignee_idx on public.tasks(assignee);
create index if not exists files_project_idx on public.files(project_id);
create index if not exists files_owner_idx on public.files(owner_id);
create index if not exists members_user_idx on public.project_members(user_id);
create index if not exists attendance_user_idx on public.attendance(user_id, at desc);
create index if not exists activity_at_idx on public.activity(at desc);

-- ---------- HELPER FUNCTIONS (used by the security rules) -------------

create or replace function public.is_active() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and active);
$$;

create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'owner' and active);
$$;

create or replace function public.project_role(pid uuid) returns text
language sql stable security definer set search_path = public as $$
  select pm.role from project_members pm
  join profiles p on p.id = pm.user_id
  where pm.project_id = pid and pm.user_id = auth.uid() and p.active;
$$;

create or replace function public.can_view_project(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_owner() or project_role(pid) is not null;
$$;

create or replace function public.can_contribute(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_owner() or coalesce(project_role(pid) in ('lead','member'), false);
$$;

create or replace function public.can_manage_project(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_owner() or coalesce(project_role(pid) = 'lead', false);
$$;

create or replace function public.try_uuid(t text) returns uuid
language plpgsql immutable as $$
begin return t::uuid; exception when others then return null; end;
$$;

-- Storage paths:  u/<user-id>/<file>              personal file
--                 p/<project-id>/<user-id>/<file>  project file
create or replace function public.storage_can_read(obj text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare parts text[] := string_to_array(obj, '/');
begin
  if not is_active() then return false; end if;
  if parts[1] = 'u' then return parts[2] = auth.uid()::text or is_owner(); end if;
  if parts[1] = 'p' then return can_view_project(try_uuid(parts[2])); end if;
  return false;
end; $$;

create or replace function public.storage_can_write(obj text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare parts text[] := string_to_array(obj, '/');
begin
  if not is_active() then return false; end if;
  if parts[1] = 'u' then return parts[2] = auth.uid()::text; end if;
  if parts[1] = 'p' then return parts[3] = auth.uid()::text and can_contribute(try_uuid(parts[2])); end if;
  return false;
end; $$;

create or replace function public.storage_can_delete(obj text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare parts text[] := string_to_array(obj, '/');
begin
  if not is_active() then return false; end if;
  if parts[1] = 'u' then return parts[2] = auth.uid()::text or is_owner(); end if;
  if parts[1] = 'p' then return parts[3] = auth.uid()::text or can_manage_project(try_uuid(parts[2])); end if;
  return false;
end; $$;

-- Non-owners see only the name and expected month of upcoming deals.
create or replace function public.upcoming_public()
returns table (title text, expected text)
language sql stable security definer set search_path = public as $$
  select d.title, d.expected from deals d
  where is_active() and d.stage not in ('won','lost')
  order by d.created_at desc;
$$;

-- Lets the login page know whether the owner account exists yet.
create or replace function public.setup_done() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles);
$$;
grant execute on function public.setup_done() to anon, authenticated;

-- Current clock-in status of everyone (owner only).
create or replace function public.attendance_now()
returns table (user_id uuid, kind text, at timestamptz)
language sql stable security definer set search_path = public as $$
  select distinct on (a.user_id) a.user_id, a.kind, a.at
  from attendance a where is_owner()
  order by a.user_id, a.at desc;
$$;

-- ---------- NEW SIGN-UP → PROFILE ------------------------------------

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare inv invites%rowtype;
begin
  if not exists (select 1 from profiles) then
    insert into profiles (id, email, name, role)
    values (new.id, lower(new.email), coalesce(nullif(new.raw_user_meta_data->>'name',''), 'Owner'), 'owner');
    return new;
  end if;
  select * into inv from invites where email = lower(new.email);
  if not found then
    raise exception 'Sign-ups are invite-only. Ask the owner to invite %.', new.email;
  end if;
  insert into profiles (id, email, name, role)
  values (new.id, lower(new.email), coalesce(nullif(inv.name,''), new.raw_user_meta_data->>'name', ''), inv.role);
  delete from invites where email = inv.email;
  return new;
end; $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Only the owner may change someone's role or active flag; nobody may disable themselves.
create or replace function public.guard_profile() returns trigger
language plpgsql set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;  -- SQL editor / service role
  if new.email <> old.email then raise exception 'Email cannot be changed here.'; end if;
  if (new.role <> old.role or new.active <> old.active) and not is_owner() then
    raise exception 'Only the owner can change roles.';
  end if;
  if new.id = auth.uid() and (new.active = false or new.role <> old.role) then
    raise exception 'You cannot change your own role or disable yourself.';
  end if;
  return new;
end; $$;

drop trigger if exists guard_profile on public.profiles;
create trigger guard_profile before update on public.profiles
  for each row execute function public.guard_profile();

-- Members/assignees may only move a task's status; leads and the owner can change everything.
create or replace function public.guard_task() returns trigger
language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  if auth.uid() is null or can_manage_project(old.project_id) then return new; end if;
  if new.title is distinct from old.title or new.description is distinct from old.description
     or new.assignee is distinct from old.assignee or new.priority is distinct from old.priority
     or new.due_date is distinct from old.due_date or new.project_id is distinct from old.project_id then
    raise exception 'Only the project lead or owner can edit task details.';
  end if;
  return new;
end; $$;

drop trigger if exists guard_task on public.tasks;
create trigger guard_task before update on public.tasks
  for each row execute function public.guard_task();

-- ---------- ROW LEVEL SECURITY ---------------------------------------

alter table public.profiles          enable row level security;
alter table public.invites           enable row level security;
alter table public.clients           enable row level security;
alter table public.deals             enable row level security;
alter table public.projects          enable row level security;
alter table public.project_finance   enable row level security;
alter table public.project_members   enable row level security;
alter table public.tasks             enable row level security;
alter table public.files             enable row level security;
alter table public.meetings          enable row level security;
alter table public.attendance        enable row level security;
alter table public.activity          enable row level security;
alter table public.user_integrations enable row level security;

do $$ declare r record; begin
  for r in select policyname, tablename from pg_policies where schemaname = 'public' and policyname like 'th_%' loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

create policy th_profiles_read   on public.profiles for select using (is_active());
create policy th_profiles_update on public.profiles for update using (is_owner() or id = auth.uid());

create policy th_invites_all on public.invites for all using (is_owner()) with check (is_owner());
create policy th_clients_all on public.clients for all using (is_owner()) with check (is_owner());
create policy th_deals_all   on public.deals   for all using (is_owner()) with check (is_owner());
create policy th_finance_all on public.project_finance for all using (is_owner()) with check (is_owner());

create policy th_projects_read   on public.projects for select using (can_view_project(id));
create policy th_projects_insert on public.projects for insert with check (is_owner());
create policy th_projects_update on public.projects for update using (can_manage_project(id));
create policy th_projects_delete on public.projects for delete using (is_owner());

create policy th_members_read  on public.project_members for select using (can_view_project(project_id));
create policy th_members_write on public.project_members for all
  using (can_manage_project(project_id)) with check (can_manage_project(project_id));

create policy th_tasks_read   on public.tasks for select
  using (can_view_project(project_id) or (assignee = auth.uid() and is_active()));
create policy th_tasks_insert on public.tasks for insert with check (can_manage_project(project_id));
create policy th_tasks_update on public.tasks for update
  using (can_manage_project(project_id) or (assignee = auth.uid() and can_contribute(project_id)));
create policy th_tasks_delete on public.tasks for delete using (can_manage_project(project_id));

create policy th_files_read on public.files for select using (
  is_active() and (owner_id = auth.uid() or is_owner() or (project_id is not null and can_view_project(project_id))));
create policy th_files_insert on public.files for insert with check (
  owner_id = auth.uid() and is_active() and (project_id is null or can_contribute(project_id)));
create policy th_files_delete on public.files for delete using (
  is_active() and (owner_id = auth.uid() or is_owner() or (project_id is not null and can_manage_project(project_id))));

create policy th_meetings_read  on public.meetings for select
  using (is_active() and (project_id is null or can_view_project(project_id)));
create policy th_meetings_write on public.meetings for all
  using (is_owner() or (project_id is not null and can_manage_project(project_id)))
  with check (is_owner() or (project_id is not null and can_manage_project(project_id)));

create policy th_att_read   on public.attendance for select using (is_owner() or user_id = auth.uid());
create policy th_att_insert on public.attendance for insert with check (user_id = auth.uid() and is_active());

create policy th_act_read   on public.activity for select using (is_owner() or user_id = auth.uid());
create policy th_act_insert on public.activity for insert with check (user_id = auth.uid() and is_active());

create policy th_integ_all on public.user_integrations for all
  using (user_id = auth.uid() and is_active()) with check (user_id = auth.uid() and is_active());

-- ---------- FILE STORAGE (private bucket) -----------------------------

insert into storage.buckets (id, name, public, file_size_limit)
values ('files', 'files', false, 52428800)   -- 50 MB per file
on conflict (id) do nothing;

drop policy if exists th_storage_read   on storage.objects;
drop policy if exists th_storage_insert on storage.objects;
drop policy if exists th_storage_delete on storage.objects;
create policy th_storage_read   on storage.objects for select using (bucket_id = 'files' and public.storage_can_read(name));
create policy th_storage_insert on storage.objects for insert with check (bucket_id = 'files' and public.storage_can_write(name));
create policy th_storage_delete on storage.objects for delete using (bucket_id = 'files' and public.storage_can_delete(name));

-- ---------- LIVE UPDATES ---------------------------------------------

do $$ declare t text; begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['projects','project_members','tasks','files','meetings','profiles'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- Done. Open your Team Hub site and create the owner account.
