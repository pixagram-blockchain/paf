-- Pixa: hive.process_operation with the operations jsonb_populate_record cannot read: the accounts and keys of an
-- authority are pairs in JSON, and the extensions of proposals and recurrent transfers are a list there, a record in SQL.

CREATE OR REPLACE PROCEDURE haf_admin_test_given()
LANGUAGE 'plpgsql'
AS
$BODY$
DECLARE
  __auth TEXT := '{"weight_threshold": 2, "account_auths": [["carol", 1]], "key_auths": [["PIX8JH4fTJr73FQimysjmXCEh2UvRwZsG6ftjxsVTmYCeEehZgh25", 1]]}';
  __asset TEXT := '{"amount": "1000", "precision": 3, "nai": "@@000000021"}';
BEGIN
  CREATE TABLE public.pair_ops( id INT, op_type_id SMALLINT, body_value JSONB );
  CREATE TABLE public.pair_seen( id INT, what TEXT );

  INSERT INTO public.pair_ops
  SELECT v.id, v.op_type_id, replace( replace( v.body, '"AUTH"', __auth ), '"ASSET"', __asset )::JSONB
  FROM ( VALUES
    ( 9, 9, '{"fee": "ASSET", "creator": "alice", "new_account_name": "bob", "owner": "AUTH", "active": "AUTH", "posting": "AUTH", "memo_key": "PIX8JH4fTJr73FQimysjmXCEh2UvRwZsG6ftjxsVTmYCeEehZgh25", "json_metadata": "{}"}' ),
    ( 10, 10, '{"account": "bob", "posting": "AUTH", "memo_key": "PIX8JH4fTJr73FQimysjmXCEh2UvRwZsG6ftjxsVTmYCeEehZgh25", "json_metadata": ""}' ),
    ( 23, 23, '{"creator": "alice", "new_account_name": "bob", "owner": "AUTH", "active": "AUTH", "posting": "AUTH", "memo_key": "PIX8JH4fTJr73FQimysjmXCEh2UvRwZsG6ftjxsVTmYCeEehZgh25", "json_metadata": "{}", "extensions": []}' ),
    ( 24, 24, '{"recovery_account": "alice", "account_to_recover": "bob", "new_owner_authority": "AUTH", "extensions": []}' ),
    ( 25, 25, '{"account_to_recover": "bob", "new_owner_authority": "AUTH", "recent_owner_authority": "AUTH", "extensions": []}' ),
    ( 41, 41, '{"fee": "ASSET", "delegation": {"amount": "0", "precision": 6, "nai": "@@000000037"}, "creator": "alice", "new_account_name": "bob", "owner": "AUTH", "active": "AUTH", "posting": "AUTH", "memo_key": "PIX8JH4fTJr73FQimysjmXCEh2UvRwZsG6ftjxsVTmYCeEehZgh25", "json_metadata": "{}", "extensions": []}' ),
    ( 43, 43, '{"account": "bob", "active": "AUTH", "json_metadata": "", "posting_json_metadata": "{\"profile\": 1}", "extensions": []}' ),
    ( 47, 47, '{"proposal_id": 7, "creator": "alice", "daily_pay": "ASSET", "subject": "art", "permlink": "art", "extensions": [{"type": "update_proposal_end_date", "value": {"end_date": "2027-03-01T00:00:00"}}]}' ),
    ( 48, 47, '{"proposal_id": 8, "creator": "alice", "daily_pay": "ASSET", "subject": "art", "permlink": "art", "extensions": []}' ),
    ( 49, 49, '{"from": "alice", "to": "bob", "amount": "ASSET", "memo": "rent", "recurrence": 24, "executions": 5, "extensions": [{"type": "recurrent_transfer_pair_id", "value": {"pair_id": 3}}]}' ),
    ( 50, 49, '{"from": "alice", "to": "bob", "amount": "ASSET", "memo": "rent", "recurrence": 24, "executions": 5, "extensions": []}' ),
    ( 83, 83, '{"from": "alice", "to": "bob", "amount": "ASSET", "memo": "rent", "remaining_executions": 4, "extensions": []}' ),
    ( 84, 84, '{"from": "alice", "to": "bob", "amount": "ASSET", "memo": "rent", "consecutive_failures": 1, "remaining_executions": 3, "deleted": false, "extensions": []}' )
  ) AS v( id, op_type_id, body );
END;
$BODY$
;

CREATE OR REPLACE PROCEDURE haf_admin_test_when()
LANGUAGE 'plpgsql'
AS
$BODY$
DECLARE
  __type RECORD;
BEGIN
  -- one function for each type of operation, which writes down the record it was given
  FOR __type IN
    SELECT unnest( ARRAY[ 'account_create', 'account_update', 'create_claimed_account', 'request_account_recovery', 'recover_account',
      'account_create_with_delegation', 'account_update2', 'update_proposal', 'recurrent_transfer', 'fill_recurrent_transfer', 'failed_recurrent_transfer' ] ) AS name
  LOOP
    EXECUTE format( 'CREATE FUNCTION public.on_pair( op public.pair_ops, o hive.%I ) RETURNS VOID LANGUAGE sql AS
      $$ INSERT INTO public.pair_seen VALUES ( op.id, to_jsonb( o )::TEXT ) $$', __type.name || '_operation' );
  END LOOP;

  PERFORM hive.process_operation( o, 'public', 'on_pair' ) FROM public.pair_ops o ORDER BY o.id;
END;
$BODY$
;

CREATE OR REPLACE PROCEDURE haf_admin_test_then()
LANGUAGE 'plpgsql'
AS
$BODY$
DECLARE
  -- weight_treshold is how the column of hive.authority is spelled
  __auth JSONB := '{"weight_treshold": 2, "account_auths": [{"name": "carol", "weight": 1}], "key_auths": [{"public_key": "PIX8JH4fTJr73FQimysjmXCEh2UvRwZsG6ftjxsVTmYCeEehZgh25", "weight": 1}]}';
  __row RECORD;
BEGIN
  ASSERT ( SELECT array_agg( s.id ORDER BY s.id ) FROM public.pair_seen s ) = ARRAY[ 9, 10, 23, 24, 25, 41, 43, 47, 48, 49, 50, 83, 84 ], 'each operation is given to the function of its type';

  -- the authorities an operation holds arrive whole, one it does not hold is NULL
  FOR __row IN
    SELECT o.id, a.key, a.value AS written, s.what::JSONB->a.key AS seen
    FROM public.pair_ops o JOIN public.pair_seen s USING( id ) CROSS JOIN LATERAL jsonb_each( o.body_value ) a
    WHERE a.key IN ( 'owner', 'active', 'posting', 'new_owner_authority', 'recent_owner_authority' )
  LOOP
    ASSERT __row.seen = __auth, format( 'operation %s, %s: %s became %s', __row.id, __row.key, __row.written, __row.seen );
  END LOOP;
  ASSERT ( SELECT s.what::JSONB->'owner' = 'null' FROM public.pair_seen s WHERE s.id = 10 ), 'an authority that is not in the operation';

  ASSERT ( SELECT string_agg( format( '%s=%s', s.id, s.what::JSONB #>> '{extensions,recurrent_transfer_pair_id,pair_id}' ), ' ' ORDER BY s.id ) FROM public.pair_seen s WHERE s.id IN ( 49, 50, 83, 84 ) ) = '49=3 50= 83= 84=', 'the pair of a recurrent transfer';
  ASSERT ( SELECT string_agg( format( '%s=%s', s.id, s.what::JSONB #>> '{extensions,update_proposal_end_date,end_date}' ), ' ' ORDER BY s.id ) FROM public.pair_seen s WHERE s.id IN ( 47, 48 ) ) = '47=2027-03-01T00:00:00 48=', 'the end date of a proposal';
  ASSERT ( SELECT s.what::JSONB #>> '{amount,amount}' || ' ' || ( s.what::JSONB->>'consecutive_failures' ) FROM public.pair_seen s WHERE s.id = 84 ) = '1000 1', 'the plain fields of a recurrent transfer that failed';

  -- empty metadata is NULL, as in the typed operations everywhere else
  ASSERT ( SELECT s.what::JSONB->'json_metadata' = 'null' AND s.what::JSONB->>'posting_json_metadata' = '{"profile": 1}' FROM public.pair_seen s WHERE s.id = 43 ), 'metadata of an account update';
END;
$BODY$
;
