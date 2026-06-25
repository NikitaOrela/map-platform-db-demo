-- =====================================================================
-- 02_functions.sql
-- Функции: аналитические (RETURNS TABLE) и триггерные (RETURNS trigger).
-- =====================================================================

SET search_path TO app, public;

-- ---------------------------------------------------------------------
-- fn_debtor_stats — агрегированная статистика по обещаниям платежа.
-- overdue  = просрочено (due_date < current_date AND status = 'pending')
-- pending  = всего в статусе 'pending'
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_debtor_stats()
RETURNS TABLE(total_amount numeric, overdue_count bigint, pending_count bigint)
LANGUAGE sql
SET search_path = app, pg_temp
AS $$
    SELECT
        COALESCE(SUM(amount), 0)                                            AS total_amount,
        COUNT(*) FILTER (WHERE due_date < current_date AND status = 'pending') AS overdue_count,
        COUNT(*) FILTER (WHERE status = 'pending')                          AS pending_count
    FROM promises;
$$;

-- ---------------------------------------------------------------------
-- fn_usage_report — отчёт по диалогам и качеству за период,
-- сгруппированный по дню создания диалога.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_usage_report(date_from date, date_to date)
RETURNS TABLE(day date, conversations_count bigint, avg_quality numeric)
LANGUAGE sql
SET search_path = app, pg_temp
AS $$
    SELECT
        c.created_at::date                          AS day,
        COUNT(DISTINCT c.id)                         AS conversations_count,
        ROUND(AVG(q.score), 2)                       AS avg_quality
    FROM conversations c
    LEFT JOIN quality_reports q ON q.conversation_id = c.id
    WHERE c.created_at::date BETWEEN date_from AND date_to
    GROUP BY c.created_at::date
    ORDER BY day;
$$;

-- ---------------------------------------------------------------------
-- fn_set_updated_at — триггерная функция: проставляет updated_at = now().
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = app, pg_temp
AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

-- ---------------------------------------------------------------------
-- fn_audit_changes — триггерная функция: пишет изменения в audit_log.
-- Для DELETE использует OLD, для INSERT/UPDATE — NEW.
-- В details сохраняет старое и новое состояние строки в формате jsonb.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_audit_changes()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = app, pg_temp
AS $$
DECLARE
    v_row_id int;
BEGIN
    IF (TG_OP = 'DELETE') THEN
        v_row_id := OLD.id;
    ELSE
        v_row_id := NEW.id;
    END IF;

    INSERT INTO audit_log (table_name, op, row_id, details)
    VALUES (
        TG_TABLE_NAME,
        TG_OP,
        v_row_id,
        jsonb_build_object(
            'old', CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE to_jsonb(OLD) END,
            'new', CASE WHEN TG_OP = 'DELETE' THEN NULL ELSE to_jsonb(NEW) END
        )
    );

    IF (TG_OP = 'DELETE') THEN
        RETURN OLD;
    ELSE
        RETURN NEW;
    END IF;
END;
$$;
