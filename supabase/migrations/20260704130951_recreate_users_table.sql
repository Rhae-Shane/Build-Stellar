-- Recreate users table (was accidentally dropped)
create table if not exists public.users (
    id uuid primary key,
    github_id text not null unique,
    username text not null,
    avatar_url text,
    xp integer not null default 0,
    tier text not null default 'initiator' references public.tiers(name),
    coins_balance integer not null default 0,
    purchased_coins integer not null default 0,
    pat_verified boolean not null default false,
    created_at timestamptz default now(),
    updated_at timestamptz default now()
);

alter table public.users enable row level security;

-- Restore foreign keys on dependent tables
alter table public.organization_members
    add constraint organization_members_user_id_fkey
    foreign key (user_id) references public.users(id);

alter table public.pull_requests
    add constraint pull_requests_user_id_fkey
    foreign key (user_id) references public.users(id);

alter table public.stakes
    add constraint stakes_user_id_fkey
    foreign key (user_id) references public.users(id);

alter table public.treasury_transactions
    add constraint treasury_transactions_user_id_fkey
    foreign key (user_id) references public.users(id);

alter table public.user_tokens
    add constraint user_tokens_user_id_fkey
    foreign key (user_id) references public.users(id);

-- Restore RLS policies
create policy "Users can read all users" on public.users
    for select using (true);

create policy "Users can read own profile" on public.users
    for select using (auth.uid() = id);
