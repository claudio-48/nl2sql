ad_page_contract {
    Abilita o disabilita un elemento della base di conoscenza.
} {
    item_id:naturalnum,notnull
}

set package_id [ad_conn package_id]
permission::require_permission -object_id $package_id -privilege admin

db_dml toggle_item {
    update nl2sql_knowledge
    set    enabled_p = not enabled_p
    where  item_id = :item_id
    and    package_id = :package_id
}

ad_returnredirect "./"
ad_script_abort
