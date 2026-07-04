-- ============================================================
-- PullQuest Schema Migration
-- ============================================================

-- 1. TIERS (referenced by users.tier)
create table public.tiers (
    name text primary key,
    min_xp integer not null,
    max_xp integer,
    base_coins integer not null,
    drop_to text references public.tiers(name)
);

alter table public.tiers enable row level security;

-- Seed tiers
insert into public.tiers (name, min_xp, max_xp, base_coins, drop_to) values
    ('initiator',          0,    99,  100, null),
    ('commiter',         100,   499,  200, 'initiator'),
    ('contributor',      500,  1499,  400, 'commiter'),
    ('merge_master',    1500,  4999,  700, 'contributor'),
    ('architect',       5000, 14999, 1200, 'merge_master'),
    ('open_source_legend', 15000, null, 2000, 'architect');

-- 2. USERS
create table public.users (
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

-- 3. USER_TOKENS
create table public.user_tokens (
    user_id uuid primary key references public.users(id),
    encrypted_pat text not null,
    created_at timestamptz default now()
);

alter table public.user_tokens enable row level security;

-- 4. ORGANIZATIONS
create table public.organizations (
    id uuid primary key default gen_random_uuid(),
    github_org_id text not null unique,
    name text not null,
    credibility_score integer not null default 0,
    treasury_balance integer not null default 0,
    subscription_status text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

alter table public.organizations enable row level security;

-- 5. ORGANIZATION_MEMBERS
create table public.organization_members (
    id uuid primary key default gen_random_uuid(),
    org_id uuid not null references public.organizations(id),
    user_id uuid not null references public.users(id),
    role text not null,
    joined_at timestamptz not null default now(),
    unique(org_id, user_id)
);

alter table public.organization_members enable row level security;

-- 6. REPOSITORIES
create table public.repositories (
    id uuid primary key default gen_random_uuid(),
    github_repo_id text not null unique,
    name text not null,
    org_id uuid not null references public.organizations(id),
    is_private boolean default false,
    stars integer default 0,
    contributors_count integer default 0,
    created_at timestamptz default now(),
    updated_at timestamptz default now()
);

alter table public.repositories enable row level security;

-- 7. ACTS
create table public.acts (
    id uuid primary key default gen_random_uuid(),
    start_date timestamptz not null,
    end_date timestamptz not null,
    is_active boolean not null default false,
    created_at timestamptz not null default now()
);

alter table public.acts enable row level security;

-- 8. ISSUES
create table public.issues (
    id uuid primary key default gen_random_uuid(),
    github_issue_id text not null unique,
    repository_id uuid not null references public.repositories(id),
    difficulty text not null,
    stake_amount integer not null,
    is_active boolean default true,
    created_at timestamptz default now()
);

alter table public.issues enable row level security;

-- 9. STAKES
create table public.stakes (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.users(id),
    issue_id uuid not null references public.issues(id),
    stake_amount integer not null,
    status text not null,
    created_at timestamptz default now(),
    unique(user_id, issue_id)
);

alter table public.stakes enable row level security;

-- 10. PULL_REQUESTS
create table public.pull_requests (
    id uuid primary key default gen_random_uuid(),
    github_pr_id text not null unique,
    issue_id uuid not null references public.issues(id),
    user_id uuid not null references public.users(id),
    outcome text,
    xp_awarded integer,
    created_at timestamptz default now()
);

alter table public.pull_requests enable row level security;

-- 11. TREASURY_TRANSACTIONS
create table public.treasury_transactions (
    id uuid primary key default gen_random_uuid(),
    org_id uuid references public.organizations(id),
    user_id uuid references public.users(id),
    type text not null,
    amount integer not null,
    created_at timestamptz default now()
);

alter table public.treasury_transactions enable row level security;

-- ============================================================
-- DATABASE FUNCTIONS
-- ============================================================

-- get_tier_from_xp: returns the tier name for a given XP value
create or replace function public.get_tier_from_xp(p_xp integer)
returns text
language sql
stable
as $$
    select name from public.tiers
    where p_xp >= min_xp
      and (max_xp is null or p_xp <= max_xp)
    limit 1;
$$;

-- tier_midpoint: returns the midpoint XP of a tier
create or replace function public.tier_midpoint(p_tier text)
returns integer
language sql
stable
as $$
    select case
        when max_xp is null then min_xp
        else (min_xp + max_xp) / 2
    end
    from public.tiers
    where name = p_tier;
$$;

-- apply_xp: adds XP to a user and recalculates their tier
create or replace function public.apply_xp(p_user_id uuid, p_xp integer)
returns void
language plpgsql
security definer
as $$
declare
    v_new_xp integer;
    v_new_tier text;
begin
    update public.users
    set xp = xp + p_xp,
        updated_at = now()
    where id = p_user_id
    returning xp into v_new_xp;

    v_new_tier := public.get_tier_from_xp(v_new_xp);

    if v_new_tier is not null then
        update public.users
        set tier = v_new_tier,
            updated_at = now()
        where id = p_user_id;
    end if;
end;
$$;

-- stake_coins: locks a user's coins on an issue
create or replace function public.stake_coins(p_user_id uuid, p_issue_id uuid)
returns void
language plpgsql
security definer
as $$
declare
    v_stake_amount integer;
    v_balance integer;
begin
    select stake_amount into v_stake_amount
    from public.issues
    where id = p_issue_id and is_active = true;

    if v_stake_amount is null then
        raise exception 'Issue not found or not active';
    end if;

    select coins_balance into v_balance
    from public.users
    where id = p_user_id;

    if v_balance < v_stake_amount then
        raise exception 'Insufficient coins balance';
    end if;

    update public.users
    set coins_balance = coins_balance - v_stake_amount,
        updated_at = now()
    where id = p_user_id;

    insert into public.stakes (user_id, issue_id, stake_amount, status)
    values (p_user_id, p_issue_id, v_stake_amount, 'locked');
end;
$$;

-- resolve_pull_request: resolves a PR outcome and handles stake returns / XP
create or replace function public.resolve_pull_request(p_pr_id uuid, p_outcome text, p_xp integer default 0)
returns void
language plpgsql
security definer
as $$
declare
    v_pr record;
    v_stake record;
begin
    select * into v_pr
    from public.pull_requests
    where id = p_pr_id;

    if v_pr is null then
        raise exception 'Pull request not found';
    end if;

    update public.pull_requests
    set outcome = p_outcome,
        xp_awarded = p_xp
    where id = p_pr_id;

    select * into v_stake
    from public.stakes
    where user_id = v_pr.user_id
      and issue_id = v_pr.issue_id
      and status = 'locked';

    if v_stake is not null then
        if p_outcome = 'approved' then
            update public.users
            set coins_balance = coins_balance + v_stake.stake_amount,
                updated_at = now()
            where id = v_pr.user_id;

            update public.stakes set status = 'returned' where id = v_stake.id;

            if p_xp > 0 then
                perform public.apply_xp(v_pr.user_id, p_xp);
            end if;
        elsif p_outcome = 'rejected' then
            update public.stakes set status = 'forfeited' where id = v_stake.id;
        end if;
    end if;
end;
$$;

-- reset_act: deactivates the current act, deactivates all issues, forfeits pending stakes
create or replace function public.reset_act()
returns void
language plpgsql
security definer
as $$
begin
    update public.acts set is_active = false where is_active = true;

    update public.issues set is_active = false where is_active = true;

    update public.stakes
    set status = 'forfeited'
    where status = 'locked';

    update public.users
    set coins_balance = (select base_coins from public.tiers where name = users.tier),
        updated_at = now();
end;
$$;

-- ============================================================
-- RLS POLICIES (basic read access for authenticated users)
-- ============================================================

create policy "Users can read own profile" on public.users
    for select using (auth.uid() = id);

create policy "Users can read all users" on public.users
    for select using (true);

create policy "Users can read organizations" on public.organizations
    for select using (true);

create policy "Users can read org members" on public.organization_members
    for select using (true);

create policy "Users can read repositories" on public.repositories
    for select using (true);

create policy "Users can read acts" on public.acts
    for select using (true);

create policy "Users can read issues" on public.issues
    for select using (true);

create policy "Users can read stakes" on public.stakes
    for select using (true);

create policy "Users can read pull requests" on public.pull_requests
    for select using (true);

create policy "Users can read tiers" on public.tiers
    for select using (true);

create policy "Users can read treasury transactions" on public.treasury_transactions
    for select using (true);

create policy "Users can read own tokens" on public.user_tokens
    for select using (auth.uid() = user_id);
