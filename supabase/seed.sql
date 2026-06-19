-- seed.sql
-- Базовые категории услуг. Применяется при `supabase db reset` / вручную.

insert into public.categories (name, slug, icon) values
  ('Сантехника',        'plumbing',         'pipe'),
  ('Электрика',         'electrical',       'bolt'),
  ('Ремонт техники',    'appliance-repair', 'wrench'),
  ('Уборка',            'cleaning',         'broom'),
  ('Кондиционеры',      'hvac',             'snowflake'),
  ('Сборка мебели',     'furniture',        'chair'),
  ('Компьютеры',        'computers',        'laptop'),
  ('Красота и здоровье','beauty',           'scissors')
on conflict (slug) do nothing;
