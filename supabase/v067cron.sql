select cron.schedule('rpn-npc-social','*/5 * * * *','select public.npc_social_tick();');
select cron.schedule('rpn-npc-dialogue','*/5 * * * *','select public.npc_dialogue_tick();');
