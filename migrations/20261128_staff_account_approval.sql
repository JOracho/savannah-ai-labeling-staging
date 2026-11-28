-- Staff account approval gate for Savannah AI Labeling.
-- Existing accounts remain active. Staff portal sign-ins request a staff role,
-- then the account owner is moved to pending until an administrator activates it.

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS account_status text NOT NULL DEFAULT 'active';

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS requested_role text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND conname = 'profiles_account_status_check'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_account_status_check
      CHECK (account_status IN ('pending', 'active', 'suspended'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND conname = 'profiles_requested_role_check'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_requested_role_check
      CHECK (requested_role IS NULL OR requested_role IN ('annotator', 'reviewer', 'team_lead'));
  END IF;
END $$;

-- Inactive profiles have no application role for RLS policy checks.
CREATE OR REPLACE FUNCTION private.current_app_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $$
  SELECT p.role
  FROM public.profiles p
  WHERE p.id = auth.uid()
    AND p.account_status = 'active'
$$;

-- Users may request a staff role once, but cannot activate themselves,
-- change their assigned role, or remove themselves from the pending queue.
CREATE OR REPLACE FUNCTION private.guard_profile_role_change()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'public', 'private', 'auth'
AS $$
BEGIN
  IF private.is_admin() THEN
    RETURN NEW;
  END IF;

  IF NEW.role IS DISTINCT FROM OLD.role THEN
    RAISE EXCEPTION 'Only a Savannah administrator can change account roles'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.account_status IS DISTINCT FROM OLD.account_status
     AND NOT (
       auth.uid() = OLD.id
       AND OLD.account_status = 'active'
       AND NEW.account_status = 'pending'
       AND NEW.requested_role IN ('annotator', 'reviewer', 'team_lead')
     ) THEN
    RAISE EXCEPTION 'Only a Savannah administrator can activate or suspend accounts'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.requested_role IS DISTINCT FROM OLD.requested_role
     AND NOT (
       auth.uid() = OLD.id
       AND OLD.requested_role IS NULL
       AND OLD.account_status = 'active'
       AND NEW.account_status = 'pending'
       AND NEW.requested_role IN ('annotator', 'reviewer', 'team_lead')
     ) THEN
    RAISE EXCEPTION 'Requested staff roles can only be submitted during registration'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_guard_role_change ON public.profiles;

CREATE TRIGGER profiles_guard_role_change
BEFORE UPDATE OF role, account_status, requested_role
ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION private.guard_profile_role_change();

-- Existing administrator role-assignment control also activates the account.
CREATE OR REPLACE FUNCTION public.admin_set_profile_role(
  target_user_id uuid,
  new_role text
)
RETURNS public.profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  updated_profile public.profiles;
BEGIN
  IF NOT private.is_admin() THEN
    RAISE EXCEPTION 'Administrator access is required'
      USING ERRCODE = '42501';
  END IF;

  IF new_role NOT IN ('client', 'annotator', 'reviewer', 'team_lead', 'admin') THEN
    RAISE EXCEPTION 'Invalid application role'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.profiles
  SET role = new_role,
      account_status = 'active',
      requested_role = NULL,
      updated_at = now()
  WHERE id = target_user_id
  RETURNING * INTO updated_profile;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Profile not found'
      USING ERRCODE = 'P0002';
  END IF;

  RETURN updated_profile;
END;
$$;
