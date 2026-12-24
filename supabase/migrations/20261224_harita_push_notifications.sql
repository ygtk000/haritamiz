-- Web push abonelikleri ve VAPID anahtarları (Supabase'e uygulandı).
create table public.harita_push_subs (
  endpoint text primary key check (endpoint ~ '^https://' and char_length(endpoint) <= 1000),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  p256dh text not null check (char_length(p256dh) <= 200),
  auth text not null check (char_length(auth) <= 100),
  created_at timestamptz not null default now()
);
create index harita_push_subs_user_idx on public.harita_push_subs(user_id);
alter table public.harita_push_subs enable row level security;
create policy "own subs select" on public.harita_push_subs for select to authenticated using (user_id = (select auth.uid()));
create policy "own subs insert" on public.harita_push_subs for insert to authenticated with check (user_id = (select auth.uid()) and (select private.is_member()));
create policy "own subs update" on public.harita_push_subs for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "own subs delete" on public.harita_push_subs for delete to authenticated using (user_id = (select auth.uid()));

-- VAPID anahtarları burada; yalnızca service role (edge function) erişebilir.
create table private.harita_push_vapid (
  id boolean primary key default true check (id),
  public_key text not null,
  private_jwk jsonb not null,
  public_jwk jsonb not null,
  created_at timestamptz not null default now()
);
revoke all on private.harita_push_vapid from public, anon, authenticated;

create function public.harita_push_vapid_get() returns jsonb
language sql security definer set search_path = '' as $$
  select to_jsonb(v) from private.harita_push_vapid v where id
$$;
create function public.harita_push_vapid_init(p_public_key text, p_private_jwk jsonb, p_public_jwk jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  insert into private.harita_push_vapid(public_key, private_jwk, public_jwk) values (p_public_key, p_private_jwk, p_public_jwk)
  on conflict (id) do nothing;
  return (select to_jsonb(v) from private.harita_push_vapid v where id);
end $$;
revoke all on function public.harita_push_vapid_get() from public, anon, authenticated;
revoke all on function public.harita_push_vapid_init(text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.harita_push_vapid_get() to service_role;
grant execute on function public.harita_push_vapid_init(text, jsonb, jsonb) to service_role;
