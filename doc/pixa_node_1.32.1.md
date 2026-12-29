# PAF with the pixacore 1.32.1 node (hardfork 32)

What an application that reads PAF sees once PAF is built with pixacore 1.32.1, the node of
hardfork 32 (31 December 2026, 12:00 UTC): limits on conversions between PXS and PIXA, and two blacklists
the witnesses keep together. Until the hardfork, no block holds the two new operations.

Hardfork 32 adds two virtual operations and four properties a witness can set. No operation number
changes, and no table of PAF does. What [1.31.0](pixa_node_1.31.0.md) brought stays as it was.

## Operation types

| id | name | |
|----|------|---|
| 95 | `hive::protocol::convert_request_returned_operation` | virtual, new |
| 96 | `hive::protocol::account_restriction_changed_operation` | virtual, new |

A new database gets these rows from the node. A database kept through the upgrade gets them when the
extension is updated (`operation_types_update.sql`), which the image's entrypoint does on every start:
the node fills `hafd.operation_types` only once, when the table is empty.

The update of the extension can drop objects that other schemas built on the ones in `hive`; two of PAFAH's go with it.
Install your applications again after it (PAFAH: `scripts/install_app.sh`). The node itself rebuilds its state when
it goes to 1.32.1: follow the steps of your node setup.

As typed operations they are `hive.convert_request_returned_operation` and
`hive.account_restriction_changed_operation`. `hive.get_impacted_accounts`,
`hive.get_impacted_balances`, `hive.process_operation` and `hive.block_day_stats_all_ops_view` know both.

## PXS that come back from a conversion (95)

```json
{"type": "convert_request_returned_operation", "value": {"owner": "alice", "requestid": 7,
  "amount": {"amount": "125000", "precision": 3, "nai": "@@000000013"}}}
```

`amount` PXS of the conversion `requestid` go back to `owner` without being converted. It happens

* for every conversion from PXS to PIXA that is still waiting when hardfork 32 starts: the whole amount, and no
  `fill_convert_request_operation`. It happens at the end of the 3.5 days of each request, not in the block of
  the hardfork, so these operations stand in the blocks of the 3.5 days after it;
* when the owner is on the transfer blacklist at the end of the 3.5 days: the same;
* when the price of PIXA fell since the request, so that a part of the PXS paid all the PIXA measured
  that day. `fill_convert_request_operation` comes first, and its `amount_in` is the part that was
  used. The rest follows in operation 95: `amount_in` and `amount` together are what the request held.

`hive.get_impacted_balances` gives the owner the PXS back. An application that keeps the list of waiting
conversions closes the request on operation 95 as it does on operation 50.

## Restrictions of an account (96)

```json
{"type": "account_restriction_changed_operation", "value": {"account": "bob",
  "blacklist": "transfer", "restricted": true}}
```

A restriction starts (`restricted` is true) when 17 of the 21 counting witnesses name the account on the
same blacklist. It ends (`restricted` is false) at once when witnesses take the name off and fewer than 17
are left, and seven days later when only the counting witnesses changed.

| `blacklist` | while it lasts |
|---|---|
| `transfer` | no value leaves the account: transfers, conversions, market orders, a power down to another account. With NFTs it can only withdraw an offer, and nobody can buy one from it |
| `vote` | the account cannot vote: posts, witnesses, proposals |

The accounts that are restricted now are the ones whose last operation 96 says so:

```sql
select account, blacklist, since_block
from (
  select distinct on (v.account, v.blacklist) v.account, v.blacklist, v.restricted, o.block_num as since_block
  from hive.operations_view o
  cross join lateral jsonb_populate_record(null::hive.account_restriction_changed_operation, o.body_value) v
  where o.op_type_id = 96
  order by v.account, v.blacklist, o.id desc
) last_change
where restricted;
```

**An application that keeps witness votes has to act on operation 96.** When a `vote` restriction starts,
the node removes every witness vote of the account and reports nothing else about it: no
`account_witness_vote_operation` with `approve` false. If the account had chosen a proxy,
`proxy_cleared_operation` comes directly before operation 96. The votes do not come back when the
restriction ends. Votes for proposals are kept, and count nothing while the restriction lasts.

Who named the account, and how many witnesses do now, is in the node's API
(`database_api.find_account_restrictions`), not in an operation.

## The lists of a witness

A witness publishes its blacklists with `witness_set_properties_operation` (42), in four new properties:
`transfer_blacklist_add`, `transfer_blacklist_remove`, `vote_blacklist_add` and `vote_blacklist_remove`.
`hive.extract_set_witness_properties` and `hive.witness_set_properties_operation` give them as JSON lists of
names, in the order of the names:

```sql
select * from hive.extract_set_witness_properties('[["transfer_blacklist_add","0205616c69636503626f62"]]');
-- transfer_blacklist_add | ["alice","bob"]
```

Before the hardfork the node does not read these properties and accepts whatever they contain, so a value
that is not a list of account names can stand in a block. Such a property is left out of the result, and
the others are returned.

## Operations that `hive.process_operation` could not read

`hive.process_operation` stopped with an error on operations 9, 10, 23, 24, 25, 41 and 43 (`malformed record literal`,
because the accounts and keys of an authority are pairs in JSON), on 42 (so are the properties of a witness), and on
47, 49, 83 and 84 (`cannot call populate_composite on an array`, their extensions). It now hands them to the function
made for them. In 9, 10, 23, 41 and 43 an empty `json_metadata` or `posting_json_metadata` is NULL there, as it always was in
the typed operations.

## Operations that say a little more than before

| id | operation | |
|----|-----------|---|
| 50 | `fill_convert_request_operation` | `amount_in` is the PXS used, which can be less than the request held (see 95) |
| 56 | `fill_vesting_withdraw_operation` | the routes of an account on the transfer blacklist are ignored: everything goes to the account |
| 59 | `fill_transfer_from_savings_operation` | for a sender on the transfer blacklist, `to` is the sender |
| 84 | `failed_recurrent_transfer_operation` | also while the sender is on the transfer blacklist |
| 85 | `limit_order_cancelled_operation` | also when an order of an account on the transfer blacklist would have been filled. The other order goes on with the next one in the book. When a fill-or-kill order fails because the rest of the book cannot fill it, the restricted order stays |
