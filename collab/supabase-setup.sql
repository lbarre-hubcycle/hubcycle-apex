-- ============================================================
-- Organigramme collaboratif Hubcycle — script d'installation
-- À coller tel quel dans Supabase : SQL Editor → New query → Run
-- ============================================================

-- 1) Table des utilisateurs autorisés (admin = modifie, member = lecture seule)
create table public.allowed_users (
  email text primary key,
  role  text not null default 'member' check (role in ('admin', 'member'))
);

-- 2) Table de l'organigramme (une seule ligne, le JSON complet)
create table public.orgcharts (
  id         int primary key default 1,
  data       jsonb not null default '{"businessLines":[],"people":[],"functions":[]}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by text
);

insert into public.orgcharts (id) values (1) on conflict do nothing;

-- Horodatage automatique à chaque modification
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

create trigger orgcharts_updated
before update on public.orgcharts
for each row execute function public.set_updated_at();

-- 3) Fonctions d'aide (security definer pour éviter la récursion des règles)
create or replace function public.current_email()
returns text language sql stable as
$$ select coalesce(auth.jwt() ->> 'email', '') $$;

create or replace function public.is_allowed()
returns boolean language sql stable security definer set search_path = public as
$$ select exists(select 1 from allowed_users where lower(email) = lower(current_email())) $$;

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as
$$ select exists(select 1 from allowed_users
                 where lower(email) = lower(current_email()) and role = 'admin') $$;

-- 4) Règles de sécurité (Row Level Security)
alter table public.allowed_users enable row level security;
alter table public.orgcharts     enable row level security;

-- Chacun peut lire sa propre ligne ; les admins voient toute la liste
create policy "lire ses acces ou admin" on public.allowed_users
  for select to authenticated
  using (is_admin() or lower(email) = lower(current_email()));

create policy "admin ajoute" on public.allowed_users
  for insert to authenticated with check (is_admin());

create policy "admin modifie" on public.allowed_users
  for update to authenticated using (is_admin()) with check (is_admin());

create policy "admin supprime" on public.allowed_users
  for delete to authenticated using (is_admin());

-- Organigramme : lecture pour tout utilisateur autorisé, écriture admin
create policy "membres lisent" on public.orgcharts
  for select to authenticated using (is_allowed());

create policy "admin ecrit" on public.orgcharts
  for update to authenticated using (is_admin()) with check (is_admin());

-- 5) VOTRE COMPTE ADMINISTRATEUR — remplacez l'email si besoin
insert into public.allowed_users (email, role)
values ('lbarre@hubcycled.com', 'admin')
on conflict (email) do update set role = 'admin';
