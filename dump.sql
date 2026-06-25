-- =====================================================================
-- dump.sql — ЕДИНЫЙ дамп демонстрационной БД (ИТМО 09.03.03).
-- Объединяет: расширения, схему, индексы, функции, процедуры,
-- триггеры и синтетические данные. Применяется на чистой БД:
--     psql postgresql://edu:edu@localhost:5433/lychmagnit_edu -f dump.sql
-- Все данные синтетические, prod-идентификаторы отсутствуют.
-- =====================================================================


-- >>> db/00_extensions.sql >>>
-- =====================================================================
-- 00_extensions.sql
-- Расширения PostgreSQL для демонстрационной БД.
-- Подключаем pgvector для хранения и поиска по embedding-векторам.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS vector;

-- Все объекты БД размещаем в отдельной схеме app (без multitenancy-сложности).
CREATE SCHEMA IF NOT EXISTS app;

-- Устанавливаем search_path по умолчанию, чтобы последующие скрипты
-- ссылались на объекты без префикса схемы.
SET search_path TO app, public;


-- >>> db/01_schema.sql >>>
-- =====================================================================
-- 01_schema.sql
-- Таблицы и индексы предметной области.
-- Предметная область: агентная платформа автоматизации звонков и
-- коммуникаций с RAG-поиском по базе знаний.
-- =====================================================================

SET search_path TO app, public;

-- ---------------------------------------------------------------------
-- knowledge_chunks — фрагменты базы знаний для RAG-поиска.
-- Хранит текст, его источник, категорию и embedding-вектор (dim = 256).
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS knowledge_chunks (
    id            SERIAL PRIMARY KEY,
    content       text         NOT NULL,
    source        varchar(500) DEFAULT '',
    category      varchar(100) DEFAULT '',
    embedding     vector(256),                     -- размерность ровно 256
    created_at    timestamptz  DEFAULT now(),
    chunk_version integer      NOT NULL DEFAULT 1
);

-- ---------------------------------------------------------------------
-- conversations — диалоги (звонки/чаты), обработанные платформой.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS conversations (
    id           SERIAL PRIMARY KEY,
    tenant_label varchar(100),
    channel      varchar(50),
    status       varchar(30) DEFAULT 'active',
    created_at   timestamptz DEFAULT now(),
    updated_at   timestamptz DEFAULT now()
);

-- ---------------------------------------------------------------------
-- promises — обещания платежа, зафиксированные в рамках диалога.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS promises (
    id              SERIAL PRIMARY KEY,
    conversation_id int REFERENCES conversations(id) ON DELETE CASCADE,
    amount          numeric(12,2),
    due_date        date,
    status          varchar(30) DEFAULT 'pending',
    created_at      timestamptz DEFAULT now()
);

-- ---------------------------------------------------------------------
-- transcriptions — расшифровки диалогов.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS transcriptions (
    id              SERIAL PRIMARY KEY,
    conversation_id int REFERENCES conversations(id) ON DELETE CASCADE,
    body            text,
    duration_sec    int,
    created_at      timestamptz DEFAULT now()
);

-- ---------------------------------------------------------------------
-- quality_reports — отчёты по качеству обработки диалога.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS quality_reports (
    id              SERIAL PRIMARY KEY,
    conversation_id int REFERENCES conversations(id) ON DELETE CASCADE,
    score           numeric(4,2),
    summary         text,
    created_at      timestamptz DEFAULT now()
);

-- ---------------------------------------------------------------------
-- audit_log — журнал аудита изменений (заполняется триггером).
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS audit_log (
    id         SERIAL PRIMARY KEY,
    table_name varchar(100),
    op         varchar(10),
    row_id     int,
    changed_at timestamptz DEFAULT now(),
    details    jsonb
);

-- =====================================================================
-- ИНДЕКСЫ
-- =====================================================================

-- HNSW-индекс по embedding для approximate KNN-поиска (cosine distance).
-- Оператор <=> соответствует косинусному расстоянию (vector_cosine_ops).
CREATE INDEX IF NOT EXISTS idx_knowledge_embedding_hnsw
    ON knowledge_chunks
    USING hnsw (embedding vector_cosine_ops)
    WITH (m = 16, ef_construction = 200);

-- GIN-индекс по полнотекстовому представлению content (русский словарь).
CREATE INDEX IF NOT EXISTS idx_knowledge_content_fts
    ON knowledge_chunks
    USING gin (to_tsvector('russian', content));

-- B-tree по category — фильтрация по категории фрагментов.
CREATE INDEX IF NOT EXISTS idx_knowledge_category
    ON knowledge_chunks (category);

-- Составной B-tree по (chunk_version, category) — версионная выборка.
CREATE INDEX IF NOT EXISTS idx_knowledge_version_category
    ON knowledge_chunks (chunk_version, category);

-- Вспомогательные индексы по внешним ключам (ускоряют JOIN/каскады).
CREATE INDEX IF NOT EXISTS idx_promises_conversation
    ON promises (conversation_id);

CREATE INDEX IF NOT EXISTS idx_transcriptions_conversation
    ON transcriptions (conversation_id);

CREATE INDEX IF NOT EXISTS idx_quality_conversation
    ON quality_reports (conversation_id);


-- >>> db/02_functions.sql >>>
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


-- >>> db/03_procedures.sql >>>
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


-- >>> db/04_triggers.sql >>>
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


-- >>> db/05_seed.sql >>>
-- =====================================================================
-- 05_seed.sql
-- Синтетические данные для демонстрации. Все значения вымышлены,
-- НЕ содержат реальных клиентов, сумм, идентификаторов или контактов.
-- =====================================================================

SET search_path TO app, public;

-- ---------------------------------------------------------------------
-- conversations — 8 синтетических диалогов.
-- ---------------------------------------------------------------------
INSERT INTO conversations (tenant_label, channel, status, created_at) VALUES
    ('Демо-арендатор A', 'voice',    'active',   now() - interval '40 days'),
    ('Демо-арендатор A', 'chat',     'active',   now() - interval '35 days'),
    ('Демо-арендатор B', 'voice',    'closed',   now() - interval '20 days'),
    ('Демо-арендатор B', 'voice',    'active',   now() - interval '15 days'),
    ('Демо-арендатор C', 'whatsapp', 'active',   now() - interval '10 days'),
    ('Демо-арендатор C', 'chat',     'closed',   now() - interval '5 days'),
    ('Демо-арендатор D', 'voice',    'active',   now() - interval '2 days'),
    ('Демо-арендатор D', 'whatsapp', 'active',   now() - interval '1 day');

-- ---------------------------------------------------------------------
-- promises — 12 обещаний платежа; часть просрочена (due_date в прошлом,
-- status='pending') для демонстрации fn_debtor_stats.
-- ---------------------------------------------------------------------
INSERT INTO promises (conversation_id, amount, due_date, status) VALUES
    (1, 1500.00, current_date - interval '10 days', 'pending'),   -- просрочено
    (1, 2300.50, current_date - interval '3 days',  'pending'),   -- просрочено
    (2,  800.00, current_date + interval '5 days',  'pending'),
    (2, 1200.00, current_date - interval '1 day',   'pending'),   -- просрочено
    (3,  500.00, current_date - interval '30 days', 'paid'),
    (3, 3400.75, current_date + interval '12 days', 'pending'),
    (4,  990.00, current_date - interval '7 days',  'pending'),   -- просрочено
    (4, 1750.00, current_date + interval '2 days',  'pending'),
    (5, 2100.00, current_date - interval '15 days', 'paid'),
    (6,  650.25, current_date + interval '20 days', 'pending'),
    (7, 4500.00, current_date - interval '2 days',  'pending'),   -- просрочено
    (8, 1000.00, current_date + interval '9 days',  'pending');

-- ---------------------------------------------------------------------
-- transcriptions — 6 синтетических расшифровок.
-- ---------------------------------------------------------------------
INSERT INTO transcriptions (conversation_id, body, duration_sec) VALUES
    (1, 'Оператор уточнил детали задолженности и согласовал график платежа.', 185),
    (2, 'Клиент задал вопрос по реструктуризации, агент предложил вариант.',   240),
    (3, 'Подтверждение оплаты, диалог завершён успешно.',                       95),
    (4, 'Обсуждение сроков, зафиксировано обещание частичной оплаты.',         310),
    (5, 'Напоминание о предстоящем платеже через мессенджер.',                  60),
    (7, 'Повторное обращение, согласована новая дата платежа.',                205);

-- ---------------------------------------------------------------------
-- quality_reports — 5 синтетических отчётов по качеству.
-- ---------------------------------------------------------------------
INSERT INTO quality_reports (conversation_id, score, summary) VALUES
    (1, 4.50, 'Диалог проведён по скрипту, тон корректный.'),
    (2, 3.80, 'Незначительные отклонения от скрипта.'),
    (3, 4.90, 'Эталонная обработка обращения.'),
    (4, 4.10, 'Хорошее качество, есть зоны роста.'),
    (7, 3.60, 'Требуется доработка работы с возражениями.');

-- ---------------------------------------------------------------------
-- knowledge_chunks — 32 фрагмента базы знаний с синтетическими
-- embedding-векторами (dim = 256, значения через random()).
-- Категории: faq, script, policy, product.
-- ---------------------------------------------------------------------
INSERT INTO knowledge_chunks (content, source, category, embedding) VALUES
    ('Скрипт приветствия: представьтесь, назовите компанию и цель звонка.', 'kb/scripts/greeting.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Скрипт работы с возражением «нет денег»: предложите график платежа.', 'kb/scripts/objections.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Скрипт завершения: подтвердите договорённости и поблагодарите.',      'kb/scripts/closing.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Скрипт уточнения суммы задолженности перед обсуждением графика.',     'kb/scripts/amount.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Скрипт перевода на оператора при сложном вопросе.',                   'kb/scripts/escalation.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Скрипт напоминания о предстоящем платеже за сутки.',                  'kb/scripts/reminder.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Скрипт фиксации обещания платежа с указанием даты.',                  'kb/scripts/promise.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Скрипт повторного контакта после просрочки обещания.',               'kb/scripts/followup.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: как изменить дату платежа? Свяжитесь с поддержкой заранее.',     'kb/faq/change-date.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: что такое реструктуризация долга и кому она доступна.',          'kb/faq/restructuring.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: возврат долга частями — как оформить и какие условия.',          'kb/faq/partial.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: какие способы оплаты поддерживаются платформой.',                'kb/faq/payment-methods.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: как получить справку об отсутствии задолженности.',              'kb/faq/no-debt.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: что делать при ошибочном списании средств.',                     'kb/faq/wrong-charge.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: возврат долга после просрочки — порядок действий.',              'kb/faq/overdue.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: как связаться с поддержкой в нерабочее время.',                  'kb/faq/support-hours.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Политика: запрет на звонки в ночное время по местному времени.',     'kb/policy/calling-hours.md', 'policy',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Политика: обязательная фиксация согласия на обработку данных.',      'kb/policy/consent.md', 'policy',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Политика: максимальное число контактов в сутки на одного абонента.', 'kb/policy/contact-limit.md', 'policy',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Политика: хранение записей диалогов и сроки их удаления.',           'kb/policy/retention.md', 'policy',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Политика: корректный тон общения и недопустимость давления.',        'kb/policy/tone.md', 'policy',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Политика: эскалация спорных ситуаций на старшего специалиста.',      'kb/policy/escalation.md', 'policy',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Политика: запрет на разглашение долга третьим лицам.',              'kb/policy/privacy.md', 'policy',  ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Продукт: модуль автоматического обзвона с распознаванием речи.',    'kb/product/autodial.md', 'product', ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Продукт: модуль RAG-поиска по базе знаний для подсказок агенту.',   'kb/product/rag.md', 'product', ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Продукт: панель аналитики по обещаниям платежа и просрочкам.',      'kb/product/analytics.md', 'product', ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Продукт: интеграция с мессенджерами для напоминаний.',              'kb/product/messengers.md', 'product', ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Продукт: модуль оценки качества диалогов по чек-листу.',            'kb/product/quality.md', 'product', ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Продукт: транскрибация звонков и хранение расшифровок.',            'kb/product/transcription.md', 'product', ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Продукт: гибкая настройка сценариев диалога без программирования.', 'kb/product/scenarios.md', 'product', ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('FAQ: возврат долга — можно ли договориться об отсрочке платежа.',   'kb/faq/deferral.md', 'faq',     ARRAY(SELECT random() FROM generate_series(1,256))::vector),
    ('Скрипт мягкого напоминания о возврате долга без давления.',         'kb/scripts/soft-reminder.md', 'script',  ARRAY(SELECT random() FROM generate_series(1,256))::vector);

