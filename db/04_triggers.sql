-- =====================================================================
-- 04_triggers.sql
-- Триггеры на таблицах conversations и promises.
-- =====================================================================

SET search_path TO app, public;

-- ---------------------------------------------------------------------
-- trg_conversations_updated_at — перед UPDATE проставляет updated_at = now().
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_conversations_updated_at ON conversations;
CREATE TRIGGER trg_conversations_updated_at
    BEFORE UPDATE ON conversations
    FOR EACH ROW
    EXECUTE FUNCTION fn_set_updated_at();

-- ---------------------------------------------------------------------
-- trg_promises_audit — после INSERT/UPDATE/DELETE пишет запись в audit_log.
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_promises_audit ON promises;
CREATE TRIGGER trg_promises_audit
    AFTER INSERT OR UPDATE OR DELETE ON promises
    FOR EACH ROW
    EXECUTE FUNCTION fn_audit_changes();
