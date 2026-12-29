create table if not exists users (
  id bigint generated always as identity primary key,
  username text not null,
  username_key text not null unique,
  password text not null,
  created_at timestamptz not null default now(),
  last_seen timestamptz not null default now()
);
create table if not exists sessions (
  token_hash text primary key,
  user_id bigint not null references users(id) on delete cascade,
  expires_at timestamptz not null
);
create table if not exists profiles (
  user_id bigint primary key references users(id) on delete cascade,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
create table if not exists friends (
  user_id bigint not null references users(id) on delete cascade,
  friend_id bigint not null references users(id) on delete cascade,
  accepted boolean not null default false,
  primary key (user_id, friend_id),
  check (user_id <> friend_id)
);
create table if not exists parties (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  mode text not null check (mode in ('solo','duo','squad')),
  size int not null,
  host_id bigint not null references users(id) on delete cascade,
  searching boolean not null default false,
  match_id uuid,
  server text,
  created_at timestamptz not null default now()
);
create table if not exists party_members (
  user_id bigint primary key references users(id) on delete cascade,
  party_id uuid not null references parties(id) on delete cascade,
  ready boolean not null default false,
  joined_at timestamptz not null default now()
);
create index if not exists party_members_party on party_members(party_id);
create table if not exists invites (
  party_id uuid not null references parties(id) on delete cascade,
  user_id bigint not null references users(id) on delete cascade,
  from_id bigint not null references users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (party_id, user_id)
);
create table if not exists attempts (
  key text primary key,
  count int not null,
  reset_at timestamptz not null
);
