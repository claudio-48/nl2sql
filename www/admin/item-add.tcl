ad_page_contract {
    Aggiunge un esempio domanda/SQL o una nota alla base di conoscenza.
} {}

set package_id [ad_conn package_id]
set user_id    [ad_conn user_id]
permission::require_permission -object_id $package_id -privilege admin

set title "Aggiungi un elemento"
set context [list [list "./" "Base di conoscenza NL2SQL"] $title]

ad_form -name item -form {
    {kind:text(select)
        {label "Tipo"}
        {options {{"Esempio domanda e SQL" qa} {"Nota sul Data Warehouse" doc}}}
    }
    {question:text(textarea),optional
        {label "Domanda"}
        {html {rows 2 cols 80}}
        {help_text "Solo per gli esempi."}
    }
    {content:text(textarea)
        {label "SQL o testo della nota"}
        {html {rows 10 cols 80}}
    }
} -validate {
    {question
        {$kind ne "qa" || [string trim $question] ne ""}
        "Per un esempio la domanda è obbligatoria."
    }
} -on_submit {
    nl2sql::knowledge_add -package_id $package_id -kind $kind \
        -question [string trim $question] -content [string trim $content] -user_id $user_id
} -after_submit {
    ad_returnredirect "./"
    ad_script_abort
}
