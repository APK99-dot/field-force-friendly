-- Helper: is the caller a provisioned staff member (admin, or active user with a security profile)?
CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT _user_id IS NOT NULL
     AND _user_id = auth.uid()
     AND (
       public.has_role(_user_id, 'admin'::public.app_role)
       OR (
         EXISTS (SELECT 1 FROM public.user_security_profiles usp WHERE usp.user_id = _user_id)
         AND NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = _user_id AND u.is_active = false)
       )
     )
$$;

-- Helper: can the caller see a given site (mirrors project_sites visibility + Sites module access)?
CREATE OR REPLACE FUNCTION public.can_view_site(_user_id uuid, _site_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT _user_id IS NOT NULL
     AND _user_id = auth.uid()
     AND (
       public.has_role(_user_id, 'admin'::public.app_role)
       OR public.can_access_object(_user_id, 'module_projects_sites', 'read')
       OR public.can_access_object(_user_id, 'module_projects_sites', 'edit')
       OR EXISTS (SELECT 1 FROM public.site_assignments sa WHERE sa.site_id = _site_id AND sa.user_id = _user_id)
     )
$$;

REVOKE ALL ON FUNCTION public.is_staff(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_view_site(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_staff(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.can_view_site(uuid, uuid) TO authenticated, service_role;

-- ===== Config / lookup tables: staff-only reads =====
DROP POLICY IF EXISTS "Authenticated can read entities" ON public.master_entities;
CREATE POLICY "Staff can read entities" ON public.master_entities FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can read categories" ON public.master_categories;
CREATE POLICY "Staff can read categories" ON public.master_categories FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated users can read datasets" ON public.reportable_datasets;
CREATE POLICY "Staff can read datasets" ON public.reportable_datasets FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Anyone can view beat allowances" ON public.beat_allowances;
CREATE POLICY "Staff can view beat allowances" ON public.beat_allowances FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated users can view leave_policy" ON public.leave_policy;
CREATE POLICY "Staff can view leave_policy" ON public.leave_policy FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can view regularization_policy" ON public.regularization_policy;
CREATE POLICY "Staff can view regularization_policy" ON public.regularization_policy FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can view leave_type_policy_override" ON public.leave_type_policy_override;
CREATE POLICY "Staff can view leave_type_policy_override" ON public.leave_type_policy_override FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Anyone can view roles" ON public.roles;
CREATE POLICY "Staff can view roles" ON public.roles FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can read configuration" ON public.app_configuration;
CREATE POLICY "Staff can read configuration" ON public.app_configuration FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can view global_leave_policy" ON public.global_leave_policy;
CREATE POLICY "Staff can view global_leave_policy" ON public.global_leave_policy FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can view rules" ON public.expense_approval_rules;
CREATE POLICY "Staff can view expense approval rules" ON public.expense_approval_rules FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated users can view attendance_policy" ON public.attendance_policy;
CREATE POLICY "Staff can view attendance_policy" ON public.attendance_policy FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Anyone can view expense config" ON public.expense_master_config;
CREATE POLICY "Staff can view expense config" ON public.expense_master_config FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can view workflows" ON public.expense_approval_workflows;
CREATE POLICY "Staff can view expense workflows" ON public.expense_approval_workflows FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can view permission_definitions" ON public.permission_definitions;
CREATE POLICY "Staff can view permission_definitions" ON public.permission_definitions FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Anyone can view permissions" ON public.permissions;
CREATE POLICY "Staff can view permissions" ON public.permissions FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));

-- ===== Permission assignments: own profile only (admins see all via existing ALL policies) =====
DROP POLICY IF EXISTS "Anyone can view permissions" ON public.profile_object_permissions;
CREATE POLICY "Users can view own profile permissions" ON public.profile_object_permissions FOR SELECT TO authenticated
USING (
  public.has_role(auth.uid(), 'admin'::public.app_role)
  OR profile_id IN (SELECT usp.profile_id FROM public.user_security_profiles usp WHERE usp.user_id = auth.uid())
);

DROP POLICY IF EXISTS "Anyone can view security profiles" ON public.security_profiles;
CREATE POLICY "Users can view own security profile" ON public.security_profiles FOR SELECT TO authenticated
USING (
  public.has_role(auth.uid(), 'admin'::public.app_role)
  OR id IN (SELECT usp.profile_id FROM public.user_security_profiles usp WHERE usp.user_id = auth.uid())
);

DROP POLICY IF EXISTS "Anyone can view role_permissions" ON public.role_permissions;
CREATE POLICY "Users can view own role permissions" ON public.role_permissions FOR SELECT TO authenticated
USING (
  public.has_role(auth.uid(), 'admin'::public.app_role)
  OR role_id IN (SELECT u.role_id FROM public.users u WHERE u.id = auth.uid())
);

-- ===== CRM master lists: staff read, admins / Master Data editors write =====
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['master_currencies','master_lead_statuses','master_lead_sources','master_payment_terms','master_event_types','opportunity_stages','opportunity_types']
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', 'auth manage ' || t, t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (public.is_staff(auth.uid()))', 'Staff can read ' || t, t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR ALL TO authenticated USING (public.has_role(auth.uid(), ''admin''::public.app_role) OR public.can_access_object(auth.uid(), ''module_master_data'', ''edit'')) WITH CHECK (public.has_role(auth.uid(), ''admin''::public.app_role) OR public.can_access_object(auth.uid(), ''module_master_data'', ''edit''))', 'Master data editors manage ' || t, t);
  END LOOP;
END $$;

-- ===== Activity types: only admins / Master Data editors can add =====
DROP POLICY IF EXISTS "Authenticated can insert activity types" ON public.activity_types_master;
CREATE POLICY "Master data editors can insert activity types" ON public.activity_types_master FOR INSERT TO authenticated
WITH CHECK (
  (public.has_role(auth.uid(), 'admin'::public.app_role) OR public.can_access_object(auth.uid(), 'module_master_data', 'edit'))
  AND (created_by IS NULL OR created_by = auth.uid())
);

-- ===== Remove open write/read rules already covered by stricter policies =====
DROP POLICY IF EXISTS "Authenticated can insert event log" ON public.notification_event_log;
DROP POLICY IF EXISTS "Authenticated users can read rules" ON public.notification_rules;
DROP POLICY IF EXISTS "Authenticated can insert site_assignments" ON public.site_assignments;

-- ===== Reports =====
DROP POLICY IF EXISTS "Authenticated users can read subscriptions" ON public.report_subscriptions;
CREATE POLICY "Owners and recipients can read subscriptions" ON public.report_subscriptions FOR SELECT TO authenticated
USING (
  public.has_role(auth.uid(), 'admin'::public.app_role)
  OR created_by = auth.uid()
  OR auth.uid() = ANY (recipient_user_ids)
  OR EXISTS (SELECT 1 FROM public.report_delivery_log dl WHERE dl.subscription_id = report_subscriptions.id AND dl.recipient_user_id = auth.uid())
);

DROP POLICY IF EXISTS "Authenticated users can read report definitions" ON public.report_definitions;
CREATE POLICY "Owners can read report definitions" ON public.report_definitions FOR SELECT TO authenticated
USING (public.has_role(auth.uid(), 'admin'::public.app_role) OR created_by = auth.uid());

-- ===== Site records =====
DROP POLICY IF EXISTS "Authenticated can view site_milestones" ON public.site_milestones;
CREATE POLICY "Site members can view site_milestones" ON public.site_milestones FOR SELECT TO authenticated
USING (public.can_view_site(auth.uid(), site_id));

DROP POLICY IF EXISTS "Authenticated can view milestone comments" ON public.site_milestone_comments;
CREATE POLICY "Site members can view milestone comments" ON public.site_milestone_comments FOR SELECT TO authenticated
USING (
  user_id = auth.uid()
  OR EXISTS (SELECT 1 FROM public.site_milestones m WHERE m.id = site_milestone_comments.milestone_id AND public.can_view_site(auth.uid(), m.site_id))
);

DROP POLICY IF EXISTS "site_files_select_auth" ON public.site_files;
CREATE POLICY "site_files_select_site_members" ON public.site_files FOR SELECT TO authenticated
USING (uploaded_by = auth.uid() OR public.can_view_site(auth.uid(), site_id));

-- ===== Storage =====
DROP POLICY IF EXISTS "Authenticated can view pm attachments" ON storage.objects;
CREATE POLICY "Staff can view pm attachments" ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'pm-attachments' AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Authenticated can upload pm attachments" ON storage.objects;
CREATE POLICY "Staff can upload pm attachments" ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'pm-attachments' AND owner = auth.uid() AND public.is_staff(auth.uid()));

DROP POLICY IF EXISTS "Users can delete own pm attachments" ON storage.objects;
CREATE POLICY "Users can delete own pm attachments" ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'pm-attachments' AND (owner = auth.uid() OR public.has_role(auth.uid(), 'admin'::public.app_role)));

DROP POLICY IF EXISTS "Staff can read vendor quote attachments" ON storage.objects;
CREATE POLICY "Procurement staff read vendor quote attachments" ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'vendor-quote-attachments'
  AND (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR public.can_access_object(auth.uid(), 'module_procurement', 'read')
    OR public.can_access_object(auth.uid(), 'module_goods_receipt', 'read')
  )
);

DROP POLICY IF EXISTS "Authenticated users can upload temp downloads" ON storage.objects;
CREATE POLICY "Users can upload own temp downloads" ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'temp-downloads' AND (storage.foldername(name))[1] = (auth.uid())::text);

DROP POLICY IF EXISTS "Authenticated users can upload site photos" ON storage.objects;
CREATE POLICY "Site editors can upload site photos" ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'site-photos'
  AND (public.has_role(auth.uid(), 'admin'::public.app_role) OR public.can_access_object(auth.uid(), 'module_projects_sites', 'edit'))
);

DROP POLICY IF EXISTS "Authenticated users can update site photos" ON storage.objects;
CREATE POLICY "Site editors can update site photos" ON storage.objects FOR UPDATE TO authenticated
USING (
  bucket_id = 'site-photos'
  AND (public.has_role(auth.uid(), 'admin'::public.app_role) OR public.can_access_object(auth.uid(), 'module_projects_sites', 'edit'))
)
WITH CHECK (
  bucket_id = 'site-photos'
  AND (public.has_role(auth.uid(), 'admin'::public.app_role) OR public.can_access_object(auth.uid(), 'module_projects_sites', 'edit'))
);

DROP POLICY IF EXISTS "Authenticated users can delete site photos" ON storage.objects;
CREATE POLICY "Site editors can delete site photos" ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'site-photos'
  AND (public.has_role(auth.uid(), 'admin'::public.app_role) OR public.can_access_object(auth.uid(), 'module_projects_sites', 'edit'))
);

DROP POLICY IF EXISTS "activity_photos_select_auth" ON storage.objects;
CREATE POLICY "activity_photos_select_staff" ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'activity-photos'
  AND ((storage.foldername(name))[1] = (auth.uid())::text OR public.is_staff(auth.uid()))
);

DROP POLICY IF EXISTS "Signed-in staff read activity audio" ON storage.objects;
CREATE POLICY "Staff read activity audio" ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'activity-audio'
  AND ((storage.foldername(name))[1] = (auth.uid())::text OR public.is_staff(auth.uid()))
);