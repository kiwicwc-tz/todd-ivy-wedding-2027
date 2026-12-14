-- ============================================================================
-- Todd & Ivy 2027 Wedding Invitation - Supabase Setup Script
-- 請貼到 Supabase Dashboard -> SQL Editor -> New query，按 Run 執行一次即可。
-- ============================================================================

-- 1. 網站設定（主視覺照片、輪播照片清單、家宴名單、活動資訊、Zoom、相簿、收款、中英文案）
create table if not exists public.wedding_settings (
  id text primary key default 'main' check (id = 'main'),
  config jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

-- 2. 賓客出席回覆（RSVP）
create table if not exists public.wedding_rsvps (
  id text primary key,
  filler_name text not null,
  role text not null,
  attend_banquet boolean not null default false,
  attend_tea boolean not null default false,
  guest_count integer not null default 1 check (guest_count > 0),
  companions jsonb not null default '[]'::jsonb,
  dietary text not null default '',
  created_at_label text not null default '',
  created_at timestamptz not null default now()
);

-- 3. 親友祝福留言
create table if not exists public.wedding_blessings (
  id text primary key,
  name text not null,
  message text not null,
  is_public boolean not null default true,
  is_hidden boolean not null default false,
  created_at_label text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists idx_wedding_blessings_public
  on public.wedding_blessings (created_at desc)
  where is_public = true and is_hidden = false;

-- 4. 願望清單商品
create table if not exists public.wedding_wishlist_items (
  id text primary key,
  name_zh text not null,
  name_en text not null default '',
  url text not null default '',
  target_amount integer not null default 1000 check (target_amount > 0),
  current_amount integer not null default 0 check (current_amount >= 0),
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

-- 5. 願望清單贊助紀錄
create table if not exists public.wedding_contributions (
  id text primary key,
  item_id text not null references public.wedding_wishlist_items(id) on delete cascade,
  item_name text not null,
  giver_name text not null,
  amount integer not null check (amount > 0),
  created_at_label text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists idx_wedding_contributions_item_id
  on public.wedding_contributions (item_id);

-- 6. 賓客送出贊助時，自動安全累加該願望商品的已集資金額（不需開放 anon 直接改寫商品表）
create or replace function public.increment_wishlist_amount()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.wedding_wishlist_items
  set current_amount = current_amount + new.amount
  where id = new.item_id;
  return new;
end;
$$;

revoke all on function public.increment_wishlist_amount() from public;

drop trigger if exists trg_wedding_contributions_increment on public.wedding_contributions;
create trigger trg_wedding_contributions_increment
  after insert on public.wedding_contributions
  for each row
  execute function public.increment_wishlist_amount();

-- 7. 明確授予 Data API 角色權限並啟用所有資料表 RLS
grant usage on schema public to anon, authenticated;
grant select on public.wedding_settings to anon, authenticated;
grant insert, update on public.wedding_settings to authenticated;

grant insert on public.wedding_rsvps to anon, authenticated;
grant select, delete on public.wedding_rsvps to authenticated;

grant select, insert on public.wedding_blessings to anon, authenticated;
grant update, delete on public.wedding_blessings to authenticated;

grant select on public.wedding_wishlist_items to anon, authenticated;
grant insert, update, delete on public.wedding_wishlist_items to authenticated;

grant insert on public.wedding_contributions to anon, authenticated;
grant select, delete on public.wedding_contributions to authenticated;

alter table public.wedding_settings enable row level security;
alter table public.wedding_rsvps enable row level security;
alter table public.wedding_blessings enable row level security;
alter table public.wedding_wishlist_items enable row level security;
alter table public.wedding_contributions enable row level security;

-- RLS: wedding_settings（所有人可讀；僅登入管理者可寫）
drop policy if exists "Public can read wedding settings" on public.wedding_settings;
create policy "Public can read wedding settings"
  on public.wedding_settings for select
  to anon, authenticated
  using (true);

drop policy if exists "Admin can insert wedding settings" on public.wedding_settings;
create policy "Admin can insert wedding settings"
  on public.wedding_settings for insert
  to authenticated
  with check (id = 'main');

drop policy if exists "Admin can update wedding settings" on public.wedding_settings;
create policy "Admin can update wedding settings"
  on public.wedding_settings for update
  to authenticated
  using (id = 'main')
  with check (id = 'main');

-- RLS: wedding_rsvps（所有人可送出；僅登入管理者可查看與刪除，保護賓客隱私）
drop policy if exists "Anyone can submit RSVP" on public.wedding_rsvps;
create policy "Anyone can submit RSVP"
  on public.wedding_rsvps for insert
  to anon, authenticated
  with check (guest_count > 0);

drop policy if exists "Admin can view RSVPs" on public.wedding_rsvps;
create policy "Admin can view RSVPs"
  on public.wedding_rsvps for select
  to authenticated
  using (true);

drop policy if exists "Admin can delete RSVPs" on public.wedding_rsvps;
create policy "Admin can delete RSVPs"
  on public.wedding_rsvps for delete
  to authenticated
  using (true);

-- RLS: wedding_blessings（訪客僅可讀公開未隱藏留言；所有人可新增；僅管理者可全看、隱藏、刪除）
drop policy if exists "Public can view visible blessings" on public.wedding_blessings;
create policy "Public can view visible blessings"
  on public.wedding_blessings for select
  to anon
  using (is_public = true and is_hidden = false);

drop policy if exists "Admin can view all blessings" on public.wedding_blessings;
create policy "Admin can view all blessings"
  on public.wedding_blessings for select
  to authenticated
  using (true);

drop policy if exists "Anyone can insert blessings" on public.wedding_blessings;
create policy "Anyone can insert blessings"
  on public.wedding_blessings for insert
  to anon, authenticated
  with check (is_hidden = false);

drop policy if exists "Admin can update blessings" on public.wedding_blessings;
create policy "Admin can update blessings"
  on public.wedding_blessings for update
  to authenticated
  using (true)
  with check (true);

drop policy if exists "Admin can delete blessings" on public.wedding_blessings;
create policy "Admin can delete blessings"
  on public.wedding_blessings for delete
  to authenticated
  using (true);

-- RLS: wedding_wishlist_items（所有人可看；僅管理者可新增／修改／刪除）
drop policy if exists "Anyone can view wishlist items" on public.wedding_wishlist_items;
create policy "Anyone can view wishlist items"
  on public.wedding_wishlist_items for select
  to anon, authenticated
  using (true);

drop policy if exists "Admin can insert wishlist items" on public.wedding_wishlist_items;
create policy "Admin can insert wishlist items"
  on public.wedding_wishlist_items for insert
  to authenticated
  with check (true);

drop policy if exists "Admin can update wishlist items" on public.wedding_wishlist_items;
create policy "Admin can update wishlist items"
  on public.wedding_wishlist_items for update
  to authenticated
  using (true)
  with check (true);

drop policy if exists "Admin can delete wishlist items" on public.wedding_wishlist_items;
create policy "Admin can delete wishlist items"
  on public.wedding_wishlist_items for delete
  to authenticated
  using (true);

-- RLS: wedding_contributions（所有人可送出贊助；僅管理者可查看與刪除）
drop policy if exists "Anyone can insert contributions" on public.wedding_contributions;
create policy "Anyone can insert contributions"
  on public.wedding_contributions for insert
  to anon, authenticated
  with check (amount > 0);

drop policy if exists "Admin can view contributions" on public.wedding_contributions;
create policy "Admin can view contributions"
  on public.wedding_contributions for select
  to authenticated
  using (true);

drop policy if exists "Admin can delete contributions" on public.wedding_contributions;
create policy "Admin can delete contributions"
  on public.wedding_contributions for delete
  to authenticated
  using (true);

-- 8. 建立照片專用公開 Storage Bucket（wedding-photos）
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'wedding-photos',
  'wedding-photos',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
on conflict (id) do update
  set public = true,
      file_size_limit = 5242880,
      allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'image/gif'];

drop policy if exists "Public can view wedding photos" on storage.objects;
create policy "Public can view wedding photos"
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'wedding-photos');

drop policy if exists "Admin can upload wedding photos" on storage.objects;
create policy "Admin can upload wedding photos"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'wedding-photos');

drop policy if exists "Admin can update wedding photos" on storage.objects;
create policy "Admin can update wedding photos"
  on storage.objects for update
  to authenticated
  using (bucket_id = 'wedding-photos')
  with check (bucket_id = 'wedding-photos');

drop policy if exists "Admin can delete wedding photos" on storage.objects;
create policy "Admin can delete wedding photos"
  on storage.objects for delete
  to authenticated
  using (bucket_id = 'wedding-photos');

-- 9. 寫入預設願望清單與範例祝福（若已存在則跳過，重複執行也安全）
insert into public.wedding_wishlist_items (id, name_zh, name_en, url, target_amount, current_amount, sort_order)
values
  ('wl-1', '全自動義式咖啡機', 'Automatic Espresso Machine', 'https://www.google.com/search?q=espresso+machine', 20000, 8000, 1),
  ('wl-2', '智慧掃拖機器人', 'Smart Robot Vacuum & Mop', 'https://www.google.com/search?q=robot+vacuum', 15000, 3500, 2)
on conflict (id) do nothing;

insert into public.wedding_blessings (id, name, message, is_public, is_hidden, created_at_label)
values
  ('bl-sample-1', '好友小安', '祝福啟維與艾瑋攜手同行，未來的每一天都像春日花園一樣溫暖幸福！', true, false, '2026-12-01 10:00'),
  ('bl-sample-2', 'Grace & Daniel', 'Wishing Todd & Ivy a lifetime filled with love, laughter, and joyful moments together!', true, false, '2026-12-05 15:30')
on conflict (id) do nothing;
