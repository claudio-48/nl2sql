<master>
<property name="doc(title)">@title;noquote@</property>
<property name="context">@context;noquote@</property>

<p>
  <a href="item-add">Aggiungi un elemento</a> |
  <a href="seed">Carica gli esempi iniziali</a>
</p>

<h2>Esempi e note</h2>
<p>Solo gli elementi abilitati entrano nel prompt. Le coppie proposte dagli utenti (giudizio positivo) arrivano disabilitate: rivedile e abilitale.</p>
<table class="list">
  <thead><tr><th>Tipo</th><th>Domanda</th><th>Contenuto</th><th>Abilitato</th><th></th></tr></thead>
  <tbody>
  <multiple name="items">
    <tr>
      <td>@items.kind@</td>
      <td>@items.question@</td>
      <td><code>@items.content_short@</code></td>
      <td><if @items.enabled_p@ eq t>sì</if><else>no</else></td>
      <td><a href="@items.toggle_url@">cambia</a></td>
    </tr>
  </multiple>
  </tbody>
</table>

<h2>Ultime domande</h2>
<table class="list">
  <thead><tr><th>Quando</th><th>Utente</th><th>Domanda</th><th>Esito</th><th>Giudizio</th></tr></thead>
  <tbody>
  <multiple name="recent">
    <tr>
      <td>@recent.created@</td>
      <td>@recent.user_name@</td>
      <td>@recent.question@</td>
      <td>@recent.status@</td>
      <td>@recent.feedback@</td>
    </tr>
  </multiple>
  </tbody>
</table>
