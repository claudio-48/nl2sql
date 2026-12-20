ad_page_contract {
    Gestione della base di conoscenza e ultime domande.
} {}

set package_id [ad_conn package_id]
permission::require_permission -object_id $package_id -privilege admin

set title "Base di conoscenza NL2SQL"
set context [list $title]

db_multirow -extend {content_short toggle_url} items get_items {
    select item_id, kind, question, content, enabled_p
    from   nl2sql_knowledge
    where  package_id = :package_id
    order  by enabled_p, kind, item_id desc
} {
    set content_short [string range $content 0 160]
    set toggle_url [export_vars -base item-toggle {item_id}]
}

db_multirow -extend {user_name} recent get_recent {
    select log_id, user_id, question, status, feedback,
           to_char(creation_date, 'YYYY-MM-DD HH24:MI') as created
    from   nl2sql_log
    where  package_id = :package_id
    order  by log_id desc
    limit  20
} {
    set user_name [expr {$user_id eq "" ? "" : [person::name -person_id $user_id]}]
}
