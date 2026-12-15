-- Savannah worker protection and payment controls (staging)
-- Creates funded-batch gates, worker statements, disputes and immutable status history.

CREATE TABLE public.worker_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  assignment_id uuid NOT NULL REFERENCES public.project_assignments(id) ON DELETE CASCADE,
  batch_code text NOT NULL UNIQUE,
  work_type text NOT NULL CHECK (work_type IN ('production','pilot','training')),
  description text,
  assigned_units numeric(12,2) NOT NULL CHECK (assigned_units > 0),
  unit_label text NOT NULL DEFAULT 'tasks',
  rate_per_unit numeric(14,4) NOT NULL CHECK (rate_per_unit >= 0),
  currency char(3) NOT NULL DEFAULT 'KES',
  transport_allowance numeric(14,2) NOT NULL DEFAULT 0 CHECK (transport_allowance >= 0),
  data_allowance numeric(14,2) NOT NULL DEFAULT 0 CHECK (data_allowance >= 0),
  funding_status text NOT NULL DEFAULT 'unfunded' CHECK (funding_status IN ('unfunded','secured','cancelled')),
  batch_status text NOT NULL DEFAULT 'draft' CHECK (batch_status IN ('draft','open','in_progress','submitted','under_review','approved','cancelled')),
  review_due_at date,
  worker_due_at date,
  created_by uuid NOT NULL REFERENCES neon_auth."user"(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX worker_batches_assignment_idx ON public.worker_batches(assignment_id, created_at DESC);
CREATE INDEX worker_batches_project_idx ON public.worker_batches(project_id, created_at DESC);

CREATE TABLE public.worker_batch_funding (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  worker_batch_id uuid NOT NULL UNIQUE REFERENCES public.worker_batches(id) ON DELETE CASCADE,
  client_payment_reference text NOT NULL,
  funded_amount numeric(14,2) NOT NULL CHECK (funded_amount > 0),
  currency char(3) NOT NULL DEFAULT 'KES',
  confirmed_at timestamptz NOT NULL DEFAULT now(),
  confirmed_by uuid NOT NULL REFERENCES neon_auth."user"(id),
  internal_note text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.worker_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  worker_batch_id uuid NOT NULL REFERENCES public.worker_batches(id) ON DELETE RESTRICT,
  annotator_user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE RESTRICT,
  assigned_units numeric(12,2) NOT NULL CHECK (assigned_units > 0),
  accepted_units numeric(12,2) NOT NULL DEFAULT 0 CHECK (accepted_units >= 0),
  rejected_units numeric(12,2) NOT NULL DEFAULT 0 CHECK (rejected_units >= 0),
  rework_units numeric(12,2) NOT NULL DEFAULT 0 CHECK (rework_units >= 0),
  rate_per_unit numeric(14,4) NOT NULL CHECK (rate_per_unit >= 0),
  gross_amount numeric(14,2) GENERATED ALWAYS AS (round(accepted_units * rate_per_unit, 2)) STORED,
  allowances numeric(14,2) NOT NULL DEFAULT 0 CHECK (allowances >= 0),
  deductions numeric(14,2) NOT NULL DEFAULT 0 CHECK (deductions >= 0),
  net_amount numeric(14,2) GENERATED ALWAYS AS (round(accepted_units * rate_per_unit, 2) + allowances - deductions) STORED,
  currency char(3) NOT NULL DEFAULT 'KES',
  payment_status text NOT NULL DEFAULT 'draft' CHECK (payment_status IN ('draft','approved','processing','paid','cancelled')),
  expected_payment_date date,
  paid_at timestamptz,
  payment_reference text,
  worker_note text,
  finance_note text,
  created_by uuid NOT NULL REFERENCES neon_auth."user"(id),
  approved_by uuid REFERENCES neon_auth."user"(id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(worker_batch_id, annotator_user_id),
  CHECK (accepted_units + rejected_units + rework_units <= assigned_units),
  CHECK (deductions <= round(accepted_units * rate_per_unit, 2) + allowances)
);

CREATE INDEX worker_payments_annotator_idx ON public.worker_payments(annotator_user_id, created_at DESC);
CREATE INDEX worker_payments_status_idx ON public.worker_payments(payment_status, expected_payment_date);

CREATE TABLE public.worker_payment_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id uuid NOT NULL REFERENCES public.worker_payments(id) ON DELETE RESTRICT,
  event_type text NOT NULL CHECK (event_type IN ('created','amounts_updated','status_changed')),
  previous_status text,
  new_status text,
  event_note text,
  actor_user_id uuid REFERENCES neon_auth."user"(id),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX worker_payment_events_payment_idx ON public.worker_payment_events(payment_id, created_at DESC);

CREATE TABLE public.worker_payment_disputes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id uuid NOT NULL REFERENCES public.worker_payments(id) ON DELETE RESTRICT,
  worker_user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE RESTRICT,
  issue text NOT NULL CHECK (length(trim(issue)) > 0),
  dispute_status text NOT NULL DEFAULT 'open' CHECK (dispute_status IN ('open','in_review','resolved','rejected')),
  resolution text,
  resolved_by uuid REFERENCES neon_auth."user"(id),
  resolved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX worker_payment_disputes_worker_idx ON public.worker_payment_disputes(worker_user_id, created_at DESC);

ALTER TABLE public.worker_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.worker_batch_funding ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.worker_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.worker_payment_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.worker_payment_disputes ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE ON public.worker_batches TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.worker_batch_funding TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.worker_payments TO authenticated;
GRANT SELECT ON public.worker_payment_events TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.worker_payment_disputes TO authenticated;

CREATE POLICY worker_batches_select_scope ON public.worker_batches
FOR SELECT TO authenticated
USING (
  private.is_admin()
  OR (private.current_app_role() = 'annotator' AND EXISTS (
    SELECT 1 FROM public.project_assignments a
    WHERE a.id = worker_batches.assignment_id AND a.annotator_user_id = auth.uid()
  ))
);
CREATE POLICY worker_batches_admin_insert ON public.worker_batches
FOR INSERT TO authenticated WITH CHECK (private.is_admin() AND created_by = auth.uid());
CREATE POLICY worker_batches_admin_update ON public.worker_batches
FOR UPDATE TO authenticated USING (private.is_admin()) WITH CHECK (private.is_admin());

CREATE POLICY worker_batch_funding_admin_all ON public.worker_batch_funding
FOR ALL TO authenticated USING (private.is_admin())
WITH CHECK (private.is_admin() AND confirmed_by = auth.uid());

CREATE POLICY worker_payments_select_scope ON public.worker_payments
FOR SELECT TO authenticated
USING (private.is_admin() OR (private.current_app_role() = 'annotator' AND annotator_user_id = auth.uid()));
CREATE POLICY worker_payments_admin_insert ON public.worker_payments
FOR INSERT TO authenticated WITH CHECK (private.is_admin() AND created_by = auth.uid());
CREATE POLICY worker_payments_admin_update ON public.worker_payments
FOR UPDATE TO authenticated USING (private.is_admin()) WITH CHECK (private.is_admin());

CREATE POLICY worker_payment_events_select_scope ON public.worker_payment_events
FOR SELECT TO authenticated
USING (
  private.is_admin()
  OR EXISTS (
    SELECT 1 FROM public.worker_payments p
    WHERE p.id = worker_payment_events.payment_id
      AND p.annotator_user_id = auth.uid()
      AND private.current_app_role() = 'annotator'
  )
);

CREATE POLICY worker_payment_disputes_select_scope ON public.worker_payment_disputes
FOR SELECT TO authenticated
USING (private.is_admin() OR (private.current_app_role() = 'annotator' AND worker_user_id = auth.uid()));
CREATE POLICY worker_payment_disputes_worker_insert ON public.worker_payment_disputes
FOR INSERT TO authenticated
WITH CHECK (
  private.current_app_role() = 'annotator'
  AND worker_user_id = auth.uid()
  AND dispute_status = 'open'
  AND EXISTS (
    SELECT 1 FROM public.worker_payments p
    WHERE p.id = worker_payment_disputes.payment_id AND p.annotator_user_id = auth.uid()
  )
);
CREATE POLICY worker_payment_disputes_admin_update ON public.worker_payment_disputes
FOR UPDATE TO authenticated USING (private.is_admin()) WITH CHECK (private.is_admin());

CREATE OR REPLACE FUNCTION private.guard_worker_batch_funding()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
BEGIN
  IF NEW.funding_status = 'secured' AND NOT EXISTS (
    SELECT 1 FROM public.worker_batch_funding f WHERE f.worker_batch_id = NEW.id
  ) THEN
    RAISE EXCEPTION 'Funding must be recorded before a batch can be marked secured.';
  END IF;
  IF NEW.batch_status IN ('open','in_progress','submitted','under_review','approved')
     AND NEW.funding_status <> 'secured' THEN
    RAISE EXCEPTION 'A worker batch cannot open or proceed until funding is secured.';
  END IF;
  IF NEW.batch_status <> 'draft' AND NEW.worker_due_at IS NULL THEN
    RAISE EXCEPTION 'Set the worker payment due date before opening a batch.';
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

CREATE TRIGGER worker_batches_funding_guard
BEFORE INSERT OR UPDATE ON public.worker_batches
FOR EACH ROW EXECUTE FUNCTION private.guard_worker_batch_funding();

CREATE OR REPLACE FUNCTION private.guard_worker_payment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF OLD.payment_status IN ('approved','processing','paid') AND
       (NEW.accepted_units, NEW.rejected_units, NEW.rework_units, NEW.rate_per_unit, NEW.allowances, NEW.deductions, NEW.currency)
       IS DISTINCT FROM
       (OLD.accepted_units, OLD.rejected_units, OLD.rework_units, OLD.rate_per_unit, OLD.allowances, OLD.deductions, OLD.currency) THEN
      RAISE EXCEPTION 'Approved payment amounts are locked. Use a documented adjustment process.';
    END IF;
    IF OLD.payment_status = 'paid' AND NEW.payment_status <> 'paid' THEN
      RAISE EXCEPTION 'A paid payment cannot be silently reversed.';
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

CREATE TRIGGER worker_payments_guard
BEFORE INSERT OR UPDATE ON public.worker_payments
FOR EACH ROW EXECUTE FUNCTION private.guard_worker_payment();

CREATE OR REPLACE FUNCTION private.record_worker_payment_event()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
DECLARE
  v_event text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_event := 'created';
    INSERT INTO public.worker_payment_events(payment_id,event_type,new_status,event_note,actor_user_id)
    VALUES (NEW.id,v_event,NEW.payment_status,'Payment statement created',auth.uid());
    RETURN NEW;
  END IF;
  IF NEW.payment_status IS DISTINCT FROM OLD.payment_status THEN
    v_event := 'status_changed';
  ELSIF (NEW.accepted_units,NEW.rejected_units,NEW.rework_units,NEW.rate_per_unit,NEW.allowances,NEW.deductions,NEW.currency)
        IS DISTINCT FROM
        (OLD.accepted_units,OLD.rejected_units,OLD.rework_units,OLD.rate_per_unit,OLD.allowances,OLD.deductions,OLD.currency) THEN
    v_event := 'amounts_updated';
  ELSE
    RETURN NEW;
  END IF;
  INSERT INTO public.worker_payment_events(payment_id,event_type,previous_status,new_status,event_note,actor_user_id)
  VALUES (NEW.id,v_event,OLD.payment_status,NEW.payment_status,'Payment record updated',auth.uid());
  RETURN NEW;
END;
$$;

CREATE TRIGGER worker_payment_events_audit
AFTER INSERT OR UPDATE ON public.worker_payments
FOR EACH ROW EXECUTE FUNCTION private.record_worker_payment_event();

CREATE OR REPLACE FUNCTION private.guard_worker_dispute()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog','public','private','auth'
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    NEW.updated_at := now();
    IF NEW.dispute_status IN ('resolved','rejected') AND NEW.resolved_at IS NULL THEN
      NEW.resolved_at := now();
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER worker_payment_disputes_guard
BEFORE UPDATE ON public.worker_payment_disputes
FOR EACH ROW EXECUTE FUNCTION private.guard_worker_dispute();

COMMENT ON TABLE public.worker_batches IS 'Project-specific paid training, pilot and production batches. A batch cannot open before funding is secured.';
COMMENT ON TABLE public.worker_batch_funding IS 'Admin-only evidence that client funds are secured before worker batch activation.';
COMMENT ON TABLE public.worker_payments IS 'Worker payment statements. Approved amounts are locked; paid records require date and transaction reference.';
COMMENT ON TABLE public.worker_payment_events IS 'Append-only payment audit history generated by database triggers.';
COMMENT ON TABLE public.worker_payment_disputes IS 'Worker-submitted payment disputes and admin resolution records.';
