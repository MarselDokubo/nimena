-- Staged after 025. Honorary endorsement events use the shared recipient-scoped inbox.
begin;
create function nimena_v3_config.capture_honorary_notice() returns trigger language plpgsql set search_path='' as $$
declare owner_id uuid; kind text; recipient uuid;
begin
 if tg_op='INSERT' then
  kind:='honorary_endorsement_requested'; recipient:=new.nominator_id;
 elsif new.state is distinct from old.state and new.state in ('endorsed','declined','withdrawn','replaced') then
  kind:='honorary_endorsement_'||new.state;
  select c.owner_id into owner_id from nimena_v3_config.intake_cases c where c.id=new.case_id;
  recipient:=owner_id;
 else return new;
 end if;
 perform nimena_v3_config.add_lifecycle_notice(recipient,new.case_id,new.case_revision,kind,new.id::text||':'||new.state);
 return new;
end$$;
revoke all on function nimena_v3_config.capture_honorary_notice() from public,anon,authenticated,service_role;
create trigger v3_notice_honorary_endorsement after insert or update of state on nimena_v3_config.honorary_endorsements for each row execute function nimena_v3_config.capture_honorary_notice();
commit;
