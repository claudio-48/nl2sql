<master>
<property name="doc(title)">@title;noquote@</property>
<property name="context">@context;noquote@</property>

<form method="get" action="">
  <p>
    <label for="question">Fai una domanda sui dati di vendita:</label><br>
    <textarea id="question" name="question" rows="3" cols="80"
              placeholder="Es.: Top 10 clienti per importo nel 2025">@question_html;noquote@</textarea>
  </p>
  <p>
    <input type="submit" value="Chiedi">
    <span>La risposta può richiedere alcune decine di secondi.</span>
  </p>
</form>

<if @has_result_p@ true>

  <if @status@ eq ok>
    <if @truncated_p@ true>
      <p><em>Risultato troncato: sono mostrate solo le prime righe.</em></p>
    </if>
    @result_html;noquote@
    <div id="nl2sql-chart" style="display:none; max-width: 900px;"></div>
  </if>
  <else>
    <if @status@ eq not_answerable>
      <p><strong>Questa domanda non può essere risolta con i dati disponibili.</strong>
      @message_html;noquote@</p>
    </if>
    <else>
      <p><strong>Non sono riuscito a rispondere.</strong> @message_html;noquote@</p>
    </else>
  </else>

  <if @sql_html@ ne "">
      <h3>Query SQL generata</h3>
      <p>@sql_html;noquote@</p>
      <if @timing@ ne "">
        <p><small>@timing@</small></p>
      </if>
  </if>

  <if @status@ eq ok and @log_id@ ne "">
    <p>
      Il risultato è corretto?
      <a href="feedback?log_id=@log_id@&amp;verdict=good">Sì</a> |
      <a href="feedback?log_id=@log_id@&amp;verdict=bad">No</a>
    </p>
  </if>

</if>

<if @can_admin_p@ true>
  <p><a href="admin/">Gestione della base di conoscenza</a></p>
</if>

<if @status@ eq ok>
    <script language="JavaScript" type="text/javascript" <if @::__csp_nonce@ not nil> nonce="@::__csp_nonce;literal@"</if>>
	(function () {
	// Il grafico compare solo se plotly.min.js è presente in www/resources,
	// ci sono tra 2 e 8 righe e l'ultima colonna è numerica.
	var d = @data_json;noquote@;
	if (!d || typeof Plotly === 'undefined' || d.rows.length < 2 || d.rows.length > 8 || d.columns.length < 2) { return; }
	var last = d.columns.length - 1;
	var ys = d.rows.map(function (r) { return parseFloat(r[last]); });
	if (ys.some(isNaN)) { return; }
	var xs = d.rows.map(function (r) { return r.slice(0, last).join(' - '); });
	var el = document.getElementById('nl2sql-chart');
	el.style.display = 'block';
	Plotly.newPlot(el, [{type: 'bar', x: xs, y: ys}],
        {margin: {t: 20}, yaxis: {title: d.columns[last]}}, {responsive: true});
	})();	
    </script>
</if>

