# nl2sql (OpenACS Package)

OpenACS package for natural language querying (NL2SQL) of PostgreSQL views or Data Warehouses via **Ollama** and **pgvector**, with no Python dependencies.

The package does **not** include the Data Warehouse schema: it contains only the support tables (`nl2sql_knowledge` and `nl2sql_log`), so it can be mounted at multiple points in the *site map* (e.g., sales, orders, personnel, accounting) with dedicated instances, parameters, and knowledge bases.

## Architecture and operation

1. **Question embedding:** `nomic-embed-text` (via Ollama's HTTP API) computes the vector of the question entered by the user.
2. **Semantic retrieval:** `pgvector` retrieves from `nl2sql_knowledge` the most similar `question → SQL` examples and notes.
3. **Prompt construction:** the prompt assembles rules, columns, and comments of the `mis_dw` view read from the PostgreSQL catalog, notes, retrieved examples, and the current question.
4. **SQL generation:** `qwen2.5-coder:7b` (via Ollama, `temperature = 0`) generates the SQL query.
5. **Validation and safe execution:** `nl2sql::validate` checks the query; `nl2sql::run_query` executes it in a read-only transaction, with a configured timeout, on the DW pool.
6. **Audit and feedback (Human-in-the-Loop):** every query is logged in `nl2sql_log`. By answering `"Sì"` ("Yes") via `www/feedback.tcl`, the user proposes the question/SQL pair to the knowledge base in **disabled** state, pending approval by an administrator.

## Package structure

| Path | Role |
| :--- | :--- |
| `nl2sql.info` | APM descriptor and instance parameters (Ollama models, endpoint, DW pool, timeout, thresholds) |
| `sql/postgresql/` | `create`/`drop` scripts for the `nl2sql_knowledge` and `nl2sql_log` tables (with `pgvector` vector columns) |
| `tcl/nl2sql-procs.tcl` | Application logic in the `nl2sql::` namespace (embedding, prompt, Ollama HTTP calls, `nl2sql::validate`, `nl2sql::run_query`, `nl2sql::ask` — full pipeline: embedding, retrieval, prompt, generation, checking, execution, logging) |
| `www/index.*` | User interface: question input, results table, chart (generated via plotly.min.js), and rating |
| `www/feedback.tcl` | Recording of user feedback and disabled proposal in `nl2sql_knowledge` |
| `www/admin/` | Management and enabling of examples and notes, viewing of recent questions, loading of initial examples |
| `doc/mis-dw-comments.sql` | `COMMENT ON COLUMN` comments on the `mis_dw` view to be applied to the DW database |

## Prerequisites

- **PostgreSQL** with the `pgvector` extension enabled on the database hosting the package tables.
- **OpenACS DB pool** configured for the Data Warehouse (a role/connection with strictly read-only privileges is recommended).
- **Ollama** running and reachable from NaviServer with the `nomic-embed-text` and `qwen2.5-coder:7b` models downloaded.
- **NaviServer 5.1** or later: the package uses `ns_http run` and `ns_json` (a built-in JSON command, which is not present in earlier versions). `tcllib` is not required for JSON functionality.

## Versions

- 0.1d2: JSON handling moves from tcllib to ns_json (no fallback); requires NaviServer 5.1 or later.
- 0.1d: Initial version.

## Installation and configuration

1. **Semantic comments on the DW:** apply `doc/mis-dw-comments.sql` to the database/schema containing `mis_dw` so that the catalog exposes useful column descriptions.
2. **Package installation:** install `nl2sql` via APM (execution of the scripts in `sql/postgresql/` to create `nl2sql_knowledge` and `nl2sql_log`).
3. **Mounting in the site map:** mount one or more instances of the package in the relevant branches (e.g., `/vendite/nl2sql`, `/personale/nl2sql`, `/contabilita/nl2sql`).
4. **Instance parameters:** set in `nl2sql.info` / APM the Ollama URL, model names (`nomic-embed-text`, `qwen2.5-coder:7b`), the DW pool, the SQL timeout, and the retrieval parameters.
5. **Initial seed:** use the pages in `www/admin/` to load the initial examples and domain notes, then enable the validated ones.

## Security and governance

- **Enforced read-only:** `nl2sql::run_query` operates in a read-only transaction with an explicit timeout, reducing the impact of slow or malformed queries.
- **Static checking:** `nl2sql::validate` filters queries before execution.
- **Administrative approval:** positive feedback does not immediately enter the active RAG; it remains disabled in `nl2sql_knowledge` until reviewed in `www/admin/`.
- **Traceability:** `nl2sql_log` keeps the history of questions for auditing, error analysis, and training dataset improvement.