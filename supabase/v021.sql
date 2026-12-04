begin;
create or replace function public.guard_character() returns trigger language plpgsql set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if new.portrait_path is not null and split_part(new.portrait_path,'/',1)<>new.owner_id::text then raise exception 'Invalid portrait owner'; end if;
 if tg_op='INSERT' then
  if new.owner_id<>auth.uid() then raise exception 'Invalid owner'; end if;
  new.status=case when new.status='pending' then 'pending' else 'draft' end; new.review_note='';
 else
  if new.owner_id<>old.owner_id or new.id<>old.id then raise exception 'Immutable identity'; end if;
  if public.my_role() not in ('admin','master') then
   new.status=case when new.status='pending' then 'pending' else 'draft' end; new.review_note='';
  end if;
 end if;
 return new;
end $$;
commit;
