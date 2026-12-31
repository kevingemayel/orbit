-- The Employees app is now called People. Two messages from 336 named it by the old name.
do $$ declare f text; d text; begin
  foreach f in array array['guard_provider_pay()', 'guard_provider_type()'] loop
    d := pg_get_functiondef(('public.' || f)::regprocedure);
    execute replace(d, '(Employees, Outsourcing)', '(People, Outsourcing)');
  end loop;
end $$;
