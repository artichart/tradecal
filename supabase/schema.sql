-- TradeCal · Supabase schema
-- วางทั้งไฟล์ใน Dashboard → SQL Editor → Run (รันซ้ำได้ ไม่ทำข้อมูลหาย)

-- ---------- บัญชี ----------
create table if not exists public.accounts (
  user_id   uuid not null default auth.uid() references auth.users on delete cascade,
  id        text not null,
  name      text not null,
  cur       text not null check (cur in ('USD','THB')),
  created_at timestamptz not null default now(),
  primary key (user_id, id)
);

-- ---------- ไม้ ----------
create table if not exists public.trades (
  user_id   uuid not null default auth.uid() references auth.users on delete cascade,
  id        text not null,
  acc       text not null,
  date      date not null,
  time      text,
  pnl       numeric(12,2) not null,
  -- ฟิลด์วิเคราะห์ (ไม่ใส่ก็ได้)
  system    text check (system in ('garand','v5','manual','surf','trap','moon','judas','cat')),
  session   text check (session in ('asia','eu','ny','other','n30')),
  side      text check (side in ('buy','sell')),
  lot       numeric(6,2),
  entry     numeric(10,2),
  sl        numeric(10,2),
  tp        numeric(10,2),
  outcome   text check (outcome in ('tp','sl','manual','be')),
  followed  boolean,          -- ทำตามระบบ?
  balance_before numeric(12,2),
  note      text default '',
  lesson    text default '',
  img       boolean not null default false,  -- ภาพอยู่ที่ storage: charts/<user_id>/<id>.jpg
  updated_at timestamptz not null default now(),
  primary key (user_id, id),
  foreign key (user_id, acc) references public.accounts (user_id, id) on delete cascade
);
create index if not exists trades_user_date on public.trades (user_id, date);

-- ---------- ค่าตั้ง + เป้า (แถวเดียวต่อคน) ----------
create table if not exists public.prefs (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  goals   jsonb not null default '{}',
  set     jsonb not null default '{}',
  updated_at timestamptz not null default now()
);

-- ---------- RLS: เห็นแค่ของตัวเอง ----------
alter table public.accounts enable row level security;
alter table public.trades   enable row level security;
alter table public.prefs    enable row level security;

drop policy if exists own on public.accounts;
drop policy if exists own on public.trades;
drop policy if exists own on public.prefs;
create policy own on public.accounts for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy own on public.trades   for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy own on public.prefs    for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- ภาพ: bucket ส่วนตัว ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('charts', 'charts', false, 2097152, array['image/jpeg'])
on conflict (id) do nothing;

drop policy if exists charts_own on storage.objects;
create policy charts_own on storage.objects for all to authenticated
  using (bucket_id = 'charts' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'charts' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------- ★ 9 พ.ย. 69 บันทึกอารมณ์ ก่อน/ระหว่าง/หลังเข้าไม้ (รันซ้ำได้) ----------
alter table public.trades add column if not exists feel_before text default '';
alter table public.trades add column if not exists feel_during text default '';
alter table public.trades add column if not exists feel_after  text default '';

-- ★ 13 พ.ย. 69 เพิ่มระบบ BTG (surf/trap) — ตารางที่สร้างไปแล้วต้องรันคู่นี้ใน SQL Editor:
-- alter table public.trades drop constraint if exists trades_system_check;
-- alter table public.trades add constraint trades_system_check check (system in ('garand','v5','manual','surf','trap'));

-- ★ 19 พ.ย. 69 เพิ่มระบบ 🌙 0030 (moon) · 🪤 หลอกแดก (judas) · ช่วงเวลาตีครึ่ง (n30) — รันใน SQL Editor ครั้งเดียว:
alter table public.trades drop constraint if exists trades_system_check;
alter table public.trades add constraint trades_system_check check (system in ('garand','v5','manual','surf','trap','moon','judas','cat'));
alter table public.trades drop constraint if exists trades_session_check;
alter table public.trades add constraint trades_session_check check (session in ('asia','eu','ny','other','n30'));

-- ---------- ★ 22 พ.ย. 69 โค้ชดูไม้ลูกศิษย์ (อ่านอย่างเดียว · รันซ้ำได้) ----------
-- โค้ชเห็นเฉพาะลูกศิษย์ที่ผูกไว้ในตาราง coach_students · ผูก/เลิกผูกทำใน SQL Editor เท่านั้น (แอปเขียนตารางนี้ไม่ได้)
-- ลูกศิษย์เห็นแถวของตัวเองในตารางนี้ (รู้ว่าใครดูได้) · โค้ชแก้/ลบไม้ลูกศิษย์ไม่ได้ (policy เป็น select อย่างเดียว)
create table if not exists public.coach_students (
  coach_id   uuid not null references auth.users on delete cascade,
  student_id uuid not null references auth.users on delete cascade,
  name       text not null default '',
  primary key (coach_id, student_id)
);
alter table public.coach_students enable row level security;
drop policy if exists cs_read on public.coach_students;
create policy cs_read on public.coach_students for select to authenticated using (coach_id = auth.uid() or student_id = auth.uid());

create or replace function public.is_my_student(s text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.coach_students where coach_id = auth.uid() and student_id::text = s)
$$;

drop policy if exists coach_read on public.accounts;
drop policy if exists coach_read on public.trades;
drop policy if exists coach_read on public.prefs;
create policy coach_read on public.accounts for select to authenticated using (public.is_my_student(user_id::text));
create policy coach_read on public.trades   for select to authenticated using (public.is_my_student(user_id::text));
create policy coach_read on public.prefs    for select to authenticated using (public.is_my_student(user_id::text));
drop policy if exists charts_coach_read on storage.objects;
create policy charts_coach_read on storage.objects for select to authenticated
  using (bucket_id = 'charts' and public.is_my_student((storage.foldername(name))[1]));

-- ผูกลูกศิษย์ (แก้อีเมล 2 จุด + ชื่อเล่น แล้วรัน):
-- insert into public.coach_students (coach_id, student_id, name)
-- select c.id, s.id, 'ชื่อเล่น' from auth.users c, auth.users s
-- where c.email = 'อีเมลโค้ช' and s.email = 'อีเมลลูกศิษย์'
-- on conflict (coach_id, student_id) do update set name = excluded.name;
-- เลิกผูก: delete from public.coach_students where student_id = (select id from auth.users where email = 'อีเมลลูกศิษย์');

-- ---------- 29 พ.ย. 69: บัญชีหน่วย R (+1R / −1R) ----------
alter table public.accounts drop constraint if exists accounts_cur_check;
alter table public.accounts add constraint accounts_cur_check check (cur in ('USD','THB','R'));

-- ---------- ★ 18 ธ.ค. 69 เพิ่มระบบ 🐈 Numchok (cat) — รันใน SQL Editor ครั้งเดียว (รันซ้ำได้) ----------
alter table public.trades drop constraint if exists trades_system_check;
alter table public.trades add constraint trades_system_check check (system in ('garand','v5','manual','surf','trap','moon','judas','cat'));
