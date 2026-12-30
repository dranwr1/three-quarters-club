-- Dynamic categories + extra book metadata. Additive only.
begin;

create or replace function public.book_name_key(value text) returns text
language sql immutable set search_path = '' as $$
  select lower(translate(regexp_replace(btrim(regexp_replace(value, '\s+', ' ', 'g')),
    '[\u064B-\u065F\u0670\u0640]', '', 'g'), 'أإآٱة', 'ااااه'))
$$;

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 2 and 60),
  name_key text not null,
  parent_id uuid references public.categories(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique nulls not distinct (parent_id, name_key)
);

create or replace function public.categories_set_key() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.name := btrim(new.name);
  new.name_key := public.book_name_key(new.name);
  return new;
end $$;
create trigger categories_set_key before insert or update on public.categories
  for each row execute function public.categories_set_key();

alter table public.categories enable row level security;
create policy categories_read on public.categories for select using (true);
create policy categories_insert on public.categories for insert to authenticated
  with check (public.is_club_manager());
create policy categories_update on public.categories for update to authenticated
  using (public.is_club_manager()) with check (public.is_club_manager());
create policy categories_delete on public.categories for delete to authenticated
  using (public.is_club_manager());

insert into public.categories (name, name_key)
select n, '' from unnest(array['رواية','طب','هندسة','فلسفة','تاريخ','علم نفس','علوم',
  'تطوير ذات / تنمية بشرية','أخرى']) as n;

alter table public.books
  add column subcategory text,
  add column summary text,
  add column summary_lang text check (summary_lang in ('ar','en')),
  add column publish_year int,
  add column edition text,
  add column isbn text,
  add column pdf_status text not null default 'unavailable'
    check (pdf_status in ('download','preview','unavailable')),
  add column verification_status text not null default 'unverified'
    check (verification_status in ('verified','partial','unverified')),
  add column sources jsonb not null default '[]'::jsonb;

update public.books set pdf_status = 'download' where nullif(btrim(pdf_url), '') is not null;

-- Only club managers may mark a book "verified"; editing identity fields drops the badge.
create or replace function public.books_guard_verification() returns trigger
language plpgsql set search_path = '' as $$
begin
  if auth.uid() is not null and not coalesce(public.is_club_manager(), false) then
    if tg_op = 'UPDATE' and (new.title is distinct from old.title
        or new.author is distinct from old.author or new.isbn is distinct from old.isbn) then
      new.verification_status := 'unverified';
    elsif new.verification_status = 'verified'
        and (tg_op = 'INSERT' or old.verification_status <> 'verified') then
      new.verification_status := 'partial';
    end if;
  end if;
  return new;
end $$;
create trigger books_guard_verification before insert or update on public.books
  for each row execute function public.books_guard_verification();

commit;
