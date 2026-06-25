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
