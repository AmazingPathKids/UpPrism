-- FT-040: dashboard_home on a fresh child, as the newest parent who gave
-- child-data consent, rolled back. Run after the migration. Raises on the
-- first failure; otherwise ends with "Success. No rows returned".
BEGIN;

DO $$
DECLARE
    v_owner uuid;
    v_child uuid := gen_random_uuid();
    v_a     uuid;
    v_bank  uuid;
    v_scoring uuid;
    v_q     record;
    v_answers jsonb := '{}'::jsonb;
    v_focus text[];
    v_home  jsonb;
    v_rec   uuid;
    v_act   uuid;
    v_scores_before text;
BEGIN
    SELECT uc.user_id INTO v_owner FROM user_consents uc
    WHERE uc.consent_type = 'child_data' ORDER BY uc.accepted_at DESC LIMIT 1;
    PERFORM set_config('request.jwt.claims',
        jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

    PERFORM create_child_profile(v_child, 'Dashtest',
        (current_date - interval '3 years')::date, 'girl', 'mother');

    -- 1. Before any check-in: explicit empty states.
    v_home := dashboard_home(v_child, current_date, 0);
    IF v_home -> 'focus_areas' <> '[]'::jsonb OR (v_home -> 'today' ->> 'planned')::boolean
       OR v_home -> 'recent' <> '[]'::jsonb
       OR jsonb_array_length(v_home -> 'week') <> 7 THEN
        RAISE EXCEPTION 'empty dashboard: %', v_home;
    END IF;

    -- A scored check-in with three focus areas.
    SELECT s.assessment_id, s.question_bank_version_id, s.scoring_version_id
    INTO v_a, v_bank, v_scoring FROM start_assessment(v_child) s;
    FOR v_q IN SELECT q.question_id, q.domain_code FROM assessment_questions(v_child, v_a) q
               WHERE q.fallback_level = 0 LOOP
        PERFORM save_assessment_response(v_a, v_q.question_id,
            CASE WHEN v_q.domain_code IN ('sensory', 'social_emotional') THEN 0 ELSE 2 END::smallint);
        v_answers := v_answers || jsonb_build_object(v_q.question_id::text,
            CASE WHEN v_q.domain_code IN ('sensory', 'social_emotional') THEN 0 ELSE 2 END);
    END LOOP;
    PERFORM * FROM submit_assessment(v_a, v_bank, v_scoring, v_answers);
    PERFORM * FROM score_assessment(v_a);
    SELECT array_agg(s.domain_code ORDER BY s.focus_rank) INTO v_focus
    FROM suggest_priorities(v_a) s WHERE s.section = 'focus';
    PERFORM * FROM save_priorities(v_a, v_focus);

    -- 2. Focus areas by rank with levels; still unplanned; reading wrote nothing.
    v_home := dashboard_home(v_child, current_date, 0);
    IF jsonb_array_length(v_home -> 'focus_areas') <> 3
       OR v_home -> 'focus_areas' -> 0 ->> 'domain_code' <> v_focus[1]
       OR v_home -> 'focus_areas' -> 0 ->> 'display_level' IS NULL THEN
        RAISE EXCEPTION 'focus areas: %', v_home -> 'focus_areas';
    END IF;
    IF (v_home -> 'today' ->> 'planned')::boolean
       OR EXISTS (SELECT 1 FROM activity_recommendations WHERE child_id = v_child) THEN
        RAISE EXCEPTION 'reading the dashboard made a plan';
    END IF;

    -- 3. After today's plan: picks by slot, none done.
    PERFORM * FROM recommend_activities(v_child, current_date);
    v_home := dashboard_home(v_child, current_date, 0);
    IF NOT (v_home -> 'today' ->> 'planned')::boolean
       OR (v_home -> 'today' ->> 'total')::int < 1
       OR (v_home -> 'today' ->> 'done')::int <> 0
       OR (v_home -> 'today' -> 'activities' -> 0 ->> 'slot')::int <> 1 THEN
        RAISE EXCEPTION 'today: %', v_home -> 'today';
    END IF;

    -- 4. Completing the first pick: done, in the week and recent; scores untouched.
    SELECT string_agg(domain_code || percentage, ',' ORDER BY domain_code) INTO v_scores_before
    FROM domain_results WHERE assessment_id = v_a;
    v_rec := (v_home -> 'today' -> 'activities' -> 0 ->> 'recommendation_id')::uuid;
    v_act := (v_home -> 'today' -> 'activities' -> 0 ->> 'activity_id')::uuid;
    INSERT INTO activity_sessions (child_id, activity_id, recommendation_id,
        performed_by_user_id, status, started_at, completed_at)
    VALUES (v_child, v_act, v_rec, v_owner, 'completed', now() - interval '10 minutes', now());
    v_home := dashboard_home(v_child, current_date, 0);
    IF NOT (v_home -> 'today' -> 'activities' -> 0 ->> 'done')::boolean
       OR (v_home -> 'today' ->> 'done')::int <> 1
       OR jsonb_array_length(v_home -> 'recent') <> 1
       OR (v_home -> 'stats' ->> 'completed_this_week')::int <> 1
       OR (v_home -> 'stats' ->> 'completed_total')::int <> 1 THEN
        RAISE EXCEPTION 'after a completion: %', v_home;
    END IF;
    IF (SELECT string_agg(domain_code || percentage, ',' ORDER BY domain_code)
        FROM domain_results WHERE assessment_id = v_a) IS DISTINCT FROM v_scores_before THEN
        RAISE EXCEPTION 'a completion changed the scores';
    END IF;

    -- 5. FT-060: a past day keeps its expired picks, and lists what else was
    -- done that day. Reading it makes no plan.
    INSERT INTO activity_recommendations (child_id, activity_id, assessment_id,
        domain_code, reason_code, rank_score, source, status, recommended_for_date)
    SELECT r.child_id, r.activity_id, r.assessment_id, r.domain_code, r.reason_code,
           r.rank_score, r.source, 'expired', current_date - 3
    FROM activity_recommendations r
    WHERE r.child_id = v_child AND r.recommended_for_date = current_date;
    INSERT INTO activity_sessions (child_id, activity_id, performed_by_user_id,
        status, started_at, completed_at)
    VALUES (v_child, v_act, v_owner, 'completed',
        ((current_date - 3) + time '12:00') AT TIME ZONE 'UTC' - interval '10 minutes',
        ((current_date - 3) + time '12:00') AT TIME ZONE 'UTC');
    v_home := dashboard_home(v_child, current_date - 3, 0);
    IF (v_home -> 'today' ->> 'total')::int < 1
       OR (v_home -> 'today' ->> 'done')::int <> 0
       OR jsonb_array_length(v_home -> 'today' -> 'also_done') <> 1 THEN
        RAISE EXCEPTION 'past day: %', v_home -> 'today';
    END IF;
    v_home := dashboard_home(v_child, current_date - 40, 0);
    IF (v_home -> 'today' ->> 'planned')::boolean
       OR EXISTS (SELECT 1 FROM activity_recommendations
                  WHERE child_id = v_child AND recommended_for_date = current_date - 40) THEN
        RAISE EXCEPTION 'reading a past day made a plan';
    END IF;

    -- 6. Bad day or offset is refused.
    BEGIN
        PERFORM dashboard_home(v_child, current_date + 5, 0);
        RAISE EXCEPTION 'a far day was accepted';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    -- 7. Another parent gets nothing.
    PERFORM set_config('request.jwt.claims',
        jsonb_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
    BEGIN
        PERFORM dashboard_home(v_child, current_date, 0);
        RAISE EXCEPTION 'another parent read the dashboard';
    EXCEPTION WHEN no_data_found THEN NULL;
    END;

    RAISE NOTICE 'dashboard_home: all checks passed';
END $$;

ROLLBACK;
