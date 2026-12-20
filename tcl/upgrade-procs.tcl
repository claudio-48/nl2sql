ad_library {

    Package upgrade.

    @author claudio.pasolini@comune.mantova.it
    @cvs-id $Id:

}

ad_proc nl2sql_upgrade_callback {
    -from_version_name:required
    -to_version_name:required
} {
    apm_upgrade_logic \
	-from_version_name $from_version_name \
	-to_version_name $to_version_name \
	-spec {
	    0.1d 2.1.1 {

	    }
	}
}

