begin;
alter table public.rp_posts add column if not exists edited_at timestamptz;
alter table public.rp_channels add column if not exists image_url text;
create unique index if not exists rp_unique_cover on public.rp_channels(image_url) where image_url is not null and image_url<>'';
create or replace function public.rp_edit(pid uuid,message text) returns void language plpgsql security definer set search_path='' as $$
declare p public.rp_posts%rowtype; staff boolean;
begin
if auth.uid() is null then raise exception 'Войдите в аккаунт';end if;
staff:=public.my_role() in ('admin','master');
select * into p from public.rp_posts where id=pid for update;
if not found or (p.author_id<>auth.uid() and not staff) then raise exception 'Нет доступа';end if;
if not staff and exists(select 1 from public.rp_channels where id=p.channel_id and closed) then raise exception 'Канал закрыт';end if;
if message is null or length(trim(message)) not between 1 and 12000 then raise exception 'Недопустимая длина поста';end if;
update public.rp_posts set body=trim(message),edited_at=now() where id=pid;
end $$;
revoke all on function public.rp_edit(uuid,text) from public,anon;
grant execute on function public.rp_edit(uuid,text) to authenticated;
commit;