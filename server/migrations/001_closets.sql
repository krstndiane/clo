create table closets (
  user_id uuid primary key references neon_auth."user" on delete cascade,
  revision int not null,
  format int not null,
  write_id uuid not null,
  data jsonb not null,
  updated_at timestamptz not null default now()
);

create table photos (
  user_id uuid not null references neon_auth."user" on delete cascade,
  name text not null,
  bytes int not null,
  used_at timestamptz not null default now(),
  primary key (user_id, name)
);
