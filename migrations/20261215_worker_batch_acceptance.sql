-- Record explicit worker acceptance of each funded batch's written terms.
CREATE TABLE public.worker_batch_acceptances (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  worker_batch_id uuid NOT NULL REFERENCES public.worker_batches(id) ON DELETE RESTRICT,
  worker_user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE RESTRICT,
  terms_version text NOT NULL DEFAULT '2026-12-15-v1',
  terms_snapshot jsonb NOT NULL CHECK (jsonb_typeof(terms_snapshot) = 'object'),
  accepted_by uuid NOT NULL REFERENCES neon_auth."user"(id),
  accepted_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(worker_batch_id,worker_user_id)
);
CREATE INDEX worker_batch_acceptances_worker_idx ON public.worker_batch_acceptances(worker_user_id,accepted_at DESC);
ALTER TABLE public.worker_batch_acceptances ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT ON public.worker_batch_acceptances TO authenticated;
CREATE POLICY worker_batch_acceptances_select_scope ON public.worker_batch_acceptances
FOR SELECT TO authenticated
USING (private.is_admin() OR (private.current_app_role()='annotator' AND worker_user_id=auth.uid()));
CREATE POLICY worker_batch_acceptances_worker_insert ON public.worker_batch_acceptances
FOR INSERT TO authenticated
WITH CHECK (
  private.current_app_role()='annotator'
  AND worker_user_id=auth.uid()
  AND accepted_by=auth.uid()
  AND EXISTS (
    SELECT 1 FROM public.worker_batches b
    JOIN public.project_assignments a ON a.id=b.assignment_id
    WHERE b.id=worker_batch_acceptances.worker_batch_id
      AND a.annotator_user_id=auth.uid()
      AND b.funding_status='secured'
      AND b.batch_status IN ('open','in_progress')
  )
);

CREATE OR REPLACE FUNCTION private.guard_assignment_funded_work()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
BEGIN
  IF NEW.assignment_status IN ('accepted','in_progress')
     AND NEW.assignment_status IS DISTINCT FROM OLD.assignment_status
     AND NOT EXISTS (
       SELECT 1 FROM public.worker_batches b
       JOIN public.worker_batch_acceptances ba ON ba.worker_batch_id=b.id
       WHERE b.assignment_id=NEW.id
         AND ba.worker_user_id=NEW.annotator_user_id
         AND b.funding_status='secured'
         AND b.batch_status IN ('open','in_progress')
     ) THEN
    RAISE EXCEPTION 'This assignment is not ready. Accept the funded batch terms before starting work.';
  END IF;
  RETURN NEW;
END;
$$;
