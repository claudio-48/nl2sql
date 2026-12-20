ad_library {
    Procedure di NL2SQL: da una domanda in italiano a una query SQL sul Data Warehouse,
    usando Ollama (embedding e generazione) e pgvector (recupero del contesto).
}

package require json
package require json::write

::json::write indented 0
::json::write aligned 0

namespace eval nl2sql {}

# ---------------------------------------------------------------------------
# Utilità
# ---------------------------------------------------------------------------

ad_proc -private nl2sql::param {
    -package_id:required
    name
    default
} {
    Legge un parametro dell'istanza del package.
} {
    return [parameter::get -package_id $package_id -parameter $name -default $default]
}

ad_proc -private nl2sql::dbn_args {
    -package_id:required
} {
    Restituisce "-dbn nome" se è configurato un pool dedicato al DW, altrimenti una lista vuota.
} {
    set dbn [nl2sql::param -package_id $package_id dw_dbn ""]
    if {$dbn eq ""} {
        return [list]
    }
    return [list -dbn $dbn]
}

ad_proc -private nl2sql::ollama_post {
    -package_id:required
    -path:required
    -payload:required
} {
    POST JSON verso Ollama. Restituisce il corpo della risposta come dict.
    Usa ns_http di NaviServer.
} {
    set base    [nl2sql::param -package_id $package_id ollama_url "http://127.0.0.1:11434"]
    set timeout [nl2sql::param -package_id $package_id ollama_timeout_s 300]

    set hdrs [ns_set create]
    ns_set put $hdrs Content-Type "application/json"

    set r [ns_http run -method POST -headers $hdrs -body $payload -timeout $timeout ${base}${path}]
    set status [dict get $r status]
    if {$status != 200} {
        error "Ollama ha risposto con stato $status: [string range [dict get $r body] 0 300]"
    }
    return [::json::json2dict [dict get $r body]]
}

# ---------------------------------------------------------------------------
# Embedding e recupero del contesto
# ---------------------------------------------------------------------------

ad_proc -private nl2sql::embed {
    -package_id:required
    -text:required
    {-kind query}
} {
    Calcola l'embedding di un testo con Ollama. Restituisce il vettore nel formato
    letterale di pgvector, ad es. [0.1,0.2,...].
    -kind: "query" per le domande, "document" per gli elementi della base di conoscenza.
} {
    set model [nl2sql::param -package_id $package_id embed_model "nomic-embed-text"]

    # nomic-embed-text lavora meglio con un prefisso che indica il tipo di testo
    if {$kind eq "query"} {
        set prefix "search_query: "
    } else {
        set prefix "search_document: "
    }

    set payload [::json::write object \
                     model [::json::write string $model] \
                     input [::json::write string "${prefix}${text}"]]
    set d [nl2sql::ollama_post -package_id $package_id -path /api/embed -payload $payload]
    set vec [lindex [dict get $d embeddings] 0]
    return "\[[join $vec ,]\]"
}

ad_proc -private nl2sql::retrieve {
    -package_id:required
    -embedding:required
    {-kind qa}
    {-k 4}
} {
    Elementi abilitati della base di conoscenza più simili alla domanda.
    Restituisce una lista di coppie {question content}.
} {
    return [db_list_of_lists get_knowledge {
        select question, content
        from   nl2sql_knowledge
        where  package_id = :package_id
        and    enabled_p
        and    kind = :kind
        and    embedding is not null
        order  by embedding <=> cast(:embedding as vector)
        limit  :k
    }]
}

ad_proc -public nl2sql::knowledge_add {
    -package_id:required
    -kind:required
    {-question ""}
    -content:required
    {-enabled_p t}
    {-user_id ""}
} {
    Aggiunge un elemento alla base di conoscenza (kind: qa o doc) calcolandone l'embedding.
    Per gli esempi 'qa' l'embedding è quello della domanda, per le note quello del testo.
} {
    if {$kind eq "qa"} {
        set text $question
    } else {
        set text $content
    }
    set emb [nl2sql::embed -package_id $package_id -text $text -kind document]
    set item_id [db_nextval nl2sql_item_id_seq]
    db_dml insert_item {
        insert into nl2sql_knowledge
            (item_id, package_id, kind, question, content, embedding, enabled_p, creation_user)
        values
            (:item_id, :package_id, :kind, :question, :content, cast(:emb as vector), :enabled_p, :user_id)
    }
    return $item_id
}

# ---------------------------------------------------------------------------
# Prompt
# ---------------------------------------------------------------------------

ad_proc -private nl2sql::schema_context {
    -package_id:required
} {
    Descrive al modello la vista del DW leggendo nomi, tipi e commenti di colonna dal catalogo.
    I commenti sono la documentazione: più sono curati, migliori sono le query generate.
} {
    set view      [nl2sql::param -package_id $package_id dw_view mis_dw]
    set dbn_args  [nl2sql::dbn_args -package_id $package_id]

    set cols [db_list_of_lists {*}$dbn_args get_view_columns {
        select a.attname,
               format_type(a.atttypid, a.atttypmod),
               coalesce(d.description, '')
        from   pg_attribute a
               join pg_class c on c.oid = a.attrelid
               left join pg_description d on d.objoid = a.attrelid and d.objsubid = a.attnum
        where  c.relname = :view
        and    c.relkind in ('v', 'r')
        and    a.attnum > 0
        and    not a.attisdropped
        order  by a.attnum
    }]

    set text "Vista $view (una riga per riga d'ordine). Colonne:\n"
    foreach c $cols {
        lassign $c name type descr
        append text "- $name ($type)"
        if {$descr ne ""} {
            append text ": $descr"
        }
        append text "\n"
    }
    return $text
}

ad_proc -private nl2sql::build_prompt {
    -package_id:required
    -question:required
    -examples:required
    -notes:required
} {
    Costruisce prompt di sistema e prompt utente. Restituisce un dict con le chiavi system e prompt.
} {
    set view   [nl2sql::param -package_id $package_id dw_view mis_dw]
    set schema [nl2sql::schema_context -package_id $package_id]

    set system "Sei un assistente che traduce domande in italiano in una singola query SQL per PostgreSQL.
Regole:
- Rispondi solo con la query SQL, senza spiegazioni e senza markdown.
- Scrivi una sola istruzione SELECT (o WITH ... SELECT) e usa solo la vista $view.
- Per importi, venduto o fatturato usa sum(amount); per le quantità usa sum(quantity). L'importo è quello delle righe d'ordine, IVA esclusa.
- Nel DW non esistono costi, margini, prezzi unitari né dati di fatturazione. Se la domanda ne ha bisogno rispondi solo con: -- NON_RISPONDIBILE: motivo
- Per l'anno corrente usa extract(year from current_date).
- Usa i nomi di colonna esattamente come elencati e dai alle colonne calcolate alias chiari in italiano.

$schema"

    set p ""
    if {[llength $notes] > 0} {
        append p "Note sul Data Warehouse:\n"
        foreach n $notes {
            append p "- [lindex $n 1]\n"
        }
        append p "\n"
    }
    if {[llength $examples] > 0} {
        append p "Esempi di domande con la query corretta:\n\n"
        foreach e $examples {
            lassign $e q sql
            append p "Domanda: $q\nSQL:\n$sql\n\n"
        }
    }
    append p "Domanda: $question\nSQL:\n"

    return [list system $system prompt $p]
}

ad_proc -private nl2sql::generate {
    -package_id:required
    -system:required
    -prompt:required
} {
    Chiede al modello la query SQL. Temperatura 0 per risposte ripetibili.
} {
    set model [nl2sql::param -package_id $package_id gen_model "qwen2.5-coder:7b"]

    set payload [::json::write object \
                     model   [::json::write string $model] \
                     system  [::json::write string $system] \
                     prompt  [::json::write string $prompt] \
                     stream  false \
                     options [::json::write object temperature 0 num_ctx 8192 num_predict 600]]
    set d [nl2sql::ollama_post -package_id $package_id -path /api/generate -payload $payload]
    return [dict get $d response]
}

# ---------------------------------------------------------------------------
# Controllo ed esecuzione
# ---------------------------------------------------------------------------

ad_proc -private nl2sql::clean_sql {
    -text:required
} {
    Estrae l'SQL dalla risposta del modello: toglie blocchi markdown e il punto e virgola finale.
} {
    set s [string trim $text]
    if {[string first "```" $s] >= 0} {
        set parts [split [string map [list "```" \u0001] $s] \u0001]
        set s [lindex $parts 1]
        regsub -nocase {^\s*sql\s+} $s "" s
    }
    regsub {;\s*$} [string trim $s] "" s
    return [string trim $s]
}

ad_proc -private nl2sql::validate {
    -sql:required
    -view:required
} {
    Controlli di primo livello sulla query generata. Restituisce una stringa vuota se
    la query è accettabile, altrimenti il motivo del rifiuto.
    ATTENZIONE: non sostituisce i permessi del database. La protezione vera è un ruolo
    di sola lettura con SELECT solo sulla vista, più lo statement_timeout.
} {
    set s [string tolower $sql]
    regsub -all {/\*.*?\*/} $s " " s
    regsub -all -- {--[^\n]*} $s " " s
    regsub -all {'(?:[^']|'')*'} $s "''" s

    if {![regexp {^\s*(select|with)\y} $s]} {
        return "La query deve iniziare con SELECT o WITH."
    }
    if {[string first ";" $s] >= 0} {
        return "È ammessa una sola istruzione."
    }
    if {[regexp {\y(insert|update|delete|drop|alter|create|truncate|grant|revoke|copy|vacuum|call|execute|merge|lock|listen|notify|set|reset|into|information_schema|pg_[a-z_]+|dblink[a-z_]*|lo_[a-z_]+)\y} $s -> bad]} {
        return "Parola non ammessa nella query: $bad."
    }
    if {![regexp "\\y[string tolower $view]\\y" $s]} {
        return "La query non usa la vista $view."
    }
    return ""
}

ad_proc -private nl2sql::run_query {
    -package_id:required
    -sql:required
} {
    Esegue la query in una transazione di sola lettura, con timeout, sul pool del DW.
    Restituisce un dict con columns, rows e truncated_p.
} {
    set dbn_args [nl2sql::dbn_args -package_id $package_id]
    set max_rows [expr {int([nl2sql::param -package_id $package_id max_rows 500])}]
    set stmt_ms  [expr {int([nl2sql::param -package_id $package_id statement_timeout_ms 20000])}]

    set wrapped "select * from (\n$sql\n) as nl2sql_q limit [expr {$max_rows + 1}]"

    set columns [list]
    set rows [list]
    set err_msg ""

    db_with_handle {*}$dbn_args db {
        ns_db dml $db "begin"
        if {[catch {
            ns_db dml $db "set transaction read only"
            ns_db dml $db "set local statement_timeout = $stmt_ms"
            set row [ns_db select $db $wrapped]
            set n [ns_set size $row]
            for {set i 0} {$i < $n} {incr i} {
                lappend columns [ns_set key $row $i]
            }
            while {[ns_db getrow $db $row]} {
                set r [list]
                for {set i 0} {$i < $n} {incr i} {
                    lappend r [ns_set value $row $i]
                }
                lappend rows $r
            }
        } err_msg]} {
            # err_msg contiene l'errore; la transazione viene comunque chiusa
        } else {
            set err_msg ""
        }
        catch {ns_db dml $db "rollback"}
    }

    if {$err_msg ne ""} {
        error $err_msg
    }

    set truncated_p 0
    if {[llength $rows] > $max_rows} {
        set rows [lrange $rows 0 [expr {$max_rows - 1}]]
        set truncated_p 1
    }
    return [list columns $columns rows $rows truncated_p $truncated_p]
}

# ---------------------------------------------------------------------------
# Pipeline completa
# ---------------------------------------------------------------------------

ad_proc -public nl2sql::ask {
    -package_id:required
    -user_id:required
    -question:required
} {
    Pipeline completa: embedding, recupero, prompt, generazione, controllo, esecuzione, registro.
    Restituisce un dict con: status (ok, not_answerable, rejected, error), sql, message,
    columns, rows, truncated_p, gen_ms, exec_ms, log_id.
} {
    set result [dict create status error sql "" message "" columns [list] rows [list] \
                    truncated_p 0 gen_ms "" exec_ms "" log_id ""]

    set view [nl2sql::param -package_id $package_id dw_view mis_dw]
    set k    [expr {int([nl2sql::param -package_id $package_id top_k_examples 4])}]

    if {[catch {
        set t0 [clock milliseconds]

        set emb      [nl2sql::embed -package_id $package_id -text $question -kind query]
        set examples [nl2sql::retrieve -package_id $package_id -embedding $emb -kind qa -k $k]
        set notes    [nl2sql::retrieve -package_id $package_id -embedding $emb -kind doc -k 3]

        set p [nl2sql::build_prompt -package_id $package_id -question $question \
                   -examples $examples -notes $notes]
        set raw [nl2sql::generate -package_id $package_id \
                     -system [dict get $p system] -prompt [dict get $p prompt]]

        dict set result gen_ms [expr {[clock milliseconds] - $t0}]

        set sql [nl2sql::clean_sql -text $raw]
        dict set result sql $sql

        if {[regexp {^\s*--\s*NON_RISPONDIBILE:?\s*(.*)$} $sql -> why]} {
            dict set result status not_answerable
            dict set result message [string trim $why]
        } else {
            set why [nl2sql::validate -sql $sql -view $view]
            if {$why ne ""} {
                dict set result status rejected
                dict set result message $why
            } else {
                set t1 [clock milliseconds]
                set q [nl2sql::run_query -package_id $package_id -sql $sql]
                dict set result exec_ms [expr {[clock milliseconds] - $t1}]
                dict set result columns [dict get $q columns]
                dict set result rows [dict get $q rows]
                dict set result truncated_p [dict get $q truncated_p]
                dict set result status ok
            }
        }
    } err]} {
        dict set result status error
        dict set result message $err
    }

    # Registro: un errore qui non deve far fallire la risposta
    catch {
        set log_id [db_nextval nl2sql_log_id_seq]
        set sql_text  [dict get $result sql]
        set status    [dict get $result status]
        set message   [dict get $result message]
        set row_count [llength [dict get $result rows]]
        set gen_ms    [dict get $result gen_ms]
        set exec_ms   [dict get $result exec_ms]
        db_dml insert_log {
            insert into nl2sql_log
                (log_id, package_id, user_id, question, sql_text, status, message, row_count, gen_ms, exec_ms)
            values
                (:log_id, :package_id, :user_id, :question, :sql_text, :status, :message, :row_count, :gen_ms, :exec_ms)
        }
        dict set result log_id $log_id
    }

    return $result
}

# ---------------------------------------------------------------------------
# Contenuti iniziali
# ---------------------------------------------------------------------------

ad_proc -public nl2sql::seed_examples {
    -package_id:required
    {-user_id ""}
} {
    Carica esempi e note iniziali per lo schema mis_dw. Gli elementi già presenti vengono saltati.
    Da rivedere e completare con domande reali degli utenti.
} {
    set docs {
        "Utilizzare principalmente la vista 'mis_dw' invece di fare join manuali."
        "I sinonimi venduto e ordinato si riferiscono alla somma di mis_dw.amount e rappresentano l'importo totale netto delle vendite in Euro, IVA esclusa."
	"La quantità ordinata è la colonna quantity. Non esistono costi, margini né dati di fatturazione."
        "Per filtrare per mese usa year_and_month nel formato AAAAMM (ad es. 202503 per marzo 2025). alpha_month contiene il nome del mese in italiano con l'iniziale maiuscola (Gennaio, Febbraio, ...); alpha_month_short l'abbreviazione in maiuscolo (GEN, FEB, ...)."
        "Per i trimestri usa year_and_quarter nel formato AAAAT (ad es. 20252 per il secondo trimestre 2025) oppure alpha_quarter (1Trim, 2Trim, 3Trim, 4Trim)."
        "Un cliente si identifica con customer_code e customer_description, un prodotto con product_code e product_description, la categoria merceologica con category_code e category_description, la zona di vendita con sale_zones_code e sale_zones_description, il rappresentante con sale_reps_code e sale_reps_description."
    "Quando l'utente chiede 'zona di vendita', 'zona' o 'territorio', la colonna da usare nelle dimensioni o nei gruppi è sempre 'sale_zones_description'."
    "Quando l'utente chiede 'venditore', 'rappresentante' o 'agente', la colonna da usare è sempre 'sale_reps_description'."
    "Non confondere mai 'sale_zones_description' (zone geografiche) con 'sale_reps_description' (agenti di vendita)."
    "Quando l'utente chiede 'tipo_prodotto', la colonna da usare nelle dimensioni o nei gruppi è sempre 'category_description'."
    "Quando l'utente chiede 'prodotto' o 'articolo' la colonna da usare nelle dimensioni o nei gruppi è sempre 'product_description'."    
    }

    set examples {
        {"Top 10 clienti per importo nel 2025"
"select customer_code, customer_description, sum(amount) as importo
from mis_dw
where year = 2025
group by customer_code, customer_description
order by importo desc
limit 10"}
        {"Importo per mese nel 2025"
"select year_and_month, alpha_month, sum(amount) as importo
from mis_dw
where year = 2025
group by year_and_month, alpha_month
order by year_and_month"}
        {"Confronto tra 2025 e 2024 dell'importo per categoria merceologica"
"select category_code, category_description,
       sum(amount) filter (where year = 2025) as importo_2025,
       sum(amount) filter (where year = 2024) as importo_2024
from mis_dw
where year in (2024, 2025)
group by category_code, category_description
order by importo_2025 desc nulls last"}
        {"Clienti con il calo maggiore di importo rispetto all'anno scorso, a parità di periodo"
"with periodi as (
  select customer_code, customer_description,
         sum(amount) filter (where order_date >= date_trunc('year', current_date)::date) as corrente,
         sum(amount) filter (where order_date >= date_trunc('year', current_date)::date - interval '1 year'
                               and order_date <= current_date - interval '1 year') as precedente
  from mis_dw
  where order_date >= date_trunc('year', current_date)::date - interval '1 year'
  group by customer_code, customer_description
)
select customer_code, customer_description,
       coalesce(corrente, 0) as importo_anno_corrente,
       coalesce(precedente, 0) as importo_stesso_periodo_anno_precedente,
       coalesce(corrente, 0) - coalesce(precedente, 0) as variazione
from periodi
order by variazione asc
limit 10"}
        {"Importo per zona di vendita nel secondo trimestre 2025"
"select sale_zones_code, sale_zones_description, sum(amount) as importo
from mis_dw
where year_and_quarter = 20252
group by sale_zones_code, sale_zones_description
order by importo desc"}
        {"Quantità venduta per prodotto a marzo 2025"
"select product_code, product_description, sum(quantity) as quantita
from mis_dw
where year_and_month = 202503
group by product_code, product_description
order by quantita desc"}
        {"Importo 2025 per rappresentante e tipo cliente"
"select sale_reps_code, sale_reps_description, customer_type, sum(amount) as importo
from mis_dw
where year = 2025
group by sale_reps_code, sale_reps_description, customer_type
order by sale_reps_code, importo desc"}
	{"Mostra il totale venduto per rappresentante negli anni dal 2023 al 2025, aggiungendo dopo ogni periodo tranne il primo, lo scostamento percentuale rispetto al periodo precedente."
	   "SELECT sale_reps_description,
            COALESCE(SUM(amount) FILTER (WHERE year = 2023), 0.000) AS venduto_2023,
            COALESCE(SUM(amount) FILTER (WHERE year = 2024), 0.000) AS venduto_2024,
            CASE 
              WHEN COALESCE(SUM(amount) FILTER (WHERE year = 2023), 0) = 0 THEN NULL
              ELSE ROUND(
                (COALESCE(SUM(amount) FILTER (WHERE year = 2024), 0) 
                - COALESCE(SUM(amount) FILTER (WHERE year = 2023), 0)) 
                / COALESCE(SUM(amount) FILTER (WHERE year = 2023), 0) * 100
                , 2)
            END AS Scost_2024_vs_2023,
            COALESCE(SUM(amount) FILTER (WHERE year = 2025), 0.000) AS venduto_2025,
            CASE 
              WHEN COALESCE(SUM(amount) FILTER (WHERE year = 2024), 0) = 0 THEN NULL
                ELSE ROUND(
                  (COALESCE(SUM(amount) FILTER (WHERE year = 2025), 0) 
                  - COALESCE(SUM(amount) FILTER (WHERE year = 2024), 0)) 
                  / COALESCE(SUM(amount) FILTER (WHERE year = 2024), 0) * 100
                  , 2)
            END AS Scost_2025_vs_2024,
            SUM(amount) AS totale_periodo
        FROM mis_dw
        WHERE year BETWEEN 2023 AND 2025
        GROUP BY sale_reps_description
	ORDER BY totale_periodo DESC"
	}
    }

    set added 0
    foreach d $docs {
        if {![db_string dup_doc {
            select count(*) from nl2sql_knowledge
            where package_id = :package_id and kind = 'doc' and content = :d
        }]} {
            nl2sql::knowledge_add -package_id $package_id -kind doc -content $d -user_id $user_id
            incr added
        }
    }
    foreach e $examples {
        lassign $e q sql
        if {![db_string dup_qa {
            select count(*) from nl2sql_knowledge
            where package_id = :package_id and kind = 'qa' and content = :sql
        }]} {
            nl2sql::knowledge_add -package_id $package_id -kind qa -question $q -content $sql -user_id $user_id
            incr added
        }
    }
    return $added
}
