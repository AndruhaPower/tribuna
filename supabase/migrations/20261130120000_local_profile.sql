-- Профиль только на устройстве (D44): данные пользователей на сервере больше не храним (152-ФЗ — не быть оператором ПДн).
-- Удаляет таблицы профиля (D31), политики фото (D43), всех пользователей Auth и журнал Auth (в нём почта и IP).
-- Пустое хранилище avatars SQL не удалить (триггер protect_buckets_delete) — удалить в Dashboard → Storage.

drop table if exists public.bookmarks, public.podcast_subscriptions, public.listening_progress;
drop function if exists public.listening_progress_keep_latest();

drop policy if exists avatars_select_own on storage.objects;
drop policy if exists avatars_insert_own on storage.objects;
drop policy if exists avatars_update_own on storage.objects;
drop policy if exists avatars_delete_own on storage.objects;

-- identities, sessions, refresh_tokens и прочее уходят каскадом.
delete from auth.users;
delete from auth.audit_log_entries;
