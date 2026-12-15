-- Savannah worker protection: secure batch and payment RPCs plus assignment gates.

ALTER TABLE public.worker_batches
  ADD CONSTRAINT worker_batches_positive_rate CHECK (rate_per_unit > 0);
ALTER TABLE public.worker_payments
  ADD CONSTRAINT worker_payments_positive_rate CHECK (rate_per_unit > 0);

CREATE OR REPLACE FUNCTION private.guard_assignment_funded_work()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
BEGIN
  IF NEW.assignment_status IN ('accepted','in_progress')
     AND NEW.assignment_status IS DISTINCT FROM OLD.assignment_status
     AND NOT EXISTS (
       SELECT 1 FROM public.worker_batches b
       WHERE b.assignment_id = NEW.id
         AND b.funding_status = 'secured'
         AND b.batch_status IN ('open','in_progress')
     ) THEN
    RAISE EXCEPTION 'This assignment is not ready. Savannah must confirm a funded worker batch before work begins.';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER project_assignment_funded_work_guard
BEFORE UPDATE OF assignment_status ON public.project_assignments
FOR EACH ROW EXECUTE FUNCTION private.guard_assignment_funded_work();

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
    AND batch_status <> 'cancelled';
  RETURN NEW;
END;
$$;

CREATE TRIGGER project_assignment_sync_worker_batch
AFTER UPDATE OF assignment_status ON public.project_assignments
FOR EACH ROW EXECUTE FUNCTION private.sync_worker_batch_status();

CREATE OR REPLACE FUNCTION public.admin_create_funded_worker_batch(
  p_assignment_id uuid,
  p_batch_code text,
  p_work_type text,
  p_description text,
  p_assigned_units numeric,
  p_unit_label text,
  p_rate_per_unit numeric,
  p_currency text,
  p_transport_allowance numeric,
  p_data_allowance numeric,
  p_review_due_at date,
  p_worker_due_at date,
  p_client_payment_reference text,
  p_funded_amount numeric,
  p_internal_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
DECLARE
  v_project_id uuid;
  v_batch_id uuid;
  v_minimum_funding numeric(14,2);
BEGIN
  IF auth.uid() IS NULL OR NOT private.is_admin() THEN
    RAISE EXCEPTION 'Administrator access is required.';
  END IF;
  IF p_work_type NOT IN ('production','pilot','training') THEN
    RAISE EXCEPTION 'Choose production, pilot or training.';
  END IF;
  IF p_assigned_units <= 0 OR p_rate_per_unit <= 0 OR p_worker_due_at IS NULL THEN
    RAISE EXCEPTION 'Units, a positive worker rate and payment due date are required.';
  END IF;
  IF length(trim(coalesce(p_batch_code,''))) = 0 OR length(trim(coalesce(p_client_payment_reference,''))) = 0 THEN
    RAISE EXCEPTION 'A batch code and funding reference are required.';
  END IF;
  SELECT project_id INTO v_project_id
  FROM public.project_assignments
  WHERE id = p_assignment_id;
  IF v_project_id IS NULL THEN
    RAISE EXCEPTION 'The selected assignment could not be found.';
  END IF;
  v_minimum_funding := round(p_assigned_units * p_rate_per_unit,2)
    + coalesce(p_transport_allowance,0) + coalesce(p_data_allowance,0);
  IF p_funded_amount < v_minimum_funding THEN
    RAISE EXCEPTION 'Confirmed project funding must at least cover the worker batch compensation and allowances (%).', v_minimum_funding;
  END IF;

  INSERT INTO public.worker_batches(
    project_id,assignment_id,batch_code,work_type,description,assigned_units,unit_label,
    rate_per_unit,currency,transport_allowance,data_allowance,funding_status,batch_status,
    review_due_at,worker_due_at,created_by
  ) VALUES (
    v_project_id,p_assignment_id,trim(p_batch_code),p_work_type,nullif(trim(coalesce(p_description,'')),''),
    p_assigned_units,coalesce(nullif(trim(p_unit_label),''),'tasks'),p_rate_per_unit,
    upper(coalesce(nullif(trim(p_currency),''),'KES')),coalesce(p_transport_allowance,0),
    coalesce(p_data_allowance,0),'unfunded','draft',p_review_due_at,p_worker_due_at,auth.uid()
  ) RETURNING id INTO v_batch_id;

  INSERT INTO public.worker_batch_funding(
    worker_batch_id,client_payment_reference,funded_amount,currency,confirmed_by,internal_note
  ) VALUES (
    v_batch_id,trim(p_client_payment_reference),p_funded_amount,
    upper(coalesce(nullif(trim(p_currency),''),'KES')),auth.uid(),p_internal_note
  );

  UPDATE public.worker_batches
  SET funding_status='secured',batch_status='open',updated_at=now()
  WHERE id=v_batch_id;

  RETURN v_batch_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_create_funded_worker_batch(uuid,text,text,text,numeric,text,numeric,text,numeric,numeric,date,date,text,numeric,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_create_funded_worker_batch(uuid,text,text,text,numeric,text,numeric,text,numeric,numeric,date,date,text,numeric,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_create_worker_payment_statement(
  p_worker_batch_id uuid,
  p_accepted_units numeric,
  p_rejected_units numeric,
  p_rework_units numeric,
  p_allowances numeric DEFAULT NULL,
  p_deductions numeric DEFAULT 0,
  p_expected_payment_date date DEFAULT NULL,
  p_worker_note text DEFAULT NULL,
  p_finance_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
DECLARE
  v_batch public.worker_batches%ROWTYPE;
  v_annotator_id uuid;
  v_assignment_status text;
  v_payment_id uuid;
  v_allowances numeric(14,2);
BEGIN
  IF auth.uid() IS NULL OR NOT private.is_admin() THEN
    RAISE EXCEPTION 'Administrator access is required.';
  END IF;
  SELECT b.* INTO v_batch
  FROM public.worker_batches b
  WHERE b.id=p_worker_batch_id;
  IF v_batch.id IS NULL THEN
    RAISE EXCEPTION 'The worker batch could not be found.';
  END IF;
  SELECT a.annotator_user_id, a.assignment_status
  INTO v_annotator_id, v_assignment_status
  FROM public.project_assignments a
  WHERE a.id=v_batch.assignment_id;
  IF v_batch.funding_status <> 'secured' OR v_batch.batch_status <> 'approved' OR v_assignment_status <> 'approved' THEN
    RAISE EXCEPTION 'A payment statement can only be issued after funded work has passed review and been approved.';
  END IF;
  IF p_expected_payment_date IS NULL THEN
    RAISE EXCEPTION 'Set the expected payment date.';
  END IF;
  IF p_accepted_units < 0 OR p_rejected_units < 0 OR p_rework_units < 0
     OR p_accepted_units + p_rejected_units + p_rework_units > v_batch.assigned_units THEN
    RAISE EXCEPTION 'Accepted, rejected and rework units must be valid and cannot exceed the assigned quantity.';
  END IF;
  v_allowances := coalesce(p_allowances,v_batch.transport_allowance + v_batch.data_allowance);

  INSERT INTO public.worker_payments(
    worker_batch_id,annotator_user_id,assigned_units,accepted_units,rejected_units,rework_units,
    rate_per_unit,allowances,deductions,currency,payment_status,expected_payment_date,
    worker_note,finance_note,created_by,approved_by,approved_at
  ) VALUES (
    v_batch.id,v_annotator_id,v_batch.assigned_units,p_accepted_units,p_rejected_units,p_rework_units,
    v_batch.rate_per_unit,v_allowances,coalesce(p_deductions,0),v_batch.currency,'approved',
    p_expected_payment_date,p_worker_note,p_finance_note,auth.uid(),auth.uid(),now()
  ) RETURNING id INTO v_payment_id;
  RETURN v_payment_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_create_worker_payment_statement(uuid,numeric,numeric,numeric,numeric,numeric,date,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_create_worker_payment_statement(uuid,numeric,numeric,numeric,numeric,numeric,date,text,text) TO authenticated;
