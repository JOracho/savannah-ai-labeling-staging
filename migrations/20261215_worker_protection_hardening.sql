-- Harden worker controls: lock accepted batch terms, funding evidence and approved payment amounts.

REVOKE UPDATE ON public.worker_batch_funding FROM authenticated;
DROP POLICY IF EXISTS worker_batch_funding_admin_all ON public.worker_batch_funding;
CREATE POLICY worker_batch_funding_admin_select ON public.worker_batch_funding
FOR SELECT TO authenticated USING (private.is_admin());
CREATE POLICY worker_batch_funding_admin_insert ON public.worker_batch_funding
FOR INSERT TO authenticated WITH CHECK (private.is_admin() AND confirmed_by=auth.uid());

CREATE OR REPLACE FUNCTION private.guard_worker_batch_funding()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
BEGIN
  IF TG_OP='UPDATE' AND EXISTS (
    SELECT 1 FROM public.worker_batch_acceptances a WHERE a.worker_batch_id=OLD.id
  ) AND
  (NEW.project_id,NEW.assignment_id,NEW.batch_code,NEW.work_type,NEW.description,
   NEW.assigned_units,NEW.unit_label,NEW.rate_per_unit,NEW.currency,
   NEW.transport_allowance,NEW.data_allowance,NEW.review_due_at,NEW.worker_due_at)
  IS DISTINCT FROM
  (OLD.project_id,OLD.assignment_id,OLD.batch_code,OLD.work_type,OLD.description,
   OLD.assigned_units,OLD.unit_label,OLD.rate_per_unit,OLD.currency,
   OLD.transport_allowance,OLD.data_allowance,OLD.review_due_at,OLD.worker_due_at) THEN
    RAISE EXCEPTION 'These batch terms have already been accepted. Create a new batch and obtain fresh acceptance for any change.';
  END IF;
  IF NEW.funding_status = 'secured' AND NOT EXISTS (
    SELECT 1 FROM public.worker_batch_funding f WHERE f.worker_batch_id = NEW.id
  ) THEN
    RAISE EXCEPTION 'Funding must be recorded before a batch can be marked secured.';
  END IF;
  IF NEW.batch_status IN ('open','in_progress','submitted','under_review','approved')
     AND NEW.funding_status <> 'secured' THEN
    RAISE EXCEPTION 'A worker batch cannot open or proceed until funding is secured.';
  END IF;
  IF NEW.batch_status <> 'draft' AND NEW.batch_status <> 'cancelled' AND NEW.worker_due_at IS NULL THEN
    RAISE EXCEPTION 'Set the worker payment due date before opening a batch.';
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION private.sync_worker_batch_status()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
BEGIN
  UPDATE public.worker_batches
  SET batch_status = CASE
    WHEN NEW.assignment_status = 'in_progress' THEN 'in_progress'
    WHEN NEW.assignment_status = 'submitted' THEN 'submitted'
    WHEN NEW.assignment_status = 'review' THEN 'under_review'
    WHEN NEW.assignment_status = 'approved' THEN 'approved'
    WHEN NEW.assignment_status = 'rework' THEN 'in_progress'
    ELSE batch_status
  END,
  updated_at = now()
  WHERE assignment_id = NEW.id
    AND funding_status = 'secured'
    AND batch_status IN ('open','in_progress','submitted','under_review');
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION private.guard_worker_payment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF OLD.payment_status = 'approved' AND NEW.payment_status NOT IN ('approved','processing','paid') THEN
      RAISE EXCEPTION 'An approved payment cannot be reset or cancelled. Record a separate documented correction.';
    END IF;
    IF OLD.payment_status = 'processing' AND NEW.payment_status NOT IN ('processing','paid') THEN
      RAISE EXCEPTION 'A processing payment can only remain processing or be marked paid.';
    END IF;
    IF OLD.payment_status IN ('paid','cancelled') AND NEW.payment_status IS DISTINCT FROM OLD.payment_status THEN
      RAISE EXCEPTION 'A paid or cancelled payment cannot be silently reopened or reversed.';
    END IF;
    IF OLD.payment_status IN ('approved','processing','paid') AND
       (NEW.assigned_units,NEW.accepted_units,NEW.rejected_units,NEW.rework_units,NEW.rate_per_unit,
        NEW.allowances,NEW.deductions,NEW.currency,NEW.expected_payment_date,NEW.worker_note,
        NEW.approved_by,NEW.approved_at)
       IS DISTINCT FROM
       (OLD.assigned_units,OLD.accepted_units,OLD.rejected_units,OLD.rework_units,OLD.rate_per_unit,
        OLD.allowances,OLD.deductions,OLD.currency,OLD.expected_payment_date,OLD.worker_note,
        OLD.approved_by,OLD.approved_at) THEN
      RAISE EXCEPTION 'Approved payment terms and amounts are locked. Use a separately documented correction.';
    END IF;
    IF OLD.payment_status='paid' AND
       (NEW.paid_at,NEW.payment_reference) IS DISTINCT FROM (OLD.paid_at,OLD.payment_reference) THEN
      RAISE EXCEPTION 'Paid transaction details are immutable.';
    END IF;
  END IF;
  IF NEW.payment_status IN ('approved','processing') AND NEW.expected_payment_date IS NULL THEN
    RAISE EXCEPTION 'Set an expected payment date before approving the payment.';
  END IF;
  IF NEW.payment_status = 'paid' AND (NEW.paid_at IS NULL OR NEW.payment_reference IS NULL OR length(trim(NEW.payment_reference)) = 0) THEN
    RAISE EXCEPTION 'Record the payment date and transaction reference before marking as paid.';
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

NOTIFY pgrst, 'reload schema';
