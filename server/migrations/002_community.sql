create table profiles (
  user_id uuid primary key references neon_auth."user" on delete cascade,
  username text unique check (username ~ '^[a-z0-9_.]{3,20}$'),
  named_at timestamptz,
  terms_at timestamptz,
  created_at timestamptz not null default now()
);

create table posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  caption text not null default '' check (char_length(caption) <= 200),
  image text not null unique,
  created_at timestamptz not null default now(),
  approved_at timestamptz,
  hidden_at timestamptz,
  deleted_at timestamptz
);
create index on posts (created_at desc, id desc);
create index on posts (user_id, created_at);

create table likes (
  post_id uuid not null references posts on delete cascade,
  user_id uuid not null references profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table reports (
  post_id uuid not null references posts on delete cascade,
  user_id uuid not null references profiles on delete cascade,
  reason text not null check (char_length(reason) between 1 and 200),
  -- Decided when it is filed: brand-new accounts can report, but can't hide a post.
  counts boolean not null,
  created_at timestamptz not null default now(),
  settled_at timestamptz,
  primary key (post_id, user_id)
);
create index on reports (user_id, created_at);

create table blocks (
  user_id uuid not null references profiles on delete cascade,
  blocked_id uuid not null references profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, blocked_id),
  check (user_id <> blocked_id)
);
create index on blocks (blocked_id);

-- Outlives the account, so deleting it and coming back doesn't lift a ban.
create table bans (
  email_hash text primary key,
  created_at timestamptz not null default now()
);

-- The one rule for who sees what. The feed, pictures, likes and reports all use it.
create function visible_posts(viewer uuid) returns setof posts language sql stable as $$
  select p.* from posts p
  where p.deleted_at is null and p.hidden_at is null and p.approved_at is not null
    and not exists (
      select from blocks b
      where (b.user_id = viewer and b.blocked_id = p.user_id) or (b.user_id = p.user_id and b.blocked_id = viewer)
    )
$$;

-- Changed by hand, never by the app.
create table reviewers (user_id uuid primary key references neon_auth."user" on delete cascade);
create table switches (name text primary key, is_on boolean not null);
insert into switches values ('community', false);
