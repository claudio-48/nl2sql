ad_page_contract {
    Registra il giudizio dell'utente su una risposta. Un giudizio positivo propone la coppia
    domanda/SQL alla base di conoscenza, ma disabilitata finché un amministratore non la approva.
} {
    log_id:naturalnum,notnull
    verdict:word,notnull
}

set package_id [ad_conn package_id]
set user_id    [auth::require_login]
permission::require_permission -object_id $package_id -privilege read

if {$verdict ni {good bad}} {
    ad_return_complaint 1 "Giudizio non valido."
    ad_script_abort
}

if {![db_0or1row get_log {
    select question, sql_text, user_id as log_user
    from   nl2sql_log
    where  log_id = :log_id
    and    package_id = :package_id
}] || $log_user != $user_id} {
    ad_return_complaint 1 "Risposta non trovata."
    ad_script_abort
}

db_dml set_feedback {
    update nl2sql_log set feedback = :verdict where log_id = :log_id
}

if {$verdict eq "good" && $sql_text ne ""} {
    catch {
        nl2sql::knowledge_add -package_id $package_id -kind qa \
            -question $question -content $sql_text -enabled_p f -user_id $user_id
    }
}

ad_returnredirect "./?[export_vars {question}]"
ad_script_abort
