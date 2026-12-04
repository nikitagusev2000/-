create extension if not exists pg_cron;
select cron.schedule('rpn-world-tick','*/5 * * * *','select public.rpn_tick();');