-- FT-049: activity_history on a fresh child, as the newest parent who gave
-- child-data consent, rolled back. Run after the migration. Raises on the
-- first failure; otherwise ends with "Success. No rows returned".
BEGIN;

DO $$
DECLARE
    v_owner uuid;
    v_child uuid := gen_random_uuid();
    v_other uuid := gen_random_uuid();
    v_act   uuid[];
    v_sess  uuid[] := '{}';
    v_s     uuid;
    v_open  uuid;
    v_row   record;
    v_ids   uuid[];
    v_n     integer;
BEGIN
    SELECT uc.user_id INTO v_owner FROM user_consents uc
    WHERE uc.consent_type = 'child_data' ORDER BY uc.accepted_at DESC LIMIT 1;
    PERFORM set_config('request.jwt.claims',
        jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

    PERFORM create_child_profile(v_child, 'Historytest',
        (current_date - interval '3 years')::date, 'girl', 'mother');
    SELECT array_agg(id) INTO v_act FROM (
        SELECT id FROM activities WHERE status = 'published' ORDER BY id LIMIT 3) x;

    -- Three finished sessions, a day apart, oldest first; one left open.
    FOR i IN 1..3 LOOP
        SELECT session_id INTO v_s FROM start_activity_session(v_child, v_act[i]);
        -- Backdate the start first: step time is capped at time since start.
        UPDATE activity_sessions
           SET started_at = now() - make_interval(days => 4 - i, mins => 10)
         WHERE id = v_s;
        PERFORM complete_activity_session(v_s, 60 * i);
        UPDATE activity_sessions
           SET completed_at = now() - make_interval(days => 4 - i)
         WHERE id = v_s;
        v_sess := v_sess || v_s;
    END LOOP;
    SELECT session_id INTO v_open FROM start_activity_session(v_child, v_act[1]);
    PERFORM save_activity_feedback(v_sess[2], 'too_easy', 'high');

    -- 1. Completed only, newest first, with step time and feedback.
    SELECT array_agg(h.session_id ORDER BY h.completed_at DESC), count(*)
      INTO v_ids, v_n FROM activity_history(v_child) h;
    IF v_n <> 3 OR v_ids <> ARRAY[v_sess[3], v_sess[2], v_sess[1]] THEN
        RAISE EXCEPTION 'order or open session shown: %', v_ids;
    END IF;
    SELECT * INTO v_row FROM activity_history(v_child) h WHERE h.session_id = v_sess[2];
    IF v_row.duration_seconds <> 120 OR v_row.difficulty <> 'too_easy'
       OR v_row.engagement <> 'high' OR v_row.title IS NULL OR v_row.domain_code IS NULL THEN
        RAISE EXCEPTION 'row 2: %', v_row;
    END IF;

    -- 2. Pages carry on from the last row seen, without repeats.
    SELECT * INTO v_row FROM activity_history(v_child, p_limit => 1);
    IF v_row.session_id <> v_sess[3] THEN RAISE EXCEPTION 'page 1: %', v_row; END IF;
    SELECT array_agg(h.session_id ORDER BY h.completed_at DESC) INTO v_ids
      FROM activity_history(v_child, v_row.completed_at, v_row.session_id, 5) h;
    IF v_ids <> ARRAY[v_sess[2], v_sess[1]] THEN RAISE EXCEPTION 'page 2: %', v_ids; END IF;

    -- 3. A retired activity still shows by its title.
    UPDATE activities SET status = 'retired' WHERE id = v_act[1];
    SELECT * INTO v_row FROM activity_history(v_child) h WHERE h.session_id = v_sess[1];
    IF v_row.title IS NULL THEN RAISE EXCEPTION 'retired activity missing'; END IF;

    -- 4. Someone else's child is refused.
    BEGIN
        PERFORM * FROM activity_history(v_other);
        RAISE EXCEPTION 'other child allowed';
    EXCEPTION WHEN no_data_found THEN NULL;
    END;

    -- 5. Bad paging values are refused.
    BEGIN
        PERFORM * FROM activity_history(v_child, now(), NULL);
        RAISE EXCEPTION 'half paging allowed';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM * FROM activity_history(v_child, p_limit => 0);
        RAISE EXCEPTION 'limit 0 allowed';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
END $$;

ROLLBACK;
