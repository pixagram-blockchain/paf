-- Pixa: the virtual operations of pixacore 1.32.1 (hardfork 32) through HAF's functions:
-- convert_request_returned_operation (95) and account_restriction_changed_operation (96).

CREATE OR REPLACE PROCEDURE haf_admin_test_given()
LANGUAGE 'plpgsql'
AS
$BODY$
BEGIN
  -- operations as hive.process_operation takes them: any row with op_type_id and body_value
  CREATE TABLE public.hf32_ops( id INT, op_type_id SMALLINT, body_value JSONB );
  CREATE TABLE public.hf32_seen( id INT, what TEXT );

  INSERT INTO public.hf32_ops VALUES
    ( 1, 95, '{"owner": "alice","requestid": 1735344000,"amount": {"amount": "125000","nai": "@@000000013","precision": 3}}' ),
    ( 2, 96, '{"account": "bob","blacklist": "transfer","restricted": true}' ),
    ( 3, 96, '{"account": "bob","blacklist": "vote","restricted": true}' ),
    ( 4, 96, '{"account": "bob","blacklist": "transfer","restricted": false}' ),
    -- a witness that names two accounts; signed before the hardfork, the second property is not a list of names
    ( 5, 42, '{"owner": "carol","props": [["key","02d912ebc6358fe5b7d86964b9714b5e4d04c2d537c6f6305a2cdfcc22a0b0dc47"],["transfer_blacklist_add","0205616c69636503626f62"],["vote_blacklist_add","0102ff00"]],"extensions": []}' );
END;
$BODY$
;

CREATE OR REPLACE PROCEDURE haf_admin_test_when()
LANGUAGE 'plpgsql'
AS
$BODY$
BEGIN
  -- one function for each type of operation; made here because an update of the extension drops what refers to its types
  CREATE FUNCTION public.on_hf32( op public.hf32_ops, o hive.convert_request_returned_operation ) RETURNS VOID LANGUAGE sql AS
  $$ INSERT INTO public.hf32_seen VALUES ( op.id, concat_ws( ' ', (o.amount).amount, (o.amount).nai, 'back to', o.owner, 'from', o.requestid ) ) $$;
  CREATE FUNCTION public.on_hf32( op public.hf32_ops, o hive.account_restriction_changed_operation ) RETURNS VOID LANGUAGE sql AS
  $$ INSERT INTO public.hf32_seen VALUES ( op.id, concat_ws( ' ', o.account, o.blacklist, CASE WHEN o.restricted THEN 'starts' ELSE 'ends' END ) ) $$;
  CREATE FUNCTION public.on_hf32( op public.hf32_ops, o hive.witness_set_properties_operation ) RETURNS VOID LANGUAGE sql AS
  $$ INSERT INTO public.hf32_seen SELECT op.id, o.owner || ': ' || string_agg( p.name || '=' || p.value, ' ' ORDER BY p.name ) FROM unnest( o.props ) p WHERE p.name <> 'key' $$;

  PERFORM hive.process_operation( o, 'public', 'on_hf32' ) FROM public.hf32_ops o ORDER BY o.id;
END;
$BODY$
;

CREATE OR REPLACE PROCEDURE haf_admin_test_then()
LANGUAGE 'plpgsql'
AS
$BODY$
DECLARE
  __op JSONB;
  __seen TEXT;
BEGIN
  -- hive.process_operation gives each operation to the function made for its type
  SELECT string_agg( s.id || ': ' || s.what, E'\n' ORDER BY s.id ) INTO __seen FROM public.hf32_seen s;
  ASSERT __seen = concat_ws( E'\n',
      '1: 125000 @@000000013 back to alice from 1735344000',
      '2: bob transfer starts',
      '3: bob vote starts',
      '4: bob transfer ends',
      '5: carol: transfer_blacklist_add=["alice","bob"]' ), format( 'hive.process_operation gave: %s', __seen );

  -- JSON in, the same JSON out: what an application reads in `body` is what the node writes
  FOR __op IN
    SELECT jsonb_build_object( 'type', CASE o.op_type_id WHEN 95 THEN 'convert_request_returned_operation' WHEN 96 THEN 'account_restriction_changed_operation' ELSE 'witness_set_properties_operation' END, 'value', o.body_value )
    FROM public.hf32_ops o
  LOOP
    ASSERT ( SELECT __op::hafd.operation::jsonb = __op ), format( 'JSON changed on the way: %s became %s', __op, __op::hafd.operation::jsonb );
  END LOOP;

  -- the accounts an operation touches, as account history and the applications get them
  ASSERT ( SELECT array_agg( a ) FROM public.hf32_ops o, hive.get_impacted_accounts( jsonb_build_object( 'type', 'convert_request_returned_operation', 'value', o.body_value )::hafd.operation ) a WHERE o.id = 1 ) = ARRAY[ 'alice' ], 'accounts of PXS that come back';
  ASSERT ( SELECT array_agg( a ) FROM public.hf32_ops o, hive.get_impacted_accounts( jsonb_build_object( 'type', 'account_restriction_changed_operation', 'value', o.body_value )::hafd.operation ) a WHERE o.id = 2 ) = ARRAY[ 'bob' ], 'accounts of a restriction';

  -- PXS that come back are a balance of their owner again; a restriction moves nothing
  ASSERT ( SELECT string_agg( format( '%s %s %s', b.account_name, b.amount, b.asset_symbol_nai ), '; ' )
           FROM public.hf32_ops o, hive.get_impacted_balances( jsonb_build_object( 'type', 'convert_request_returned_operation', 'value', o.body_value )::hafd.operation, TRUE ) b
           WHERE o.id = 1 ) = 'alice 125000 13', 'balance moved by PXS that come back';
  ASSERT ( SELECT count(*) FROM public.hf32_ops o, hive.get_impacted_balances( jsonb_build_object( 'type', 'account_restriction_changed_operation', 'value', o.body_value )::hafd.operation, TRUE ) b
           WHERE o.op_type_id = 96 ) = 0, 'a restriction moves no balance';

  -- the statistics per day have a column for each operation, in the order of the names
  ASSERT ( SELECT array_agg( c.column_name::text ORDER BY c.ordinal_position ) = array_agg( c.column_name::text ORDER BY c.column_name::text COLLATE "C" )
           FROM information_schema.columns c
           WHERE c.table_schema = 'hive' AND c.table_name = 'block_day_stats_all_ops_view' AND c.column_name <> 'block_day' ), 'columns of hive.block_day_stats_all_ops_view are out of order';
  ASSERT ( SELECT count(*) FROM information_schema.columns c
           WHERE c.table_schema = 'hive' AND c.table_name = 'block_day_stats_all_ops_view'
             AND c.column_name IN ( 'convert_request_returned_operation', 'account_restriction_changed_operation' ) ) = 2, 'hive.block_day_stats_all_ops_view lacks an operation of hardfork 32';
END;
$BODY$
;
