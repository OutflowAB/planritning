-- Schema for a FRESH Supabase project, e.g. the separate demo instance App Review logs in to.
-- Run it once in that project's SQL editor. Do NOT run it on production, which already has these
-- tables and gets its changes from the dated files in this folder.
--
-- Reconstructed from the production schema (read through the REST API) plus the dated migrations
-- here, because the original "create table uploaded_images" was never saved in this folder.
-- Not yet run against a real project: read the result of the first run, and the app's
-- /api/images, /api/blank-floorplan and /skannare page, before relying on it.
--
-- The app talks to Supabase only from the server with the service-role key, so row-level
-- security is switched on with no policies (anon gets nothing), as in 2026-09-09-lock-down-anon.sql.

create table if not exists public.uploaded_images (
  id bigint generated always as identity primary key,
  file_name text not null,
  file_path text not null,
  file_size bigint not null,
  mime_type text,
  created_at timestamptz not null default now(),
  source_upload_id bigint references public.uploaded_images(id) on delete cascade,
  saved_at timestamptz,
  source_url text,
  label text,
  floor_label text
);

create index if not exists idx_uploaded_images_source_upload_id
  on public.uploaded_images(source_upload_id);
create index if not exists idx_uploaded_images_saved_at
  on public.uploaded_images(saved_at desc)
  where saved_at is not null;

-- Generated plans point at their source upload, except blank and scanned plans (generated/blank-).
alter table public.uploaded_images
  add constraint uploaded_images_generated_requires_source_chk
  check (
    file_path not like 'generated/%'
    or file_path like 'generated/blank-%'
    or source_upload_id is not null
  ) not valid;

create table if not exists public.generation_reviews (
  id bigint generated always as identity primary key,
  image_id bigint,
  file_path text not null,
  decision text not null check (decision in ('approved', 'rejected')),
  comment text,
  created_at timestamptz not null default now()
);
create index if not exists idx_generation_reviews_image_id
  on public.generation_reviews(image_id);
create index if not exists idx_generation_reviews_created_at
  on public.generation_reviews(created_at desc);

create table if not exists public.floor_plan_documents (
  id bigint generated always as identity primary key,
  image_id bigint not null,
  file_path text not null,
  document jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  raw_scan jsonb,
  source_document jsonb,
  unique (image_id, file_path)
);
create index if not exists idx_floor_plan_documents_image_id
  on public.floor_plan_documents(image_id);
create index if not exists idx_floor_plan_documents_updated_at
  on public.floor_plan_documents(updated_at desc);

alter table public.uploaded_images enable row level security;
alter table public.generation_reviews enable row level security;
alter table public.floor_plan_documents enable row level security;

-- The private bucket every upload, plan and scan goes into (lib/supabase-server.ts BUCKET_NAME).
insert into storage.buckets (id, name, public)
values ('planritningar', 'planritningar', false)
on conflict (id) do nothing;
