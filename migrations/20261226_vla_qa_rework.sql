-- VLA QA rework support: assigned annotator access, reviewer feedback, and audit events.
ALTER TABLE public.vla_annotation_documents
  ADD COLUMN IF NOT EXISTS assigned_annotator_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS qa_feedback text,
  ADD COLUMN IF NOT EXISTS qa_reviewed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS qa_reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS revision_history jsonb NOT NULL DEFAULT '[]'::jsonb;

ALTER TABLE public.vla_annotation_documents
  ADD CONSTRAINT vla_documents_revision_history_array_check
  CHECK (jsonb_typeof(revision_history) = 'array');

CREATE INDEX IF NOT EXISTS vla_documents_assigned_annotator_idx
  ON public.vla_annotation_documents(assigned_annotator_id, annotation_status);

CREATE TABLE IF NOT EXISTS public.vla_qa_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id uuid NOT NULL REFERENCES public.vla_annotation_documents(id) ON DELETE CASCADE,
  actor_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  event_type text NOT NULL CHECK (event_type IN ('submitted','rejected','resubmitted','approved')),
  feedback text,
  document_version integer NOT NULL CHECK (document_version > 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS vla_qa_events_document_created_idx
  ON public.vla_qa_events(document_id, created_at DESC);

ALTER TABLE public.vla_qa_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY vla_documents_annotator_select_assigned
  ON public.vla_annotation_documents FOR SELECT TO authenticated
  USING (assigned_annotator_id = auth.uid());

CREATE POLICY vla_documents_reviewer_select
  ON public.vla_annotation_documents FOR SELECT TO authenticated
  USING (private.can_review());

CREATE POLICY vla_documents_annotator_rework_update
  ON public.vla_annotation_documents FOR UPDATE TO authenticated
  USING (assigned_annotator_id = auth.uid() AND annotation_status = 'rework')
  WITH CHECK (assigned_annotator_id = auth.uid() AND annotation_status IN ('rework','ready_for_main_qa'));

CREATE POLICY vla_documents_reviewer_update
  ON public.vla_annotation_documents FOR UPDATE TO authenticated
  USING (private.can_review())
  WITH CHECK (private.can_review());

CREATE POLICY vla_qa_events_select_scope
  ON public.vla_qa_events FOR SELECT TO authenticated
  USING (
    private.can_review()
    OR EXISTS (
      SELECT 1 FROM public.vla_annotation_documents d
      WHERE d.id = document_id AND d.assigned_annotator_id = auth.uid()
    )
  );

CREATE POLICY vla_qa_events_reviewer_insert
  ON public.vla_qa_events FOR INSERT TO authenticated
  WITH CHECK (private.can_review() AND actor_user_id = auth.uid());

CREATE POLICY vla_qa_events_annotator_insert
  ON public.vla_qa_events FOR INSERT TO authenticated
  WITH CHECK (
    actor_user_id = auth.uid()
    AND event_type = 'resubmitted'
    AND EXISTS (
      SELECT 1 FROM public.vla_annotation_documents d
      WHERE d.id = document_id
        AND d.assigned_annotator_id = auth.uid()
        AND d.annotation_status = 'ready_for_main_qa'
    )
  );
