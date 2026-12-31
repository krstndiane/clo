-- Files to delete. Written in the same transaction that stops using them, so a storage hiccup can't leave any behind.
-- A key ending in a slash means everything under it.
create table trash (key text primary key, due timestamptz not null default now());
create index on trash (due);
