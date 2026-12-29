CREATE OR REPLACE PROCEDURE haf_admin_test_when()
LANGUAGE 'plpgsql'
AS
$BODY$
BEGIN
    -- execute here required to create function and do not be dropped together with schema hive during update HAF
    EXECUTE 'CREATE FUNCTION TEST.ASSERT_THIS_TEST(pname TEXT, pvalue TEXT, expected hive.extract_set_witness_properties_return)
        RETURNS void
        LANGUAGE plpgsql
        AS
        $$
    DECLARE
        actual hive.extract_set_witness_properties_return[];
    BEGIN
        SELECT ARRAY_AGG(t) INTO actual
        FROM hive.extract_set_witness_properties(
                    json_build_array(
                        json_build_array(
                            pname,
                            pvalue
                        )
            )::TEXT
        )t;

        ASSERT array_length(actual, 1) = 1, ''Improper amount of data returned by extract_set_witness_properties'';
        ASSERT actual[1].prop_name = expected.prop_name, ''Wrong property name returned by extract_set_witness_properties'';
        ASSERT actual[1].prop_value::TEXT = expected.prop_value::TEXT, ''Wrong property value returned by extract_set_witness_properties'';
    END;
    $$
    ;';


    -- First two parameters are inputs(pname and pvalue) and the third is the expected result
    -- for hive.extract_set_witness_properties function
    PERFORM TEST.ASSERT_THIS_TEST('account_creation_fee'::TEXT, 'b80b0000000000000350495841000000'::TEXT,('account_creation_fee','{"amount":"3000","precision":3,"nai":"@@000000021"}') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('account_subsidy_budget', '1d030000', ('account_subsidy_budget', '797') );
    PERFORM TEST.ASSERT_THIS_TEST('account_subsidy_decay', 'b94c0500', ('account_subsidy_decay','347321') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('hbd_interest_rate', 'dc05', ('hbd_interest_rate','1500') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('key', '02d912ebc6358fe5b7d86964b9714b5e4d04c2d537c6f6305a2cdfcc22a0b0dc47', ('key','"PIX6Y6DSdB5v8GRjAKMuSzGPRhzm5bY9QRqVKqtzUZGj7rNTWcJzZ"') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('maximum_block_size', '00000100', ('maximum_block_size','65536') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('new_signing_key', '000000000000000000000000000000000000000000000000000000000000000000', ('new_signing_key','"PIX1111111111111111111111111111111114T1Anm"') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('url', '5b68747470733a2f2f7065616b642e636f6d2f686976652d3131313131312f4073686d6f6f676c656f73756b616d692f68656c702d737570706f72742d636869736465616c6864732d686976652d7769746e6573732d736572766572', ('url','"https://peakd.com/hive-111111/@shmoogleosukami/help-support-chisdealhds-hive-witness-server"'));

    -- the blacklists of a witness (pixacore 1.32.1, hardfork 32): lists of account names, in the order of the names
    PERFORM TEST.ASSERT_THIS_TEST('transfer_blacklist_add', '0205616c69636503626f62', ('transfer_blacklist_add','["alice","bob"]') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('transfer_blacklist_remove', '0203626f6205616c696365', ('transfer_blacklist_remove','["alice","bob"]') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('vote_blacklist_add', '010d6361726f6c312e746573742d32', ('vote_blacklist_add','["carol1.test-2"]') :: hive.extract_set_witness_properties_return );
    PERFORM TEST.ASSERT_THIS_TEST('vote_blacklist_remove', '00', ('vote_blacklist_remove','[]') :: hive.extract_set_witness_properties_return );

    -- before the hardfork the node accepts anything in them: what is not a list of names is left out and the
    -- other properties of the operation are still returned
    ASSERT ( SELECT string_agg( p.prop_name || '=' || p.prop_value, ' ' ORDER BY p.prop_name )
             FROM hive.extract_set_witness_properties( '[["maximum_block_size","00000100"],["transfer_blacklist_add","0505616c696365"],["transfer_blacklist_remove","ffffffffff"],["vote_blacklist_add","0102ff00"],["vote_blacklist_remove","0103626f62"]]' ) p
           ) = 'maximum_block_size=65536 vote_blacklist_remove=["bob"]', 'Properties that are not lists of names have to be left out';
    ASSERT ( SELECT count(*) FROM hive.extract_set_witness_properties( '[["transfer_blacklist_add","0100"],["vote_blacklist_add","0114616161616161616161616161616161616161616161"]]' ) ) = 0,
             'An empty name and a name that is too long are not account names';
    -- a zero byte inside a name would cut it to the name of another account; at its end the node drops it too
    ASSERT ( SELECT string_agg( p.prop_name || '=' || p.prop_value, ' ' )
             FROM hive.extract_set_witness_properties( '[["transfer_blacklist_add","0103610062"],["vote_blacklist_add","01056100000000"]]' ) p
           ) = 'vote_blacklist_add=["a"]', 'A name with a zero byte inside is not an account name';

    -- a property under both of its names: the node uses the value of the older name and does not read the other one
    ASSERT ( SELECT string_agg( p.prop_name || '=' || p.prop_value, ' ' )
             FROM hive.extract_set_witness_properties( '[["hbd_interest_rate","ff"],["sbd_interest_rate","e803"]]' ) p
           ) = 'hbd_interest_rate=1000', 'The older name of a property comes first';
END;
$BODY$
;


