begin;
alter table public.rp_posts add column if not exists image_path text;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('rp-images','rp-images',false,2097152,array['image/jpeg','image/png','image/webp']) on conflict(id) do nothing;
create policy rp_image_upload on storage.objects for insert to authenticated with check(bucket_id='rp-images' and (storage.foldername(name))[1]=auth.uid()::text);
create policy rp_image_read on storage.objects for select to authenticated using(bucket_id='rp-images' and ((storage.foldername(name))[1]=auth.uid()::text or exists(select 1 from public.rp_posts p where p.image_path=name and public.rp_visible(p.channel_id))));
create function public.rp_attach(pid uuid,path text) returns void language plpgsql security definer set search_path='' as $attach$
begin
if auth.uid() is null or split_part(path,'/',1)<>auth.uid()::text or not exists(select 1 from storage.objects where bucket_id='rp-images' and name=path) then raise exception 'Нет доступа';end if;
update public.rp_posts set image_path=path where id=pid and author_id=auth.uid() and npc_id is null and public.rp_visible(channel_id);
if not found then raise exception 'Пост недоступен';end if;
end $attach$;
revoke all on function public.rp_attach(uuid,text) from public,anon;
grant execute on function public.rp_attach(uuid,text) to authenticated;
do $rt$ begin if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='rp_posts') then alter publication supabase_realtime add table public.rp_posts;end if;end $rt$;
commit;