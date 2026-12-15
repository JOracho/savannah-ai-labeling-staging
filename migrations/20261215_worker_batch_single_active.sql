-- Prevent opening multiple live batches for one assignment and reject closed assignments.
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
  v_assignment_status text;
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
  SELECT project_id,assignment_status INTO v_project_id,v_assignment_status
  FROM public.project_assignments WHERE id=p_assignment_id;
  IF v_project_id IS NULL THEN
    RAISE EXCEPTION 'The selected assignment could not be found.';
  END IF;
  IF v_assignment_status NOT IN ('assigned','accepted','in_progress','rework') THEN
    RAISE EXCEPTION 'A new batch can only be opened for an assignment that is awaiting or actively receiving work.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.worker_batches
    WHERE assignment_id=p_assignment_id
      AND batch_status IN ('open','in_progress','submitted','under_review')
  ) THEN
    RAISE EXCEPTION 'This assignment already has an active or submitted batch. Complete its review before opening another batch.';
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
