-- Yorumlara yanıt. Yanıt yalnızca aynı anıdaki bir yoruma verilebilir; asıl yorum silinirse yanıt kalır, bağı kopar.
alter table public.harita_comments
  add constraint harita_comments_id_memory_key unique (id, memory_id),
  add column reply_to uuid,
  add constraint harita_comments_reply_fkey foreign key (reply_to, memory_id)
    references public.harita_comments (id, memory_id) on delete set null (reply_to);
create index harita_comments_reply_idx on public.harita_comments(reply_to, memory_id);
grant insert (reply_to) on public.harita_comments to authenticated;

-- Yorum beğenileri: kişi başı bir beğeni.
create table public.harita_comment_likes (
  comment_id uuid not null references public.harita_comments(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (comment_id, user_id)
);
create index harita_comment_likes_user_idx on public.harita_comment_likes(user_id);
alter table public.harita_comment_likes enable row level security;
revoke all on public.harita_comment_likes from anon, authenticated;
grant select, delete on public.harita_comment_likes to authenticated;
grant insert (comment_id) on public.harita_comment_likes to authenticated;
create policy "members read comment likes" on public.harita_comment_likes for select to authenticated using ((select private.is_member()));
create policy "members add own comment likes" on public.harita_comment_likes for insert to authenticated with check ((select private.is_member()) and user_id = (select auth.uid()));
create policy "members delete own comment likes" on public.harita_comment_likes for delete to authenticated using ((select private.is_member()) and user_id = (select auth.uid()));
alter publication supabase_realtime add table public.harita_comment_likes;
