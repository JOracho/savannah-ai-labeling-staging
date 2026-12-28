-- Savannah native 2D Studio foundation.
-- Additive only. LiDAR remains deferred and external/BYOT options remain available.
CREATE TABLE IF NOT EXISTS public.native_2d_tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  title text NOT NULL,
  media_url text NOT NULL,
  media_storage_path text,
  media_mime_type text NOT NULL DEFAULT 'image/jpeg',
  image_width integer CHECK (image_width IS NULL OR image_width > 0),
  image_height integer CHECK (image_height IS NULL OR image_height > 0),
  label_classes jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(label_classes) = 'array'),
  task_instructions text,
  task_status text NOT NULL DEFAULT 'active'
    CHECK (task_status IN ('active','archived')),
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.native_2d_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  task_id uuid NOT NULL UNIQUE REFERENCES public.native_2d_tasks(id) ON DELETE CASCADE,
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  assignment_id uuid REFERENCES public.project_assignments(id) ON DELETE SET NULL,
  assigned_annotator_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  annotation_items jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(annotation_items) = 'array'),
  annotation_status text NOT NULL DEFAULT 'draft'
    CHECK (annotation_status IN ('draft','trigger_failed','trigger_passed','ready_for_main_qa','rework','approved')),
  trigger_qa_result jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (jsonb_typeof(trigger_qa_result) = 'object'),
  qa_feedback text,
  qa_reviewed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  qa_reviewed_at timestamptz,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  revision_history jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(revision_history) = 'array'),
  submitted_at timestamptz,
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  updated_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.native_2d_qa_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id uuid NOT NULL REFERENCES public.native_2d_documents(id) ON DELETE CASCADE,
  actor_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  event_type text NOT NULL CHECK (event_type IN ('submitted','rejected','resubmitted','approved')),
  feedback text,
  document_version integer NOT NULL CHECK (document_version > 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS native_2d_tasks_project_status_idx
  ON public.native_2d_tasks(project_id, task_status);
CREATE INDEX IF NOT EXISTS native_2d_documents_assignee_status_idx
  ON public.native_2d_documents(assigned_annotator_id, annotation_status);
CREATE INDEX IF NOT EXISTS native_2d_documents_project_status_idx
  ON public.native_2d_documents(project_id, annotation_status);
CREATE INDEX IF NOT EXISTS native_2d_qa_events_document_created_idx
  ON public.native_2d_qa_events(document_id, created_at DESC);

ALTER TABLE public.native_2d_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.native_2d_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.native_2d_qa_events ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.native_2d_tasks TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.native_2d_documents TO authenticated;
GRANT SELECT, INSERT ON public.native_2d_qa_events TO authenticated;

DROP POLICY IF EXISTS native_2d_tasks_admin_all ON public.native_2d_tasks;
CREATE POLICY native_2d_tasks_admin_all ON public.native_2d_tasks
  FOR ALL TO authenticated USING (private.is_admin()) WITH CHECK (private.is_admin());

DROP POLICY IF EXISTS native_2d_tasks_assignment_select ON public.native_2d_tasks;
CREATE POLICY native_2d_tasks_assignment_select ON public.native_2d_tasks
  FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.native_2d_documents d
      WHERE d.task_id = native_2d_tasks.id AND d.assigned_annotator_id = auth.uid())
    OR (private.can_review() AND EXISTS (SELECT 1 FROM public.native_2d_documents d
      WHERE d.task_id = native_2d_tasks.id AND d.annotation_status = 'ready_for_main_qa'))
  );

DROP POLICY IF EXISTS native_2d_documents_admin_all ON public.native_2d_documents;
CREATE POLICY native_2d_documents_admin_all ON public.native_2d_documents
  FOR ALL TO authenticated USING (private.is_admin()) WITH CHECK (private.is_admin());

DROP POLICY IF EXISTS native_2d_documents_annotator_select ON public.native_2d_documents;
CREATE POLICY native_2d_documents_annotator_select ON public.native_2d_documents
  FOR SELECT TO authenticated USING (assigned_annotator_id = auth.uid());

DROP POLICY IF EXISTS native_2d_documents_annotator_update ON public.native_2d_documents;
CREATE POLICY native_2d_documents_annotator_update ON public.native_2d_documents
  FOR UPDATE TO authenticated
  USING (assigned_annotator_id = auth.uid() AND annotation_status IN ('draft','trigger_failed','trigger_passed','rework'))
  WITH CHECK (assigned_annotator_id = auth.uid() AND annotation_status IN ('draft','trigger_failed','trigger_passed','rework','ready_for_main_qa'));

DROP POLICY IF EXISTS native_2d_documents_qa_select ON public.native_2d_documents;
CREATE POLICY native_2d_documents_qa_select ON public.native_2d_documents
  FOR SELECT TO authenticated USING (private.can_review());

DROP POLICY IF EXISTS native_2d_documents_qa_update ON public.native_2d_documents;
CREATE POLICY native_2d_documents_qa_update ON public.native_2d_documents
  FOR UPDATE TO authenticated USING (private.can_review()) WITH CHECK (private.can_review());

DROP POLICY IF EXISTS native_2d_qa_events_select ON public.native_2d_qa_events;
CREATE POLICY native_2d_qa_events_select ON public.native_2d_qa_events
  FOR SELECT TO authenticated
  USING (private.can_review() OR EXISTS (
    SELECT 1 FROM public.native_2d_documents d
    WHERE d.id = document_id AND d.assigned_annotator_id = auth.uid()
  ));

DROP POLICY IF EXISTS native_2d_qa_events_qa_insert ON public.native_2d_qa_events;
CREATE POLICY native_2d_qa_events_qa_insert ON public.native_2d_qa_events
  FOR INSERT TO authenticated
  WITH CHECK (private.can_review() AND actor_user_id = auth.uid());

DROP POLICY IF EXISTS native_2d_qa_events_annotator_insert ON public.native_2d_qa_events;
CREATE POLICY native_2d_qa_events_annotator_insert ON public.native_2d_qa_events
  FOR INSERT TO authenticated
  WITH CHECK (
    actor_user_id = auth.uid() AND event_type = 'resubmitted'
    AND EXISTS (SELECT 1 FROM public.native_2d_documents d
      WHERE d.id = document_id AND d.assigned_annotator_id = auth.uid()
      AND d.annotation_status = 'ready_for_main_qa')
  );
