# SQLStorm: ручное дописывание непереведённых запросов — отчёт

Дата: 2026-12-08. План: [PLAN.md](PLAN.md). Инструмент: `sqlstorm-fb/firebird/manual_rewrite.py`
(без вызовов LLM), стенд fb50 @ localhost/3351, БД `so_dba_fk`.

## 1. Итог переписывания

| Категория | Запросов |
|---|---|
| Корпус SQLStorm v1.0 | 18 251 |
| переписаны правилами (stage 4.1) | 16 310 prepare-ok |
| переписаны LLM DeepSeek (stage 4.2) | 1 001 prepare-ok |
| **переписаны вручную, без LLM (stage 4.3, эта работа)** | **625 prepare-ok** |
| ручная очередь осталась (left 229 + prepare_fail 86) | 315 — с причинами в `out/manual_run.csv` |

Покрытие корпуса: **17 936 из 18 251 (98.3 %)** запросов имеют prepare-ok FB-текст
(16 310 + 1 001 + 625; множества не пересекаются по построению pick()).
(В промежуточных прогонах было 617/323; финальные фиксы подняли до 625/315.)

## 2. Что закрывает детерминированный проход

(таблица transform-ов — см. PLAN раздел 3; фактически реализовано и дополнено:)

- `ARRAY_SIZE(STRING_TO_ARRAY(c,d))` → формула REPLACE (точно);
- `ARRAY_TO_STRING(STRING_TO_ARRAY(c,d1),d2)` → `REPLACE(c,d1,d2)` (точно);
- `x = ANY(STRING_TO_ARRAY(c,d))` → `POSITION(d||x||d IN d||c||d) > 0`;
- **keyed-рекурсивный CTE-сплиттер** для split-to-rows (JOIN/LATERAL/SELECT-список/GROUP BY/SRF-после-агрегации/
  TRIM-обёртки/IN-подзапросы/LATERAL с key-equality) — точный, включая хвостовые пустые элементы;
  пушдаун конъюнктов WHERE driving-алиаса в якорь CTE;
- `ARRAY_AGG([DISTINCT] x [ORDER BY ...])` → `LIST([DISTINCT] x, ', ')` (FILTER сохранён, порядок сброшен);
- интервалы в сравнениях `a - b <op> INTERVAL 'n day/time'` → `DATEADD`-перенос (точно).

## 3. Correctness (финальный прогон 2026-12-08)

- Прогон: `run_queries.py fb` по 625 файлам на fb50 @3351, timeout 10 c, **workers=1**
  (при 4 воркерах — contention компиляции «Too many concurrent executions» и лавина таймаутов;
  добавлен ретрай 3 c).
- Цель сравнения: `manual-ok ∩ valid_queries ∩ PG-success` = **238** запросов (valid = 12587 запросов,
  у которых PG/Umbra/DuckDB сошлись; из 625 manual-ok в valid попадает 255, у 238 PG успел за 10 c).
- PG-эталон по всем 625: 498 success / 116 timeout / 3 error.

FB states (238): **success = 42, timeout = 196**, error = 0. Таймауты — системная цена дизайна:
FB не материализует CTE и пересчитывает рекурсивный сплиттер на каждую ссылку (сплит всей таблицы
Posts ≈ 3.4 c; типовой запрос ссылается на него 2–3 раза и добавляет тяжёлые джойны).

**Сравнение результатов (valid ∩ success оба = 42): same 29 (69.0 %) + same_set 12 (28.6 %) =
41/42 (97.6 %), diff = 1 (2.4 %)**. Геом. среднее времени: PG 0.306 s, FB 1.099 s (×3.6).

Единственный diff — `391.sql`: `[None]` vs `[None, None, None]` — FB `LIST(DISTINCT <CASE>)`
не дедуплицирует NULL-ветки в окружении этого запроса (в изолированных тестах дедупликация
работает; группировка чистая). Оставлен как известный остаточный случай.

Попутно починен баг базового пайплайна `rewrite_fb.py`: `in_aggregate` не считал `LIST` агрегатом —
правило `complete_group_by` доносило аргументы LIST/STRING_AGG до GROUP BY и размножало строки
(26962: 101 554 → 930 742 строк). Теперь распознаются `Anonymous('LIST')` и `exp.List`
(sqlglot при перепарсинге строит именно `exp.List`).

## 4. Ручная очередь (315 запросов)

Причины по семьям — `out/manual_run.csv` (колонки status/message):
- 229 `left`: ARRAY-литералы в сравнениях (13), unnest над CTE-колонкой массива (10),
  multi-item LATERAL (33), `Explode+StringToArray` в нестандартных позициях (79),
  нестроковые `ANY` (6), сплиттер без ключа-ID в CTE с агрегатами (~28), regexp_split (2)…
- 86 `prepare_fail`: REGEXP_REPLACE/SPLIT_PART/INITCAP/RTRIM/TRANSLATE/JSON_VALUE,
  EXTRACT-часть на DATE, рекурсивные CTE с GROUP BY / outer join / агрегатами,
  quoted mixed-case идентификаторы (`"PostId"`), «expression evaluation not supported».
Очередь для постручного разбора следующей сессии; у каждой записи причина в message.

## 5. Файлы

- `sqlstorm-fb/firebird/manual_rewrite.py` — преобразования (dry/run/validate);
- `sqlstorm-fb/out/manual_ds/*.sql` + `manual_run.csv` — переписанные и статусы;
- `sqlstorm-fb/out/manual_fb.jsonl` — прогон FB; compare — `out/compare_manual/diff.csv`;
- `sqlstorm-fb/firebird/merge_manual.py` — merge manual > LLM > rules в `queries_fb_all/`;
- `sqlstorm-fb/firebird/run_queries.py` — ретрай «Too many concurrent executions» (fallout timeout).
