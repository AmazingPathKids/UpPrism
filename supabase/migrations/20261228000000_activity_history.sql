-- FT-049: activity history for one child, newest first, a page at a time.
--
-- Completed sessions only, for a child the caller is an active caregiver
-- of. Each row has the activity as it was done (title and area of that
-- version, even if it was retired since), when it was finished, how long
-- it took (step time, FT-045) and the optional feedback (FT-046).
--
-- Paging is by the last row seen: pass its completed_at and session_id to
-- get the rows after it. Read only; engagement data, never scores.

CREATE OR REPLACE FUNCTION activity_history(
    p_child_id uuid,
    p_before_completed_at timestamptz DEFAULT NULL,
    p_before_session_id uuid DEFAULT NULL,
    p_limit integer DEFAULT 20)
RETURNS TABLE (
    session_id uuid,
    activity_id uuid,
    title text,
    domain_code text,
    completed_at timestamptz,
    duration_seconds integer,
    difficulty text,
    engagement text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
    END IF;
    IF NOT is_active_child_caregiver(p_child_id) THEN
        RAISE EXCEPTION 'child not found' USING ERRCODE = 'P0002';
    END IF;
    IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN
        RAISE EXCEPTION 'limit out of range' USING ERRCODE = '22023';
    END IF;
    IF (p_before_completed_at IS NULL) <> (p_before_session_id IS NULL) THEN
        RAISE EXCEPTION 'give both or neither of the paging values' USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    SELECT s.id, a.id, a.title, a.domain_code, s.completed_at,
           coalesce(s.active_seconds,
                    greatest(0, extract(epoch FROM s.completed_at - s.started_at))::integer),
           f.difficulty, f.engagement
    FROM activity_sessions s
    JOIN activities a ON a.id = s.activity_id
    LEFT JOIN activity_feedback f ON f.activity_session_id = s.id
    WHERE s.child_id = p_child_id
      AND s.status = 'completed'
      AND (p_before_completed_at IS NULL
           OR (s.completed_at, s.id) < (p_before_completed_at, p_before_session_id))
    ORDER BY s.completed_at DESC, s.id DESC
    LIMIT p_limit;
END; $$;

REVOKE ALL ON FUNCTION activity_history(uuid, timestamptz, uuid, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION activity_history(uuid, timestamptz, uuid, integer) TO authenticated;
