-- Modello dati del package nl2sql (PostgreSQL)
--
-- Prerequisito, una sola volta e come superuser, nel database di OpenACS:
--   create extension if not exists vector;     -- pgvector

create sequence nl2sql_item_id_seq;
create sequence nl2sql_log_id_seq;

-- Base di conoscenza: esempi domanda->SQL ('qa') e note di business ('doc').
-- Una riga per istanza del package, quindi ogni cliente/sito ha la sua.
create table nl2sql_knowledge (
    item_id         integer primary key default nextval('nl2sql_item_id_seq'),
    package_id      integer not null references apm_packages on delete cascade,
    kind            varchar(10) not null check (kind in ('qa', 'doc')),
    question        text,
    content         text not null,
    embedding       vector(768),     -- nomic-embed-text
    enabled_p       boolean not null default true,
    creation_user   integer references users on delete set null,
    creation_date   timestamptz not null default now(),
    check (kind <> 'qa' or question is not null)
);

create index nl2sql_knowledge_pkg_idx on nl2sql_knowledge (package_id, kind) where enabled_p;

comment on table nl2sql_knowledge is 'Esempi domanda->SQL e note di business, con embedding, per il recupero del contesto';
comment on column nl2sql_knowledge.enabled_p is 'Solo gli elementi abilitati finiscono nel prompt; i suggerimenti degli utenti nascono disabilitati';

-- Registro di tutte le domande: tracciabilità di domanda, SQL generato ed esito.
create table nl2sql_log (
    log_id          integer primary key default nextval('nl2sql_log_id_seq'),
    package_id      integer not null references apm_packages on delete cascade,
    user_id         integer references users on delete set null,
    question        text not null,
    sql_text        text,
    status          varchar(20) not null,   -- ok | not_answerable | rejected | error
    message         text,
    row_count       integer,
    gen_ms          integer,                -- tempo di embedding, recupero e generazione
    exec_ms         integer,                -- tempo di esecuzione sul DW
    feedback        varchar(10) check (feedback in ('good', 'bad')),
    creation_date   timestamptz not null default now()
);

create index nl2sql_log_pkg_idx on nl2sql_log (package_id, creation_date);
