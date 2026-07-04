-- Fix: make the trigger resilient with ON CONFLICT and proper error handling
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
    )
    on conflict (id) do update set
        username = excluded.username,
        avatar_url = excluded.avatar_url,
        updated_at = now();

    return new;
exception
    when others then
        raise log 'handle_new_user failed for %: %', new.id, sqlerrm;
        return new;
end;
$$;
