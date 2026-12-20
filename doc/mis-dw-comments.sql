-- Commenti di colonna per la vista mis_dw.
--
-- NL2SQL legge nomi, tipi e commenti delle colonne della vista e li passa al modello:
-- i commenti sono la documentazione dello schema. Nello script originale i commenti
-- stanno sulle tabelle di base, non sulla vista, e alcuni mancano. Questo script:
--   1. aggiunge i commenti mancanti (testi neutri, DA RIVEDERE);
--   2. copia i commenti dalle tabelle di base alle colonne omonime di mis_dw.
-- Rieseguirlo dopo ogni modifica ai commenti di base o alla vista.

begin;

-- 1. commenti mancanti
comment on column product_dimension.product_code              is 'Codice prodotto';
comment on column product_dimension.product_description       is 'Descrizione del prodotto';
comment on column customer_dimension.customer_description     is 'Descrizione del cliente';
comment on column sale_zones_dimension.sale_zones_description is 'Descrizione della zona di vendita';
comment on column sale_reps_dimension.sale_reps_description   is 'Descrizione del rappresentante';

-- 2. propagazione alla vista
do $$
declare
    r record;
begin
    for r in
        select va.attname as view_col, d.description
        from   pg_attribute va
               join pg_class v  on v.oid = va.attrelid
               join pg_attribute ba on ba.attname = va.attname
               join pg_class b  on b.oid = ba.attrelid
               join pg_description d on d.objoid = b.oid and d.objsubid = ba.attnum
        where  v.relname = 'mis_dw' and v.relkind = 'v'
        and    va.attnum > 0 and not va.attisdropped
        and    b.relkind = 'r'
        and    b.relname in ('time_dimension', 'product_dimension', 'customer_dimension',
                             'sale_zones_dimension', 'sale_reps_dimension', 'order_lines_dw')
        and    ba.attnum > 0 and not ba.attisdropped
    loop
        execute format('comment on column mis_dw.%I is %L', r.view_col, r.description);
    end loop;
end
$$;

-- colonna con alias nella vista
comment on column mis_dw.order_date is 'Data dell''ordine (time_dimension.full_date)';

commit;
