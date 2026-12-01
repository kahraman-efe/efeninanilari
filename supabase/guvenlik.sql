-- =====================================================================
--  Efe'nin Anıları — Supabase güvenlik ayarları
--  Supabase panelinde: SQL Editor → New query → bu dosyayı yapıştır → Run
--  Tekrar tekrar çalıştırılabilir (idempotent).
-- =====================================================================
--
--  Neyi düzeltiyor?
--  1. Admin yetkisi önceden user_metadata.is_admin ile kontrol ediliyordu.
--     user_metadata'yı kullanıcı kendisi değiştirebilir
--     (supabase.auth.updateUser({ data: { is_admin: true } })).
--     Artık yetki sadece app_metadata'dan okunuyor; onu yalnızca
--     veritabanı yöneticisi değiştirebilir.
--  2. Yorum, fotoğraf ve video tablolarında silme/ekleme/güncelleme
--     sadece admin'e açık; herkes sadece onaylı yorumları görebilir.
--  3. Storage'da (photos, videos bucket'ları) yükleme ve silme sadece admin.
--  4. Yorumlarda uzunluk sınırı ve IP başına 10 dakikada en fazla 3 yorum.
--
--  ÖNEMLİ: Bu betik, aşağıdaki tablolardaki MEVCUT tüm RLS politikalarını
--  silip yerine yenilerini koyar. Önce bölüm 0'daki sorguyla mevcut
--  politikalarına bakabilirsin.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 0. (İsteğe bağlı) Mevcut politikaları görmek için sadece bunu çalıştır:
-- select schemaname, tablename, policyname, cmd, roles, qual, with_check
-- from pg_policies
-- where tablename in ('comments', 'photos', 'videos', 'objects')
-- order by tablename, policyname;
-- ---------------------------------------------------------------------


-- ---------------------------------------------------------------------
-- 1. Admin kontrol fonksiyonu (app_metadata, kullanıcı değiştiremez)
-- ---------------------------------------------------------------------
create or replace function public.is_admin()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((auth.jwt() -> 'app_metadata' ->> 'is_admin')::boolean, false);
$$;


-- ---------------------------------------------------------------------
-- 2. Eski politikaları temizle (comments, photos, videos)
-- ---------------------------------------------------------------------
do $$
declare
  p record;
begin
  for p in
    select policyname, tablename
    from pg_policies
    where schemaname = 'public'
      and tablename in ('comments', 'photos', 'videos')
  loop
    execute format('drop policy %I on public.%I', p.policyname, p.tablename);
  end loop;
end $$;

alter table public.comments enable row level security;
alter table public.photos   enable row level security;
alter table public.videos   enable row level security;


-- ---------------------------------------------------------------------
-- 3. Yorumlar
-- ---------------------------------------------------------------------
-- Yeni yorumlar varsayılan olarak onaysız gelir
alter table public.comments alter column approved set default false;

-- Uzunluk sınırları veritabanı seviyesinde de zorunlu
-- (mevcut kayıtları bozmamak için "not valid": sadece yeni kayıtlara uygulanır)
alter table public.comments drop constraint if exists comments_name_length;
alter table public.comments add constraint comments_name_length
  check (char_length(btrim(name)) between 1 and 50) not valid;

alter table public.comments drop constraint if exists comments_content_length;
alter table public.comments add constraint comments_content_length
  check (char_length(btrim(content)) between 1 and 1000) not valid;

-- Herkes onaylı yorumları görür, admin hepsini görür
create policy "Onaylı yorumlar herkese açık"
  on public.comments for select
  to anon, authenticated
  using (approved = true or public.is_admin());

-- Herkes yorum gönderebilir ama kendini onaylı olarak işaretleyemez
create policy "Herkes onaysız yorum gönderebilir"
  on public.comments for insert
  to anon, authenticated
  with check (approved = false or public.is_admin());

create policy "Sadece admin yorum günceller"
  on public.comments for update
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy "Sadece admin yorum siler"
  on public.comments for delete
  to authenticated
  using (public.is_admin());


-- ---------------------------------------------------------------------
-- 4. Yorum hız sınırı: aynı IP'den 10 dakikada en fazla 3 yorum
--    IP adresi açık olarak saklanmaz, sadece hash'i tutulur ve
--    1 günden eski kayıtlar silinir. Bu tabloya dışarıdan erişim yok.
-- ---------------------------------------------------------------------
create table if not exists public.comment_rate_limit (
  ip_hash    text        not null,
  created_at timestamptz not null default now()
);
create index if not exists comment_rate_limit_ip_time
  on public.comment_rate_limit (ip_hash, created_at);

alter table public.comment_rate_limit enable row level security;
-- (Politika yok = anon ve authenticated hiçbir şey okuyamaz/yazamaz)
revoke all on public.comment_rate_limit from anon, authenticated;

create or replace function public.comment_rate_limit_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  headers json := nullif(current_setting('request.headers', true), '')::json;
  ip      text := split_part(coalesce(headers ->> 'x-forwarded-for', headers ->> 'x-real-ip', 'bilinmiyor'), ',', 1);
  hashed  text := encode(sha256(convert_to('efeninanilari:' || btrim(ip), 'UTF8')), 'hex');
  recent  int;
begin
  if public.is_admin() then
    return new;
  end if;

  delete from public.comment_rate_limit where created_at < now() - interval '1 day';

  select count(*) into recent
  from public.comment_rate_limit
  where ip_hash = hashed
    and created_at > now() - interval '10 minutes';

  if recent >= 3 then
    raise exception 'Çok fazla yorum gönderildi, lütfen biraz sonra tekrar dene.'
      using errcode = 'P0001';
  end if;

  insert into public.comment_rate_limit (ip_hash) values (hashed);
  return new;
end;
$$;

drop trigger if exists comments_rate_limit on public.comments;
create trigger comments_rate_limit
  before insert on public.comments
  for each row execute function public.comment_rate_limit_check();


-- ---------------------------------------------------------------------
-- 5. Fotoğraflar ve videolar: herkes görür, sadece admin değiştirir
-- ---------------------------------------------------------------------
create policy "Fotoğraflar herkese açık"
  on public.photos for select to anon, authenticated using (true);
create policy "Sadece admin fotoğraf ekler"
  on public.photos for insert to authenticated with check (public.is_admin());
create policy "Sadece admin fotoğraf günceller"
  on public.photos for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "Sadece admin fotoğraf siler"
  on public.photos for delete to authenticated using (public.is_admin());

create policy "Videolar herkese açık"
  on public.videos for select to anon, authenticated using (true);
create policy "Sadece admin video ekler"
  on public.videos for insert to authenticated with check (public.is_admin());
create policy "Sadece admin video günceller"
  on public.videos for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "Sadece admin video siler"
  on public.videos for delete to authenticated using (public.is_admin());


-- ---------------------------------------------------------------------
-- 6. Storage (photos ve videos bucket'ları)
--    Bu iki bucket'ı ilgilendiren eski politikalar silinir; diğer
--    bucket'lara dokunulmaz. Bucket'lar public olduğu için dosyalar
--    zaten link ile görüntülenebilir; burada yükleme ve silme kısıtlanır.
-- ---------------------------------------------------------------------
do $$
declare
  p record;
begin
  for p in
    select policyname
    from pg_policies
    where schemaname = 'storage'
      and tablename = 'objects'
      and (coalesce(qual, '') ~ '''(photos|videos)'''
           or coalesce(with_check, '') ~ '''(photos|videos)''')
  loop
    execute format('drop policy %I on storage.objects', p.policyname);
  end loop;
end $$;

create policy "Anı medyası herkese açık"
  on storage.objects for select
  to anon, authenticated
  using (bucket_id in ('photos', 'videos'));

create policy "Sadece admin medya yükler"
  on storage.objects for insert
  to authenticated
  with check (bucket_id in ('photos', 'videos') and public.is_admin());

create policy "Sadece admin medya günceller"
  on storage.objects for update
  to authenticated
  using (bucket_id in ('photos', 'videos') and public.is_admin())
  with check (bucket_id in ('photos', 'videos') and public.is_admin());

create policy "Sadece admin medya siler"
  on storage.objects for delete
  to authenticated
  using (bucket_id in ('photos', 'videos') and public.is_admin());


-- =====================================================================
-- 7. Kendini admin yap (e-postanı yazıp SADECE bu satırları çalıştır).
--    Ardından sitede çıkış yapıp tekrar giriş yap; yeni yetki ancak
--    yeni oturumda geçerli olur.
-- =====================================================================
-- update auth.users
-- set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"is_admin": true}'::jsonb
-- where email = 'SENIN-EPOSTAN@ornek.com';
--
-- Eski, güvensiz user_metadata bayrağını temizlemek için:
-- update auth.users
-- set raw_user_meta_data = raw_user_meta_data - 'is_admin'
-- where raw_user_meta_data ? 'is_admin';
