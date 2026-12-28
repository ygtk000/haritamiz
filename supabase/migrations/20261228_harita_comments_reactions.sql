-- Anılara yorum ve tepki. Her üye her anıya bir tepki bırakabilir; yalnızca kendi yorum ve tepkisini değiştirebilir.
create table public.harita_comments (
  id uuid primary key default gen_random_uuid(),
  memory_id uuid not null references public.memories(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  body text not null check (char_length(trim(body)) >= 1 and char_length(body) <= 1000),
  created_at timestamptz not null default now()
);
create index harita_comments_memory_idx on public.harita_comments(memory_id, created_at);
create index harita_comments_user_idx on public.harita_comments(user_id);

create table public.harita_reactions (
  memory_id uuid not null references public.memories(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  emoji text not null check (char_length(emoji) between 1 and 16),
  created_at timestamptz not null default now(),
  primary key (memory_id, user_id)
);
create index harita_reactions_user_idx on public.harita_reactions(user_id);

alter table public.harita_comments enable row level security;
alter table public.harita_reactions enable row level security;

-- user_id ve created_at istemciden yazılamaz, varsayılan değerlerini alır.
revoke all on public.harita_comments, public.harita_reactions from anon, authenticated;
grant select, delete on public.harita_comments, public.harita_reactions to authenticated;
grant insert (memory_id, body) on public.harita_comments to authenticated;
grant insert (memory_id, emoji), update (memory_id, emoji) on public.harita_reactions to authenticated;

create policy "members read comments" on public.harita_comments for select to authenticated using ((select private.is_member()));
create policy "members add own comments" on public.harita_comments for insert to authenticated with check ((select private.is_member()) and user_id = (select auth.uid()));
create policy "members delete own comments" on public.harita_comments for delete to authenticated using ((select private.is_member()) and user_id = (select auth.uid()));

create policy "members read reactions" on public.harita_reactions for select to authenticated using ((select private.is_member()));
create policy "members add own reactions" on public.harita_reactions for insert to authenticated with check ((select private.is_member()) and user_id = (select auth.uid()));
create policy "members update own reactions" on public.harita_reactions for update to authenticated using ((select private.is_member()) and user_id = (select auth.uid())) with check ((select private.is_member()) and user_id = (select auth.uid()));
create policy "members delete own reactions" on public.harita_reactions for delete to authenticated using ((select private.is_member()) and user_id = (select auth.uid()));

alter publication supabase_realtime add table public.harita_comments, public.harita_reactions;
