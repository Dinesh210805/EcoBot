# Changelog

## [Unreleased] — 2026-05-31

### Fixed

#### 1. `natural_response` missing from API responses
- **File:** `backend/models/responses.py`
- **Reason:** `ClassificationResult` lacked the `natural_response` field, so FastAPI silently dropped it during Pydantic serialization. Every classification response returned an empty string instead of the LLM-generated explanation.
- **Change:** Added `natural_response: str = ""` field to `ClassificationResult`.
- **Validation:** `test_classify_text_response_schema` and all 6 `test_classify_common_items` parametrize cases pass.

#### 2. `_pending` store thread safety and TTL memory leak
- **File:** `backend/api/classify.py`
- **Reason:** The in-memory `_pending` dict (used for image/voice two-step confirmation) was accessed from multiple request threads without a lock (race condition) and had no expiry (memory leak + stale entries after 10 min).
- **Change:**
  - Added `threading.Lock` (`_pending_lock`) protecting all reads and writes.
  - Added `_PENDING_TTL = 600` (10 minutes) tracked via `time.monotonic()`.
  - Replaced direct dict access across all 4 handlers with `_add_pending()` / `_pop_pending()` helpers that enforce the lock and TTL.
  - `_add_pending()` performs a lazy sweep of expired entries on each write, deleting orphaned uploaded files.
- **Validation:** Server starts cleanly; image/voice confirm endpoints return 404 for expired/missing pending IDs.

#### 3. Facility search SQL filter applied after LIMIT
- **File:** `backend/db/sqlite_db.py`
- **Reason:** `search_facilities()` applied `LIMIT ?` in SQL first, then filtered by category in Python. For a city with 10 facilities where 8 don't match the category, a `limit=5` request could return 0–2 results.
- **Change:** Moved category filter into the SQL `WHERE` clause using `accepted_categories LIKE '%"category"%'`, so `LIMIT` is applied after filtering.
- **Validation:** `test_search_facilities_by_city` and `test_search_facilities_limit` pass.

#### 4. Batch classification using classify_tool directly instead of full pipeline
- **Files:** `backend/api/classify.py`, `backend/models/responses.py`, `backend/models/requests.py`
- **Reason:** Batch endpoint was calling `classify_batch` (classify tool only), bypassing RAG, Exa fallback, environmental facts, and LLM response generation. Responses were missing `natural_response` and `environmental_fact`.
- **Change:**
  - Batch endpoint now calls `run_classification()` (full agent pipeline) for each item via `ThreadPoolExecutor(max_workers=5)`.
  - Added `natural_response: str = ""` and `environmental_fact: Optional[str] = None` to `BatchClassificationItem`.
  - Added `include_facilities: bool = Field(default=False)` to `BatchClassifyRequest` (was missing, causing `AttributeError`).
- **Validation:** `test_batch_classify` passes with 4 real items through the full pipeline.

#### 5. SETUP.md corrupted validation command
- **File:** `SETUP.md`
- **Reason:** Step 8's validate command was truncated/corrupted (`Z\`\`\``).
- **Change:** Replaced with correct command: `python scraping/augment_dataset.py --validate`.
- **Validation:** Command matches the `--validate` flag defined in `scraping/augment_dataset.py`.

#### 6. Deprecated Groq model names
- **Files:** `.env`
- **Reason:** `GROQ_RESPONSE_MODEL` and `GROQ_CLASSIFIER_MODEL` were set to `llama3-70b-8192`, which Groq decommissioned. All LLM calls returned HTTP 400.
- **Change:** Updated both values to `llama-3.3-70b-versatile` in `.env`. (`.env.example` already had the correct value.)
- **Validation:** All 22 tests pass; no `groq.BadRequestError` in output.

### Removed

#### Unused LangChain dependencies
- **File:** `requirements.txt`
- **Reason:** `langchain`, `langchain-groq`, `langchain-community`, and `langchain-core` were listed as dependencies but not imported anywhere in the production codebase. Removing them reduces install size and eliminates a transitive dependency surface.
- **Change:** Removed all 4 packages from `requirements.txt`.
- **Validation:** Server starts and all 22 tests pass without them.
