-- Browsing by governorate then area, and counting bookings per area, only works
-- if an area is one row and not a string. "مدينة نصر" typed six ways is six
-- different pages and six different counts.
create table if not exists public.governorates (
  id serial primary key,
  name_ar text not null unique,
  slug text not null unique,
  sort_order int not null default 100
);

create table if not exists public.areas (
  id serial primary key,
  governorate_id int not null references public.governorates(id) on delete cascade,
  name_ar text not null,
  slug text not null,
  unique (governorate_id, name_ar),
  unique (governorate_id, slug)
);

alter table public.doctors add column if not exists governorate_id int references public.governorates(id);
alter table public.doctors add column if not exists area_id int references public.areas(id);

alter table public.governorates enable row level security;
alter table public.areas enable row level security;
drop policy if exists "Places are public" on public.governorates;
create policy "Places are public" on public.governorates for select to anon, authenticated using (true);
drop policy if exists "Areas are public" on public.areas;
create policy "Areas are public" on public.areas for select to anon, authenticated using (true);
grant select on public.governorates, public.areas to anon, authenticated;
grant all on public.governorates, public.areas to service_role;
grant usage, select on all sequences in schema public to service_role;

insert into public.governorates (name_ar, slug, sort_order) values
 ('القاهرة','cairo',1),('الجيزة','giza',2),('الإسكندرية','alexandria',3),('القليوبية','qalyubia',4),
 ('الشرقية','sharqia',5),('الدقهلية','dakahlia',6),('البحيرة','beheira',7),('المنوفية','menoufia',8),
 ('الغربية','gharbia',9),('كفر الشيخ','kafr-el-sheikh',10),('دمياط','damietta',11),('بورسعيد','port-said',12),
 ('الإسماعيلية','ismailia',13),('السويس','suez',14),('شمال سيناء','north-sinai',15),('جنوب سيناء','south-sinai',16),
 ('بني سويف','beni-suef',17),('الفيوم','fayoum',18),('المنيا','minya',19),('أسيوط','asyut',20),
 ('سوهاج','sohag',21),('قنا','qena',22),('الأقصر','luxor',23),('أسوان','aswan',24),
 ('البحر الأحمر','red-sea',25),('الوادي الجديد','new-valley',26),('مطروح','matrouh',27)
on conflict (name_ar) do nothing;

insert into public.areas (governorate_id, name_ar, slug)
select g.id, a.name_ar, a.slug
from (values
  ('cairo','مدينة نصر','nasr-city'),('cairo','مصر الجديدة','heliopolis'),('cairo','المعادي','maadi'),
  ('cairo','وسط البلد','downtown'),('cairo','الزمالك','zamalek'),('cairo','شبرا','shubra'),
  ('cairo','حلوان','helwan'),('cairo','التجمع الخامس','fifth-settlement'),('cairo','المقطم','mokattam'),
  ('cairo','عين شمس','ain-shams'),('cairo','العباسية','abbassia'),('cairo','حدائق القبة','hadayek-el-kobba'),
  ('giza','المهندسين','mohandessin'),('giza','الدقي','dokki'),('giza','العجوزة','agouza'),
  ('giza','الهرم','haram'),('giza','فيصل','faisal'),('giza','الشيخ زايد','sheikh-zayed'),
  ('giza','6 أكتوبر','6-october'),('giza','إمبابة','imbaba'),('giza','الوراق','warraq')
) as a(gov_slug, name_ar, slug)
join public.governorates g on g.slug = a.gov_slug
on conflict (governorate_id, name_ar) do nothing;

-- Backfill from the text that exists today, so nothing is lost.
update public.doctors d set governorate_id = g.id
from public.governorates g
where d.governorate_id is null and trim(d.governorate) = g.name_ar;

update public.doctors d set area_id = a.id
from public.areas a
join public.governorates g on g.id = a.governorate_id
where d.area_id is null and d.governorate_id = g.id and trim(d.city) = a.name_ar;
