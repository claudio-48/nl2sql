ad_page_contract {
    Carica gli esempi e le note iniziali per lo schema mis_dw.
} {}

set package_id [ad_conn package_id]
permission::require_permission -object_id $package_id -privilege admin

nl2sql::seed_examples -package_id $package_id -user_id [ad_conn user_id]

ad_returnredirect "./"
ad_script_abort
