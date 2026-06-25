-- =====================================================================
-- 06_demo_queries.sql
-- Демонстрационные запросы для видео и скриншотов защиты.
-- ЭТОТ ФАЙЛ НЕ применяется автоматически при инициализации контейнера —
-- запускайте вручную:  psql <conn> -f db/06_demo_queries.sql
-- =====================================================================

SET search_path TO app, public;

-- =====================================================================
-- CRUD
-- =====================================================================

-- CREATE: новый диалог и обещание платежа в нём.
INSERT INTO conversations (tenant_label, channel, status)
VALUES ('Демо-арендатор E', 'voice', 'active')
RETURNING id;

INSERT INTO promises (conversation_id, amount, due_date, status)
VALUES ((SELECT max(id) FROM conversations), 1234.56, current_date + 7, 'pending')
RETURNING id;

-- READ: диалоги с их обещаниями (JOIN).
SELECT c.id        AS conversation_id,
       c.tenant_label,
       c.channel,
       p.id        AS promise_id,
       p.amount,
       p.due_date,
       p.status
FROM conversations c
JOIN promises p ON p.conversation_id = c.id
ORDER BY c.id, p.id
LIMIT 20;

-- UPDATE: смена статуса диалога. Сработает триггер trg_conversations_updated_at,
-- поле updated_at автоматически обновится на now().
SELECT id, status, updated_at FROM conversations WHERE id = 1;
UPDATE conversations SET status = 'closed' WHERE id = 1;
SELECT id, status, updated_at FROM conversations WHERE id = 1;  -- updated_at изменился

-- DELETE: удаление обещания. Сработает триггер trg_promises_audit →
-- появится запись в audit_log с op = 'DELETE'.
DELETE FROM promises WHERE id = 12;

-- =====================================================================
-- ВЫЗОВ ФУНКЦИЙ
-- =====================================================================

-- Статистика по должникам (суммы, просрочки, ожидающие).
SELECT * FROM fn_debtor_stats();

-- Отчёт по использованию за последние 60 дней.
SELECT * FROM fn_usage_report(current_date - 60, current_date);

-- =====================================================================
-- ВЫЗОВ ПРОЦЕДУР
-- =====================================================================

-- Пересчёт summary в quality_reports для диалога 1.
CALL sp_recalc_quality(1);
SELECT conversation_id, summary FROM quality_reports WHERE conversation_id = 1;

-- Архивация диалогов старше 30 дней (массовый UPDATE).
CALL sp_archive_old_conversations(30);
SELECT id, status, created_at FROM conversations ORDER BY created_at;

-- =====================================================================
-- ПРОВЕРКА ТРИГГЕРА-АУДИТА
-- =====================================================================
SELECT id, table_name, op, row_id, changed_at
FROM audit_log
ORDER BY changed_at DESC
LIMIT 20;

-- =====================================================================
-- ПРИМЕРЫ ИСПОЛЬЗОВАНИЯ ИНДЕКСОВ (EXPLAIN ANALYZE)
-- =====================================================================

-- (1) GIN полнотекстовый индекс по content (русский словарь).
EXPLAIN ANALYZE
SELECT id, content
FROM knowledge_chunks
WHERE to_tsvector('russian', content) @@ plainto_tsquery('russian', 'возврат долга');

-- (2) HNSW vector KNN-поиск (косинусное расстояние, оператор <=>).
SET hnsw.ef_search = 100;
EXPLAIN ANALYZE
SELECT id, source
FROM knowledge_chunks
ORDER BY embedding <=> (SELECT embedding FROM knowledge_chunks LIMIT 1)
LIMIT 5;

-- (3) Сравнение планов: seq-scan vs index по category (B-tree).
-- Принудительно отключаем seq-scan, чтобы планировщик выбрал индекс.
SET enable_seqscan = off;
EXPLAIN ANALYZE
SELECT id, source FROM knowledge_chunks WHERE category = 'faq';
-- Возвращаем seq-scan и смотрим план на той же выборке.
SET enable_seqscan = on;
EXPLAIN ANALYZE
SELECT id, source FROM knowledge_chunks WHERE category = 'faq';

-- (4) Составной B-tree по (chunk_version, category).
EXPLAIN ANALYZE
SELECT id FROM knowledge_chunks WHERE chunk_version = 1 AND category = 'script';
