ad_page_contract {
    Domande in linguaggio naturale sul Data Warehouse: risultato, grafico e query SQL generata.
} {
    {question:trim ""}
}

set package_id [ad_conn package_id]
set user_id    [auth::require_login]
permission::require_permission -object_id $package_id -privilege read

# Add plotly.min.js to head
template::head::add_javascript -src "/resources/nl2sql/plotly.min.js"

set title "Interroga il Data Warehouse"
set context [list $title]
set can_admin_p [permission::permission_p -object_id $package_id -privilege admin]

set question_html [ad_quotehtml $question]
set has_result_p 0
set status ""
set sql_html ""
set message_html ""
set result_html ""
set data_json "null"
set log_id ""
set timing ""
set truncated_p 0

if {$question ne ""} {
    set has_result_p 1
    set r [nl2sql::ask -package_id $package_id -user_id $user_id -question $question]

    set status       [dict get $r status]
    set sql_html     [ad_quotehtml [dict get $r sql]]
    set message_html [ad_quotehtml [dict get $r message]]
    set log_id       [dict get $r log_id]
    set truncated_p  [dict get $r truncated_p]

    if {[dict get $r gen_ms] ne ""} {
        set timing "generazione [format %.1f [expr {[dict get $r gen_ms] / 1000.0}]] s"
        if {[dict get $r exec_ms] ne ""} {
            append timing ", esecuzione [dict get $r exec_ms] ms"
        }
    }

    if {$status eq "ok"} {
        set columns [dict get $r columns]
        set rows    [dict get $r rows]

        # tabella
        set th ""
        foreach c $columns {
            append th "<th>[ad_quotehtml $c]</th>"
        }
        set trs ""
        foreach row $rows {
            append trs "<tr>"
            foreach v $row {
                append trs "<td>[ad_quotehtml $v]</td>"
            }
            append trs "</tr>\n"
        }
        set result_html "<table class=\"list\"><thead><tr>$th</tr></thead><tbody>\n$trs</tbody></table>"

        # dati per il grafico (stringhe: la conversione in numeri la fa il browser);
        # ns_json value vuole triple NOME TIPO VALORE, con l'indice come nome per gli array
        set jc [list]
        set i 0
        foreach c $columns {
            lappend jc $i string $c
            incr i
        }
        set jr [list]
        set i 0
        foreach row $rows {
            set cells [list]
            set j 0
            foreach v $row {
                lappend cells $j string $v
                incr j
            }
            lappend jr $i array $cells
            incr i
        }
        set data_json [ns_json value -type object [list columns array $jc rows array $jr]]
        # evita che un "</script>" nei dati chiuda il tag
        set data_json [string map [list "</" "<\\/"] $data_json]
    }
}
