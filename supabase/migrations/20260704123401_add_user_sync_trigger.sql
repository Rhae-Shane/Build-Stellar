-- Trigger: auto-create a public.users row when a new auth.users row is inserted (GitHub OAuth signup)
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.users (
        id,
        github_id,
        username,
        avatar_url,
        xp,
        tier,
        coins_balance,
        purchased_coins,
        pat_verified,
        created_at,
        updated_at
    ) values (
        new.id,
        coalesce(new.raw_user_meta_data ->> 'provider_id', new.raw_user_meta_data ->> 'sub', ''),
        coalesce(new.raw_user_meta_data ->> 'user_name', new.raw_user_meta_data ->> 'preferred_username', 'user'),
        coalesce(new.raw_user_meta_data ->> 'avatar_url', ''),
        0,
        'initiator',
        100,
        0,
        false,
        now(),
        now()
    );
    return new;
end;
$$;

create or replace trigger on_auth_user_created
    after insert on auth.users
    for each row
    execute function public.handle_new_user();
