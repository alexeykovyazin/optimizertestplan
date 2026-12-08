# SQLStorm: ручное дописывание непереведённых запросов (без LLM) — план

Дата: 2026-12-08. Стенд: `E:\Projects_Big\sqlstorm-fb`, Firebird fb50 @ localhost/3351, БД `so_dba_fk`.

## 1. Где мы

Корпус SQLStorm v1.0 (stackoverflow_dba) — **18 251** запросов (`SQLStorm/v1.0/stackoverflow/queries/1.sql…18251.sql`).

| Этап | Инструмент | Результат |
|---|---|---|
| Правила PG→FB | `firebird/rewrite_fb.py` (sqlglot) | 16 425 ok, из них prepare на FB прошли **16 310** (89.4 %) |
| LLM (DeepSeek, с prepare-петлёй) | `firebird/llm_deepseek.py` | +**1001** переписан, 78 UNSUPPORTED, 6 prepare_failed (`out/llm_ds/`) |
| Осталось переписать | — | **940** (`out/manual_remaining.txt`, признаки `out/manual_features.json`) |

Прогоны/сравнения: `run_queries.py` (PG-эталон `out/ref_pg.jsonl*` уже снят), `compare.py` с `valid_queries.csv` (12 587 запросов, совпавших в PG+Umbra+DuckDB).

## 2. Почему 940 не переписаны

`rewrite_fb.py` обрывает **весь** запрос на первом неподдерживаемом узле (post_order `raise Unsupported`), и на диск падает исходный PG-текст; prepare потом падает на первом же чужом токене (поэтому prepare-ошибки «DISTINCT», «','», «LIMIT» — ложные маркеры). Истинный профиль по AST всех 940 (пересечения):

| Признак | Запросов | Комментарий |
|---|---|---|
| `string_to_array` | **809** | 90 % — сплит `Tags` (`'<tag1><tag2>'`, делиметры `><`, `>`, `<>`, `> <`); 102 — по `', '`/`','`; 19 — по пробелу (`Body`) |
| INTERVAL-литерал | **369** | сам интервал переводим (DATEADD/DATEDIFF), но правило до него не доходит |
| `unnest(...)` | **218** | сплит-в-строки: `LEFT JOIN LATERAL (SELECT UNNEST(...))`, `CROSS JOIN UNNEST(...)`, unnest в SELECT-списке CTE |
| `array_agg` | **214** | массив как промежуточное значение / в сравнениях |
| FILTER (WHERE) | 36 | **не блокер** — FB 5 поддерживает FILTER на агрегатах |
| EXTRACT(EPOCH) | 21 | правило в `rewrite_fb.py` есть (`epoch_of`) |
| `age` / `regexp_split` / прочее | 3+2 | постручное |
| rules-ok, но prepare-fail | 115 | отдельные случаи: LIMIT-хвосты, алиасы-резервы (`"Date"`, `"Count"`), GROUP BY-пробелы, quoted mixed-case (`POSTID`), cyclic/recursive CTE, EXTRACT-часть на DATE, INITCAP/TRANSLATE/CONCAT… |
| не опознано сканером | 17 | постручное |

## 3. Стратегия «сам перепиши»

Никаких вызовов LLM. Два механизма, оба — моя ручная работа:

**A. Детерминированные преобразования для механических форм** (`firebird/manual_rewrite.py`, правила написаны вручную, семантика выверена на класс):

1. `ARRAY_SIZE(STRING_TO_ARRAY(c, d))` → точная формула:
   `CASE WHEN c IS NULL THEN NULL WHEN c = '' THEN 0 ELSE (CHAR_LENGTH(c) - CHAR_LENGTH(REPLACE(c, d, ''))) / CHAR_LENGTH(d) + 1 END`
2. `ARRAY_TO_STRING(STRING_TO_ARRAY(c, d1), d2)` → `REPLACE(c, d1, d2)` — сплит+джойн == замена делиметра (точно, включая пустые элементы).
3. `x = ANY(STRING_TO_ARRAY(c, d))` → `POSITION(d || x || d IN d || c || d) > 0` (точный случай x без d; краем `"x` содержит делиметр» жертвуем — ловится сравнением с PG).
4. **Сплит-в-строки** (`LEFT JOIN LATERAL (SELECT UNNEST(...) AS a) t ON TRUE`, `CROSS/JOIN UNNEST(...) AS t(a)`, `SELECT UNNEST(...) AS a FROM <таблица>` как единственный элемент списка) → рекурсивный CTE-сплиттер (точный вариант):
   ```
   SPL(N, VAL, REST, OCC) AS (
     SELECT 1, <первый элемент E>, <хвост E>, <число вхождений d в E>
     FROM RDB$DATABASE WHERE E IS NOT NULL AND E <> ''
     UNION ALL
     SELECT N+1, <элемент из REST>, <хвост REST>, OCC
     FROM SPL WHERE REST <> '' OR N <= OCC      -- покрывает и хвостовые пустые элементы
   )
   ```
   - LEFT-вариант получает ветку `UNION ALL SELECT NULL FROM RDB$DATABASE WHERE E IS NULL OR E = ''` (поведение PG LEFT JOIN LATERAL с пустым массивом).
   - `E` конвертируется стандартными правилами заранее (LENGTH→CHAR_LENGTH и пр.).
5. INTERVAL в сравнениях: `a - b > INTERVAL '1 year'` ⇔ `a > DATEADD(-1 YEAR TO b)` и т.д. (алгебраический перенос, точный для YEAR/MONTH/DAY и их кратных).

**B. Постручное переписывание** остатка: array_agg-сравнения, ARRAY_REMOVE, regexp_*, age, рекурсивные CTE с GROUP BY/outer join, 115 prepare-fail, 17 неопознанных. Каждому — либо FB-запрос, либо `-- UNSUPPORTED: причина` (как это делал LLM: 78 таких легитимны).

## 4. Гейты приёмки (как у LLM-этапа)

1. **prepare 100 %**: каждое переписанное компилируется на `localhost/3351:so_dba_fk` (`prepare_all`-петля, до 3 раундов правки).
2. **Сравнение с PG**: `run_queries.py fb` по новым файлам + `compare.py` против `ref_pg.jsonl` — принимается `same`/`same_set` на `valid_queries.csv`; diff разбирается постручной починкой.
3. Результаты — в `out/manual_ds/*.sql` + `out/manual_ds/manual.csv` (query, status, method, note), merge в `queries_fb_all/`.

## 5. Риски / известные ограничения (конвенции порта)

- Глубина рекурсии FB 1024: сплит `Body` по словам на длинных телах уйдёт в ошибку — принятая конвенция порта (SYSTEM-prompt LLM-этапа), ловится сравнением.
- `LIST` без ORDER BY / `string_agg` без ORDER BY — порядок элементов не детерминирован в обеих СУБД; сравнение покажет, где это стреляет.
- Сплит BLOB (Body) — конкатенации по VARCHAR(8191)-границе при необходимости.
- `x = ANY` с x, содержащим делиметр, и пустые элементы в `= ANY` — известные края, ловятся гейтом 2.

## 6. Порядок работ и фактический статус (обновлено 2026-12-08)

1. ✅ `firebird/manual_rewrite.py` — детерминированные преобразования класса A, все семантические
   решения раздела 3 реализованы и дополнены практикой:
   - keyed-рекурсивный CTE-сплиттер в top-level WITH (FB запрещает WITH внутри производной таблицы
     под внешним WITH — проверено на стенде), пушдаун конъюнктов WHERE driving-алиаса в якорь
     (без него сплит всей таблицы Posts ~3.4 c и тяжёлые запросы валились в timeout 10 c);
   - `ARRAY_AGG` → `LIST(x, ', ')` (порядок элементов сброшен по конвенции порта), FILTER сохранён;
   - GROUP BY по алиасу explode / по самому выражению explode; SRF-после-агрегации
     (`SELECT p.Id, UNNEST(...) AS Tag, COUNT(*) ... GROUP BY p.Id` → агрегат в производной таблице +
     джойн сплиттера снаружи); `TRIM(BOTH '<>' FROM UNNEST(...))` — сплит внутри скалярной обёртки;
   - коррелированный `x IN (SELECT UNNEST(string_to_array(col, d)))` без FROM → EXISTS с keyed-джойном;
     `LATERAL (SELECT UNNEST(...) FROM t x WHERE x.k = <внешнее>)` → джойн по этому ключу.
2. Итог механического прохода по 940: **617 подготовлены на FB**, 94 prepare_fail (старые PG-измы:
   REGEXP_REPLACE/SPLIT_PART/INITCAP/RTRIM/JSON_VALUE/EXTRACT-часть/рекурсивные CTE с GROUP BY),
   229 left (ARRAY-литералы, unnest над CTE-колонкой массива, multi-item LATERAL, нестроковые ANY).
   Ручная очередь — 323 запроса: `out/manual_run.csv` (статусы left/prepare_fail с причинами).
3. Correctness-прогон 617 на fb50 @3351 (серийно, timeout 10 c) + compare с `ref_pg.jsonl`
   (same/same_set на valid_queries.csv) — см. REPORT.md.
4. Merge в `queries_fb_all/` — `firebird/merge_manual.py` (manual > LLM > rules).

Попутные фиксы стенда: `run_queries.py` — ретрай через 1 c при транзиентной ошибке движка
«Too many concurrent executions of the same request» (после timeout движок ещё гасит запрос).
