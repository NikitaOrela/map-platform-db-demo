-- =====================================================================
-- 03_procedures.sql
-- Хранимые процедуры (CREATE PROCEDURE ... LANGUAGE plpgsql).
-- Демонстрируют UPDATE/массовое обновление внутри процедуры.
-- =====================================================================

SET search_path TO app, public;

-- ---------------------------------------------------------------------
-- sp_recalc_quality — пересчитывает summary в quality_reports для диалога
-- на основе суммарной длительности расшифровок. Демонстрирует UPDATE
-- внутри процедуры.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_recalc_quality(p_conv_id int)
LANGUAGE plpgsql
SET search_path = app, pg_temp
AS $$
DECLARE
    v_total_sec  int;
    v_summary    text;
BEGIN
    SELECT COALESCE(SUM(duration_sec), 0)
      INTO v_total_sec
      FROM transcriptions
     WHERE conversation_id = p_conv_id;

    v_summary := format(
        'Пересчитано: суммарная длительность расшифровок %s сек по диалогу %s',
        v_total_sec, p_conv_id
    );

    UPDATE quality_reports
       SET summary = v_summary
     WHERE conversation_id = p_conv_id;
END;
$$;

-- ---------------------------------------------------------------------
-- sp_archive_old_conversations — массовый UPDATE: помечает status='archived'
-- для диалогов старше p_days дней. Демонстрирует пакетное обновление.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_archive_old_conversations(p_days int)
LANGUAGE plpgsql
SET search_path = app, pg_temp
AS $$
DECLARE
    v_count int;
BEGIN
    UPDATE conversations
       SET status = 'archived'
     WHERE created_at < now() - make_interval(days => p_days)
       AND status <> 'archived';

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RAISE NOTICE 'Архивировано диалогов: %', v_count;
END;
$$;
