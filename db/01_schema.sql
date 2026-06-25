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
