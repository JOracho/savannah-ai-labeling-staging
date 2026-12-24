-- Savannah VLA Studio: internal portfolio annotation records.
-- Additive migration. Does not alter existing project, worker, or QA tables.

CREATE TABLE IF NOT EXISTS public.vla_tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL UNIQUE REFERENCES public.projects(id) ON DELETE CASCADE,
  video_title text NOT NULL,
  video_url text NOT NULL,
  duration_seconds numeric(10,3) NOT NULL CHECK (duration_seconds > 0),
  license_info text,
  source_attribution text,
  task_status text NOT NULL DEFAULT 'active'
    CHECK (task_status IN ('active','archived')),
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.vla_annotation_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  task_id uuid NOT NULL UNIQUE REFERENCES public.vla_tasks(id) ON DELETE CASCADE,
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  updated_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  action_segments jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(action_segments) = 'array'),
  temporal_captions jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(temporal_captions) = 'array'),
  task_caption text NOT NULL DEFAULT '',
  annotation_status text NOT NULL DEFAULT 'draft'
    CHECK (annotation_status IN ('draft','trigger_failed','trigger_passed','ready_for_main_qa','rework','approved')),
  trigger_qa_result jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (jsonb_typeof(trigger_qa_result) = 'object'),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  submitted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS vla_documents_project_idx
  ON public.vla_annotation_documents(project_id);
CREATE INDEX IF NOT EXISTS vla_documents_status_idx
  ON public.vla_annotation_documents(annotation_status);

ALTER TABLE public.vla_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vla_annotation_documents ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.vla_tasks TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.vla_annotation_documents TO authenticated;

DROP POLICY IF EXISTS vla_tasks_admin_all ON public.vla_tasks;
CREATE POLICY vla_tasks_admin_all ON public.vla_tasks
  FOR ALL TO authenticated
  USING (private.is_admin())
  WITH CHECK (private.is_admin());

DROP POLICY IF EXISTS vla_documents_admin_all ON public.vla_annotation_documents;
CREATE POLICY vla_documents_admin_all ON public.vla_annotation_documents
  FOR ALL TO authenticated
  USING (private.is_admin())
  WITH CHECK (private.is_admin());
