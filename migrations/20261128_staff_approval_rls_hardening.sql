-- RLS hardening for account activation.
-- Pending and suspended accounts must not retain assignment access solely
-- because their user UUID appears on an assignment or client-owned record.

CREATE OR REPLACE FUNCTION private.can_view_assignment(p_assignment_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog','public','auth'
AS $$
 SELECT
   private.current_app_role() IN ('admin','reviewer')
   OR (private.current_app_role()='annotator' AND EXISTS (
     SELECT 1 FROM public.project_assignments a
     WHERE a.id=p_assignment_id AND a.annotator_user_id=auth.uid()
   ))
   OR (private.current_app_role()='team_lead' AND EXISTS (
     SELECT 1 FROM public.project_assignments a
     WHERE a.id=p_assignment_id AND a.team_lead_user_id=auth.uid()
   ))
   OR (private.current_app_role()='client' AND EXISTS (
     SELECT 1 FROM public.project_assignments a
     JOIN public.projects p ON p.id=a.project_id
     WHERE a.id=p_assignment_id AND p.client_user_id=auth.uid()
   ))
$$;

CREATE OR REPLACE FUNCTION private.can_view_project(p_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog','public','auth'
AS $$
 SELECT
   private.current_app_role() IN ('admin','reviewer')
   OR (private.current_app_role()='client' AND EXISTS (
     SELECT 1 FROM public.projects p
     WHERE p.id=p_project_id AND p.client_user_id=auth.uid()
   ))
   OR (private.current_app_role()='annotator' AND EXISTS (
     SELECT 1 FROM public.project_assignments a
     WHERE a.project_id=p_project_id AND a.annotator_user_id=auth.uid()
   ))
   OR (private.current_app_role()='team_lead' AND EXISTS (
     SELECT 1 FROM public.project_assignments a
     WHERE a.project_id=p_project_id AND a.team_lead_user_id=auth.uid()
   ))
$$;

DROP POLICY IF EXISTS assignments_annotator_status_update ON public.project_assignments;
CREATE POLICY assignments_annotator_status_update ON public.project_assignments
FOR UPDATE TO authenticated
USING (private.current_app_role()='annotator' AND annotator_user_id=auth.uid())
WITH CHECK (private.current_app_role()='annotator' AND annotator_user_id=auth.uid());

DROP POLICY IF EXISTS qa_annotator_correct_or_reviewer_update ON public.qa_issues;
CREATE POLICY qa_annotator_correct_or_reviewer_update ON public.qa_issues
FOR UPDATE TO authenticated
USING (private.can_review() OR (private.current_app_role()='annotator' AND annotator_user_id=auth.uid() AND issue_status='open'))
WITH CHECK (private.can_review() OR (private.current_app_role()='annotator' AND annotator_user_id=auth.uid() AND issue_status='corrected'));

DROP POLICY IF EXISTS workspace_access_select_scope ON public.assignment_workspace_access;
CREATE POLICY workspace_access_select_scope ON public.assignment_workspace_access
FOR SELECT TO authenticated
USING (
  private.current_app_role() IN ('admin','reviewer')
  OR (private.current_app_role()='annotator' AND annotator_user_id=auth.uid())
  OR (private.current_app_role()='team_lead' AND EXISTS (
    SELECT 1 FROM public.project_assignments pa
    WHERE pa.id=assignment_workspace_access.assignment_id AND pa.team_lead_user_id=auth.uid()
  ))
);

DROP POLICY IF EXISTS project_request_files_select_own_admin ON public.project_request_files;
CREATE POLICY project_request_files_select_own_admin ON public.project_request_files
FOR SELECT TO authenticated
USING ((uploaded_by=(SELECT private.current_user_id()) AND private.current_app_role()='client') OR private.is_admin());

DROP POLICY IF EXISTS project_requests_select_own_admin ON public.project_requests;
CREATE POLICY project_requests_select_own_admin ON public.project_requests
FOR SELECT TO authenticated
USING ((submitted_by=(SELECT private.current_user_id()) AND private.current_app_role()='client') OR private.is_admin());

DROP POLICY IF EXISTS project_qa_rubrics_owner_write ON public.project_qa_rubrics;
CREATE POLICY project_qa_rubrics_owner_write ON public.project_qa_rubrics
FOR ALL TO authenticated
USING (private.is_admin() OR (private.current_app_role()='client' AND EXISTS (
  SELECT 1 FROM public.projects p
  WHERE p.id=project_qa_rubrics.project_id AND p.client_user_id=auth.uid()
)))
WITH CHECK ((private.is_admin() OR (private.current_app_role()='client' AND EXISTS (
  SELECT 1 FROM public.projects p
  WHERE p.id=project_qa_rubrics.project_id AND p.client_user_id=auth.uid()
))) AND assigned_by=auth.uid());

DROP POLICY IF EXISTS qa_rubrics_owner_delete ON public.qa_rubrics;
CREATE POLICY qa_rubrics_owner_delete ON public.qa_rubrics
FOR DELETE TO authenticated
USING (private.is_admin() OR (private.current_app_role()='client' AND owner_client_user_id=auth.uid()));

DROP POLICY IF EXISTS qa_rubrics_owner_insert ON public.qa_rubrics;
CREATE POLICY qa_rubrics_owner_insert ON public.qa_rubrics
FOR INSERT TO authenticated
WITH CHECK ((private.is_admin() OR (private.current_app_role()='client' AND owner_client_user_id=auth.uid())) AND created_by=auth.uid());

DROP POLICY IF EXISTS qa_rubrics_owner_update ON public.qa_rubrics;
CREATE POLICY qa_rubrics_owner_update ON public.qa_rubrics
FOR UPDATE TO authenticated
USING (private.is_admin() OR (private.current_app_role()='client' AND owner_client_user_id=auth.uid()))
WITH CHECK (private.is_admin() OR (private.current_app_role()='client' AND owner_client_user_id=auth.uid()));

DROP POLICY IF EXISTS qa_rubrics_select_scope ON public.qa_rubrics;
CREATE POLICY qa_rubrics_select_scope ON public.qa_rubrics
FOR SELECT TO authenticated
USING (private.is_admin() OR (private.current_app_role()='client' AND owner_client_user_id=auth.uid()));

DROP POLICY IF EXISTS qa_rubric_versions_owner_write ON public.qa_rubric_versions;
CREATE POLICY qa_rubric_versions_owner_write ON public.qa_rubric_versions
FOR ALL TO authenticated
USING (private.is_admin() OR (private.current_app_role()='client' AND EXISTS (
  SELECT 1 FROM public.qa_rubrics r
  WHERE r.id=qa_rubric_versions.rubric_id AND r.owner_client_user_id=auth.uid()
)))
WITH CHECK ((private.is_admin() OR (private.current_app_role()='client' AND EXISTS (
  SELECT 1 FROM public.qa_rubrics r
  WHERE r.id=qa_rubric_versions.rubric_id AND r.owner_client_user_id=auth.uid()
))) AND created_by=auth.uid());

DROP POLICY IF EXISTS qa_rubric_versions_select_scope ON public.qa_rubric_versions;
CREATE POLICY qa_rubric_versions_select_scope ON public.qa_rubric_versions
FOR SELECT TO authenticated
USING (
  private.is_admin()
  OR (private.current_app_role()='client' AND EXISTS (
    SELECT 1 FROM public.qa_rubrics r
    WHERE r.id=qa_rubric_versions.rubric_id AND r.owner_client_user_id=auth.uid()
  ))
  OR EXISTS (
    SELECT 1 FROM public.project_qa_rubrics pr
    JOIN public.projects p ON p.id=pr.project_id
    WHERE pr.rubric_version_id=qa_rubric_versions.id AND private.can_view_project(p.id)
  )
);

DROP POLICY IF EXISTS qa_rubric_criteria_owner_write ON public.qa_rubric_criteria;
CREATE POLICY qa_rubric_criteria_owner_write ON public.qa_rubric_criteria
FOR ALL TO authenticated
USING (private.is_admin() OR (private.current_app_role()='client' AND EXISTS (
  SELECT 1 FROM public.qa_rubric_versions v
  JOIN public.qa_rubrics r ON r.id=v.rubric_id
  WHERE v.id=qa_rubric_criteria.rubric_version_id AND r.owner_client_user_id=auth.uid()
)))
WITH CHECK (private.is_admin() OR (private.current_app_role()='client' AND EXISTS (
  SELECT 1 FROM public.qa_rubric_versions v
  JOIN public.qa_rubrics r ON r.id=v.rubric_id
  WHERE v.id=qa_rubric_criteria.rubric_version_id AND r.owner_client_user_id=auth.uid()
)));

DROP POLICY IF EXISTS qa_rubric_criteria_select_scope ON public.qa_rubric_criteria;
CREATE POLICY qa_rubric_criteria_select_scope ON public.qa_rubric_criteria
FOR SELECT TO authenticated
USING (
  private.is_admin()
  OR (private.current_app_role()='client' AND EXISTS (
    SELECT 1 FROM public.qa_rubric_versions v
    JOIN public.qa_rubrics r ON r.id=v.rubric_id
    WHERE v.id=qa_rubric_criteria.rubric_version_id AND r.owner_client_user_id=auth.uid()
  ))
  OR EXISTS (
    SELECT 1 FROM public.project_qa_rubrics pr
    JOIN public.projects p ON p.id=pr.project_id
    WHERE pr.rubric_version_id=qa_rubric_criteria.rubric_version_id AND private.can_view_project(p.id)
  )
);
