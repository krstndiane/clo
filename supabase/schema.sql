-- CLO schema. Run once in the Supabase SQL editor (Dashboard > SQL > New query).
-- Closet data is private to its owner. Posts are readable by any signed-in user.

create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  username text unique not null check (username ~ '^[a-z0-9_.]{3,20}$'),
  created_at timestamptz not null default now()
);

create table if not exists public.items (
  id uuid primary key,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  name text not null,
  category text not null,
  color text not null default '',
  warmth text not null,
  closed boolean not null default true,
  campus_ok boolean not null default true,
  added timestamptz not null,
  last_worn timestamptz,
  worn_count int not null default 0
);

create table if not exists public.looks (
  id uuid primary key,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  item_ids uuid[] not null,
  saved timestamptz not null
);

create table if not exists public.plans (
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  day date not null,
  item_ids uuid[] not null,
  primary key (user_id, day)
);

-- Pairs the owner doesn't want suggested together.
create table if not exists public.clashes (
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  first uuid not null,
  second uuid not null,
  primary key (user_id, first, second)
);

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles on delete cascade default auth.uid(),
  caption text not null default '' check (char_length(caption) <= 200),
  image_path text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.likes (
  post_id uuid not null references public.posts on delete cascade,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  primary key (post_id, user_id)
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts on delete cascade,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  reason text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.blocks (
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  blocked_id uuid not null references auth.users on delete cascade,
  primary key (user_id, blocked_id)
);

alter table public.profiles enable row level security;
alter table public.items enable row level security;
alter table public.looks enable row level security;
alter table public.plans enable row level security;
alter table public.clashes enable row level security;
alter table public.posts enable row level security;
alter table public.likes enable row level security;
alter table public.reports enable row level security;
alter table public.blocks enable row level security;

create policy "profiles readable" on public.profiles for select to authenticated using (true);
create policy "own profile" on public.profiles for all to authenticated using (id = auth.uid()) with check (id = auth.uid());

create policy "own items" on public.items for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own looks" on public.looks for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own plans" on public.plans for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own clashes" on public.clashes for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Hide posts from people you blocked, and from anyone with 3+ reports until reviewed.
create policy "posts readable" on public.posts for select to authenticated using (
  not exists (select 1 from public.blocks b where b.user_id = auth.uid() and b.blocked_id = posts.user_id)
  and (select count(*) from public.reports r where r.post_id = posts.id) < 3
);
create policy "own posts insert" on public.posts for insert to authenticated with check (user_id = auth.uid());
create policy "own posts delete" on public.posts for delete to authenticated using (user_id = auth.uid());

create policy "likes readable" on public.likes for select to authenticated using (true);
create policy "own likes" on public.likes for insert to authenticated with check (user_id = auth.uid());
create policy "own unlike" on public.likes for delete to authenticated using (user_id = auth.uid());

create policy "file report" on public.reports for insert to authenticated with check (user_id = auth.uid());
create policy "own blocks" on public.blocks for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Swaps the owner's skipped pairs in one step, so a dropped connection can't lose them.
create or replace function public.replace_clashes(pairs jsonb) returns void
language sql security invoker set search_path = public as $$
  delete from clashes where user_id = auth.uid();
  insert into clashes (first, second)
    select distinct (p->>'first')::uuid, (p->>'second')::uuid from jsonb_array_elements(pairs) p;
$$;
revoke all on function public.replace_clashes(jsonb) from public, anon;
grant execute on function public.replace_clashes(jsonb) to authenticated;

-- Account deletion (App Store rule). Cascades remove every row above; app deletes storage first.
create or replace function public.delete_me() returns void
language sql security definer set search_path = public as $$
  delete from auth.users where id = auth.uid();
$$;
revoke all on function public.delete_me() from public, anon;
grant execute on function public.delete_me() to authenticated;

-- Storage: private closet photos under <uid>/, public-read post images under <uid>/.
insert into storage.buckets (id, name, public) values ('closet', 'closet', false) on conflict do nothing;
insert into storage.buckets (id, name, public) values ('posts', 'posts', true) on conflict do nothing;

create policy "own closet files" on storage.objects for all to authenticated
  using (bucket_id = 'closet' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'closet' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own post files write" on storage.objects for insert to authenticated
  with check (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own post files delete" on storage.objects for delete to authenticated
  using (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
