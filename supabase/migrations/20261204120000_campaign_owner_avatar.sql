begin;
-- A private upload can contain GPS, camera IDs or comments. Publish image
-- segments only, without changing the owner's original photo.
create function growth_internal.task_avatar_image(p_mime text,p_data text) returns text
language plpgsql immutable strict set search_path='' as $$
declare
  raw bytea; chunks bytea[]; n int; pos int; start_at int; scan_start int;
  size int; chunk_count int := 0; chunk_size bigint; kind bytea;
  marker int; in_scan boolean := false;
begin
  if not growth_internal.profile_image_safe(p_mime,p_data) then return null; end if;
  raw := decode(p_data,'base64'); n := length(raw);
  if p_mime='image/png' then
    chunks := array[substring(raw from 1 for 8)]; pos := 8;
    while pos+12<=n loop
      chunk_count := chunk_count+1;
      if chunk_count>2048 then return null; end if;
      chunk_size := (get_byte(raw,pos)::bigint<<24)+(get_byte(raw,pos+1)<<16)+(get_byte(raw,pos+2)<<8)+get_byte(raw,pos+3);
      if chunk_size>n-pos-12 then return null; end if;
      kind := substring(raw from pos+5 for 4);
      if kind in (decode('49484452','hex'),decode('504c5445','hex'),decode('74524e53','hex'),
                  decode('49444154','hex'),decode('49454e44','hex')) then
        chunks := array_append(chunks, substring(raw from pos+1 for chunk_size::int+12));
      end if;
      if kind=decode('49454e44','hex') then
        return (select encode(string_agg(bytes,''::bytea order by idx),'base64')
                from unnest(chunks) with ordinality as c(bytes,idx));
      end if;
      pos := pos+chunk_size::int+12;
    end loop;
  elsif p_mime='image/jpeg' then
    chunks := array[substring(raw from 1 for 2)]; pos := 2;
    while pos<n loop
      chunk_count := chunk_count+1;
      if chunk_count>2048 then return null; end if;
      if in_scan then
        scan_start := pos;
        -- Entropy bytes use FF00 escapes. Restarts stay in the image scan.
        while pos<n loop
          if get_byte(raw,pos)<>255 then pos := pos+1; continue; end if;
          start_at := pos;
          while pos<n and get_byte(raw,pos)=255 loop pos := pos+1; end loop;
          if pos>=n then return null; end if;
          marker := get_byte(raw,pos);
          if marker=0 or marker between 208 and 215 then pos := pos+1; continue; end if;
          pos := start_at;
          exit;
        end loop;
        chunks := array_append(chunks, substring(raw from scan_start+1 for pos-scan_start));
        in_scan := false;
      end if;
      if pos>=n or get_byte(raw,pos)<>255 then return null; end if;
      while pos<n and get_byte(raw,pos)=255 loop pos := pos+1; end loop;
      if pos>=n then return null; end if;
      marker := get_byte(raw,pos); pos := pos+1;
      if marker=217 then
        chunks := array_append(chunks, decode('ffd9','hex'));
        return (select encode(string_agg(bytes,''::bytea order by idx),'base64')
                from unnest(chunks) with ordinality as c(bytes,idx));
      end if;
      if pos+2>n then return null; end if;
      size := (get_byte(raw,pos)<<8)+get_byte(raw,pos+1);
      if size<2 or size>n-pos then return null; end if;
      -- Keep coding tables, frame/scan definitions and the restart interval.
      if marker in (192,193,194,195,196,197,198,199,201,202,203,204,205,206,207,218,219,221) then
        chunks := array_append(chunks, substring(raw from pos-1 for size+2));
      elsif marker not between 224 and 239 and marker<>254 then
        return null;
      end if;
      in_scan := marker=218;
      pos := pos+size;
    end loop;
  end if;
  return null;
end $$;
revoke all on function growth_internal.task_avatar_image(text,text) from public, anon, authenticated;
-- Share only the photo for a task the caller could see in the Earn list.
-- The private table and the existing self-only profile API retain their grants.
create function public.task_campaign_owner_photo(p_campaign uuid) returns text
language plpgsql stable security definer set search_path='' as $$
begin
  perform growth_internal.require_active();
  return (
    select growth_internal.task_avatar_image(p.mime_type,p.data_base64)
    from public.campaigns c
    join growth_internal.profile_photos p on p.user_id=c."ownerId"
    where c.id=p_campaign
      and c."ownerId"<>auth.uid()
      and c.status='active'
      and c.paused is not true
      and c."createdAt"<=statement_timestamp()-interval '1 minute'
      and not exists (
        select 1 from public.user_access a where a.user_id=c."ownerId" and a.blocked
      )
  );
end $$;
revoke all on function public.task_campaign_owner_photo(uuid) from public, anon;
grant execute on function public.task_campaign_owner_photo(uuid) to authenticated;
commit;
